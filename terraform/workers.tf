# -*- terraform -*-

# These are the worker nodes.

resource "openstack_compute_instance_v2" "hq_worker" {

  # depends_on = [
  #   #openstack_compute_instance_v2.hq_server,
  #   #openstack_blockstorage_volume_v2.slurm_data
  # ]


  timeouts {
    create = "1h"
    update = "1h"
    delete = "20m"
  }

  # hidden from external view: internal farm talk + ssh from the bastion only
  security_groups = [
    "${openstack_networking_secgroup_v2.farm_group.name}"
  ]

  count       = var.n_workers
  name        = "hq-worker-${format("%03d", count.index + 1)}"
  image_id    = var.worker_image_id
  flavor_name = var.worker_flavor

  key_pair = "z03"

  # scheduler_hints {
  #   group = "${openstack_compute_servergroup_v2.hq-server-group.id}"
  # }

  network {
    name = "z03"
    #uuid        = "9227876a-c00a-4bc7-8cc5-4419b75f5bc5"
    fixed_ip_v4 = "${var.cluster_subnet}.${count.index + 1}"
  }

  connection {
    type        = "ssh"
    user        = var.ssh_username
    private_key = file(var.ssh_private_key_file)
    host        = self.network[0].fixed_ip_v4
    #bastion_user     = var.bastion_username
    #bastion_host     = var.bastion_host
  }

  provisioner "file" {
    source      = "${path.module}/confs"
    destination = "confs"
  }

  provisioner "local-exec" {
    # convenience function, may remove at a later date
    command = "ssh-keygen -f ~/.ssh/known_hosts -R ${self.network[0].fixed_ip_v4} || true"
  }

  provisioner "remote-exec" {
    inline = [
      <<EOT
      sleep 10s
      EOT
    ]
  }
}


# We do this separately so we can reconfigure without taking down all
# the VMs. Not doing much here anymore
resource "null_resource" "worker_configure" {

  count = var.n_workers
  depends_on = [
    openstack_compute_instance_v2.hq_worker,
    local_file.hosts,
  ]

  # The directory file-provisioner silently failed to deliver
  # subdirectories on this cloud (chown errors on sesi_licenses.pref in
  # the logs while the resource reported success), leaving workers
  # half-configured. Upload a single tarball instead and extract it
  # remotely - deterministic, with loud post-conditions.
  triggers = {
    instance_id = openstack_compute_instance_v2.hq_worker[count.index].id
    # re-run whenever the confs tarball content changes (hosts file,
    # hqserver/hqclient configs) so workers follow the farm size
    confs_hash = data.archive_file.node_confs.output_sha256
  }

  provisioner "file" {
    source      = data.archive_file.node_confs.output_path
    destination = "/tmp/confs.tgz"
  }

  provisioner "remote-exec" {
    inline = [
      "sudo rm -rf /home/ubuntu/confs && sudo mkdir -p /home/ubuntu/confs",
      "sudo tar -xzf /tmp/confs.tgz -C /home/ubuntu/confs",
      "rm -f /tmp/confs.tgz",

      # fail loudly if the tarball did not deliver what we need
      "test -f /home/ubuntu/confs/hosts || { echo FATAL: confs/hosts missing; exit 1; }",
      "test -f /home/ubuntu/confs/hqclient/hqnode.ini || { echo FATAL: confs/hqclient/hqnode.ini missing; exit 1; }",
      "test -f /home/ubuntu/confs/hqserver/sesi_licenses.pref || { echo FATAL: confs/hqserver/sesi_licenses.pref missing; exit 1; }",

      "sudo cp /home/ubuntu/confs/hosts /etc/hosts",
      "sudo mount -a",
      "sudo cp /home/ubuntu/confs/hqserver/sesi_licenses.pref /home/hquser/.sesi_licenses.pref",
      "sudo cp /home/ubuntu/confs/hqclient/hqnode.ini /home/hquser/hqclient",
      "sudo chown hquser:hqgroup /home/hquser/.sesi_licenses.pref /home/hquser/hqclient/hqnode.ini",
      # NOTE: run as root - /home/hquser is 750, the ubuntu login cannot traverse it
      "sudo test -f /home/hquser/.sesi_licenses.pref || { echo FATAL: sesi_licenses.pref not installed; exit 1; }",
      "sudo test -f /home/hquser/hqclient/hqnode.ini || { echo FATAL: hqnode.ini not installed; exit 1; }",

      "sudo systemctl restart hqueue-client",
      "bash -c \"pushd /opt/hfs${var.hfs_dir} && source houdini_setup && hserver -S newlicenses && popd\"",
    ]
  }

  connection {
    type        = "ssh"
    user        = var.ssh_username
    private_key = file(var.ssh_private_key_file)
    host        = openstack_compute_instance_v2.hq_worker[count.index].network[0].fixed_ip_v4
    #bastion_user     = var.bastion_username
    #bastion_host     = var.bastion_host
  }
}
