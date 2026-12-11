# -*- terraform -*-
#
# The server node configuration
#

# This node runs the hqserver
resource "openstack_compute_instance_v2" "hq_server" {

  name        = "hq-server"
  image_id    = var.server_image_id
  flavor_name = var.server_flavor

  # scheduler_hints {
  #   group = "${openstack_compute_servergroup_v2.hq-server-group.id}"
  # }

  key_pair = "z03"

  # external access only via the tf-external-rules allowlist, no public
  # ssh (come in via the bastion or bastion-ts), no ping group.
  security_groups = [
    "${openstack_networking_secgroup_v2.farm_group.name}",
    "${openstack_networking_secgroup_v2.external_group.name}"
  ]

  network {
    name = "z03"
    #uuid        = "9227876a-c00a-4bc7-8cc5-4419b75f5bc5"
    fixed_ip_v4 = "${var.cluster_subnet}.253"
  }

  connection {
    type        = "ssh"
    user        = var.ssh_username
    private_key = file(var.ssh_private_key_file)
    host        = self.network[0].fixed_ip_v4
    #bastion_user     = var.bastion_username
    #bastion_host     = var.bastion_host
  }

  #  provisioner "remote-exec" { inline = [ <<EOT
  # We want to make sure that the Tailscale device has been
  # deleted, so we delete it if it exists.  echo Setting up
  # Tailscale
  # NOTE: this next bit has been updated and not tested
  # yet.... (drw900) Tailscale - the package is already installed
  # in the image.  delete the old tailscale host for if it exists
  # curl
  # 'https://api.tailscale.com/api/v2/tailnet/drew.whitehouse@gmail.com/devices'
  # -u "${var.tailscale_api_key}:" | \ jq -r '.devices[] |
  # select(.hostname == "${self.name}") | .nodeId' | \ while IFS=
  # read -r nodeid; do echo nodeid = $nodeid echo curl -x DELETE
  # "https://api.tailscale.com/api/v2/device/$nodeid" -u
  # "${var.tailscale_api_key}:" curl -X DELETE
  # "https://api.tailscale.com/api/v2/device/$nodeid" -u
  # "${var.tailscale_api_key}:" -v done # I don't want this DNS
  # going through my NextDNS, so no DNS on this one.  sudo
  # tailscale up --authkey=${var.tailscale_auth_key}
  # --accept-dns=false --ssh --hostname=hq-server-ts EOT , ] }
}

# Floating IP for the head node.
resource "openstack_compute_floatingip_associate_v2" "fip_1" {
  floating_ip = var.headnode_ip
  instance_id = openstack_compute_instance_v2.hq_server.id
}

# Server configuration (hqserver.ini, network_folders.ini, license pref,
# hosts file). Lives in a null_resource rather than instance provisioners
# so it can re-run: an in-place image rebuild (the provider rebuilds when
# image_id changes) resets the rootfs but does NOT re-run instance
# provisioners - that trap left the server on image defaults once.
resource "null_resource" "server_configure" {
  triggers = {
    instance_id = openstack_compute_instance_v2.hq_server.id
    confs_hash  = data.archive_file.node_confs.output_sha256
  }

  depends_on = [
    openstack_compute_instance_v2.hq_server,
    data.archive_file.node_confs,
  ]

  provisioner "file" {
    source      = data.archive_file.node_confs.output_path
    destination = "/tmp/confs.tgz"
  }

  provisioner "remote-exec" {
    inline = [
      "sudo rm -rf /home/ubuntu/confs && sudo mkdir -p /home/ubuntu/confs",
      "sudo tar -xzf /tmp/confs.tgz -C /home/ubuntu/confs",
      "rm -f /tmp/confs.tgz",

      "test -f /home/ubuntu/confs/hosts || { echo FATAL: confs/hosts missing; exit 1; }",
      "test -f /home/ubuntu/confs/hqserver/hqserver.ini || { echo FATAL: confs/hqserver/hqserver.ini missing; exit 1; }",

      "sudo cp /home/ubuntu/confs/hosts /etc/hosts",
      "sudo cp /home/ubuntu/confs/hqserver/hqserver.ini /opt/hqueue",
      "sudo cp /home/ubuntu/confs/hqserver/network_folders.ini /opt/hqueue",
      "sudo cp /home/ubuntu/confs/hqserver/sesi_licenses.pref /home/hquser/.sesi_licenses.pref",
      "sudo chown hquser:hqgroup /home/hquser/.sesi_licenses.pref",
      "test -f /opt/hqueue/hqserver.ini || { echo FATAL: hqserver.ini not installed; exit 1; }",
      "sudo test -f /home/hquser/.sesi_licenses.pref || { echo FATAL: sesi_licenses.pref not installed; exit 1; }",

      "bash -c \"pushd /opt/hfs${var.hfs_dir} && source houdini_setup && hserver -S newlicenses && popd\"",
      "sudo systemctl restart hqueue-server",
      "echo server configure done",
    ]
  }

  connection {
    type        = "ssh"
    user        = var.ssh_username
    private_key = file(var.ssh_private_key_file)
    host        = openstack_compute_instance_v2.hq_server.network[0].fixed_ip_v4
  }
}

# Keep the server's /etc/hosts in sync with the generated hosts file.
# Re-runs whenever the file content changes (e.g. n_workers scaled),
# Commented out old disk configuration code preserved for reference

/*


# some disk for /opt
resource "openstack_blockstorage_volume_v3" headnode {
  name = "hq-headnode-disk"
  description = "extra disk for the consul nodes"
  enable_online_resize = true
  size = 50 # Gb
}

resource "openstack_compute_volume_attach_v2" "headnode-vattach" {
  instance_id = openstack_compute_instance_v2.hq_server.id
  volume_id  = openstack_blockstorage_volume_v3.headnode.id
  # this does'nt seem to work for our hypervisor
  # device = "/dev/vdb"
}

# We partition and mount the disks last, then start the processes that
# rely on these disks.
resource "null_resource" headnode {

  depends_on = [  openstack_compute_instance_v2.hq_server ]

  provisioner "file" {
    source      = "./confs/docker"
    destination = "docker"
  }
  provisioner "file" {
    source      = "./scripts/mkfs_and_mount.sh"
    destination = "./mkfs_and_mount.sh"
  }

  provisioner "remote-exec" {
    inline = [
      <<EOT

      # partition and mount the extra disk
      DEVICE=${openstack_compute_volume_attach_v2.headnode-vattach.device}
      PART="$DEVICE"1
      chmod +x ./mkfs_and_mount.sh
      ./mkfs_and_mount.sh $DEVICE $PART /opt

      EOT
      ,
    ]
  }
  connection {
    type             = "ssh"
    user             = "ubuntu"
    private_key      = file("../z03.pem")
    host             = openstack_compute_instance_v2.hq_server.network[0].fixed_ip_v4
    bastion_user     = "centos"
    bastion_host     = var.bastion_ip
  }
}

*/
