# -*- terraform -*-
#
# Bastion security, managed separately from the farm (different lifecycle:
# the bastion survives farm rebuilds and changes rarely).
#
# What this manages: the security groups attached to the bastion's port.
# What it does NOT manage: the bastion VM itself, its image, its floating IP.
#
# Note for operators: apply this from a session you can afford to drop once -
# replacing the port's security-group set can reset established SSH flows.
# Reconnect via the allowlisted machines or the bastion-ts subnet route.

terraform {
  required_providers {
    openstack = {
      source  = "terraform-provider-openstack/openstack"
      version = "~> 1.49.0"
    }
  }
  required_version = ">= 1.3.4"
}

provider "openstack" {} # credentials via OS_* env (source z03-openrc-v3.sh)

#
# Machines allowed to reach the bastion over ssh - keep in sync with the
# canonical copy in ../terraform/networking.tf (locals.external_machines).
# Duplication is deliberate: two small lists beat a shared-module mechanism.
#
locals {
  external_machines = {
    hester             = "150.203.248.133/32" # drew's office desktop
    boyd               = "150.203.248.58/32"  #
    viz                = "150.203.248.131/32" #
    drews_home_network = "202.153.210.58/32"  # drew's home desktop
    grainger           = "150.203.248.74/32"  #
    perceval           = "150.203.248.62/32"  # stuart's dust-bin mac
    stelarc            = "150.203.248.90/32"  #
    olley              = "150.203.248.136/32" # ajay's laptop
    brett              = "150.203.248.64/32"  # drew's desktop
    olsen              = "150.203.248.116/32" # ajay's desktop
  }
}

# the bastion's port, looked up by its fixed internal IP - the VM itself
# is not managed here (same fixed-IP convention as the farm nodes)
data "openstack_networking_port_v2" "bastion_port" {
  fixed_ip     = "10.0.2.136"
  device_owner = "compute:CloudV3"
}

# the project default group (keeps the bastion <-> project VMs path,
# including ssh to newlicenses and the farm)
data "openstack_networking_secgroup_v2" "default" {
  name = "default"
}

#
# The bastion's own ssh/ping group.
#
resource "openstack_networking_secgroup_v2" "bastion_ssh" {
  name                 = "tf-bastion-ssh-rules"
  description          = "bastion ssh from the allowlist, ping from vizlab subnet"
  delete_default_rules = true
}

# ssh from the allowlisted machines
resource "openstack_networking_secgroup_rule_v2" "bastion_ssh_ingress" {
  for_each          = local.external_machines

  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 22
  port_range_max    = 22
  remote_ip_prefix  = each.value
  security_group_id = openstack_networking_secgroup_v2.bastion_ssh.id
}

# ping from the vizlab desktop subnet
resource "openstack_networking_secgroup_rule_v2" "bastion_ping" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "icmp"
  remote_ip_prefix  = "150.203.248.0/24"
  security_group_id = openstack_networking_secgroup_v2.bastion_ssh.id
}

# egress IPv4 anywhere (stateful, so inbound replies need no extra rule)
resource "openstack_networking_secgroup_rule_v2" "bastion_egress" {
  direction         = "egress"
  ethertype         = "IPv4"
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.bastion_ssh.id
}

#
# Attach [default, bastion_ssh] to the bastion's port, replacing the
# legacy shared 'ssh' and 'ping' groups (which stay behind, unmanaged,
# for later retirement once nothing else uses them).
#
resource "openstack_networking_port_secgroup_associate_v2" "bastion_port_sgs" {
  port_id = data.openstack_networking_port_v2.bastion_port.id

  # without enforce the provider only ADDS the listed groups; with it the
  # port's group set is exactly this list (legacy ssh/ping detached)
  enforce = true

  security_group_ids = [
    data.openstack_networking_secgroup_v2.default.id,
    openstack_networking_secgroup_v2.bastion_ssh.id,
  ]
}
