# terraform-bastion

Security groups for the `bastion` VM (130.56.246.26), managed separately from
the farm (`../terraform/`) because the bastion has a different lifecycle: it
survives farm rebuilds and changes rarely.

Manages: the security-group set attached to the bastion's neutron port.
Does not manage: the VM itself, its image, its floating IP, anything inside it
(tailscale, sshd).

Attached groups:

- `default` (existing, unmanaged) — keeps the bastion <-> project-VMs path,
  including ssh to newlicenses and the farm
- `tf-bastion-ssh-rules` (this project):
  - tcp/22 from the machine allowlist (`locals.external_machines` — keep in
    sync with the canonical copy in `../terraform/networking.tf`)
  - icmp from 150.203.248.0/24
  - IPv4 egress; no IPv6

The legacy shared `ssh` and `ping` groups (0.0.0.0/0 exposures) are detached
by the enforced port association; they remain in the cloud, unmanaged, until
nothing else uses them and they can be deleted.

Apply notes:
- credentials via OS_* env (source ../z03-openrc-v3.sh)
- replacing the port's group set can reset established ssh flows - apply from
  a session you can afford to drop; tailscale sessions are unaffected
- requires terraform >= 1.3.4; a known-good binary is at ~/bin/terraform-1.13
- if registry.terraform.io is unreachable, init with a filesystem mirror
  (see ../terraform/.terraform for an existing provider binary)
