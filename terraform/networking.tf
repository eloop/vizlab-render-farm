#
# The farm security group: farm nodes (hq-server + workers) talk to each
# other without restriction. ssh is accepted from the bastion only, which
# also fronts the tailscale subnet route (that traffic SNATs to the
# bastion's IP). Egress to the internet over IPv4 is allowed so that
# updates, licensing and the gdata NFS mount work (return traffic needs
# no ingress rule - security groups are stateful). No IPv6 rules: the
# farm has no need for it, so effectively IPv6 is denied.
#
resource "openstack_networking_secgroup_v2" "farm_group" {
  name                 = "tf-farm-internal-rules"
  description          = "farm internal talk, ssh via bastion only"
  delete_default_rules = true
}

# all protocols, all ports, from members of this same group
resource "openstack_networking_secgroup_rule_v2" "farm_self" {
  direction         = "ingress"
  ethertype         = "IPv4"
  remote_group_id   = openstack_networking_secgroup_v2.farm_group.id
  security_group_id = openstack_networking_secgroup_v2.farm_group.id
}

# ssh from the bastion
resource "openstack_networking_secgroup_rule_v2" "farm_bastion_ssh" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 22
  port_range_max    = 22
  remote_ip_prefix  = "10.0.2.136/32"
  security_group_id = openstack_networking_secgroup_v2.farm_group.id
}

# egress IPv4 anywhere
resource "openstack_networking_secgroup_rule_v2" "farm_egress" {
  direction         = "egress"
  ethertype         = "IPv4"
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.farm_group.id
}

resource "openstack_networking_secgroup_v2" "external_group" {
  name        = "tf-external-rules"
  description = "Only open to certain IPs and ports"
  # without this the provider seeds the group with allow-all IPv4+IPv6
  # egress rules; we manage egress explicitly instead.
  delete_default_rules = true
}

# egress IPv4 anywhere (stateful, so inbound replies need no extra rule)
resource "openstack_networking_secgroup_rule_v2" "external_egress" {
  direction         = "egress"
  ethertype         = "IPv4"
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.external_group.id
}

# ping from the vizlab desktop subnet
resource "openstack_networking_secgroup_rule_v2" "external_rule_ping" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "icmp"
  remote_ip_prefix  = "150.203.248.0/24"
  security_group_id = openstack_networking_secgroup_v2.external_group.id
}
#
# Machines allowed to reach the hq web server (tcp/5000 on the floating
# IP). To grant a machine access add one line here (name = "cidr" # who),
# then `terraform apply`. To revoke access, delete the line and apply.
# The name (map key) is used as the terraform resource address, so edits
# only ever touch that machine's rule - easy to diff and audit.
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

# one tcp/5000 rule per machine in locals.external_machines
resource "openstack_networking_secgroup_rule_v2" "external_hq" {
  for_each = local.external_machines

  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 5000 # hq web server
  port_range_max    = 5000
  remote_ip_prefix  = each.value
  security_group_id = openstack_networking_secgroup_v2.external_group.id
}

# # for simon to take a look - add an entry to locals.external_machines instead
# external_rule_2_simon: 10.1.6.0/24 (Simon / VPN access)
