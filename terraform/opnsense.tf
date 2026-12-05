locals {
  opnsense_version = "26.7"

  # The WAN NIC starts unplugged. The nano image boots with LAN at 192.168.1.1
  # running a DHCP server; if that landed on the home LAN it would clash with
  # the Orbi. Set to true once the console setup (LAN 192.168.10.1, WAN
  # 192.168.1.108) is done.
  opnsense_wan_connected = false
}

# Nano image: preinstalled, serial console, no installer. It ships as .img.bz2,
# and Proxmox can't decompress files downloaded for import, so (like the HAOS
# image in main.tf) fetch it on the PVE host over SSH and convert it to qcow2
# in the "local" storage's import directory.
locals {
  opnsense_img_url  = "https://pkg.opnsense.org/releases/${local.opnsense_version}/OPNsense-${local.opnsense_version}-nano-amd64.img.bz2"
  opnsense_img_file = "OPNsense-${local.opnsense_version}-nano-amd64.qcow2"
}

resource "terraform_data" "opnsense_img" {
  # Bumping opnsense_version re-downloads the image (the VM ignores it).
  triggers_replace = [local.opnsense_version]

  input = {
    host = local.pve_host
    file = local.opnsense_img_file
  }

  connection {
    type        = "ssh"
    host        = self.input.host
    user        = "root"
    private_key = file("~/.ssh/homelab")
  }

  provisioner "remote-exec" {
    inline = [
      "set -e",
      "mkdir -p /var/lib/vz/import",
      "if [ ! -f /var/lib/vz/import/${local.opnsense_img_file} ]; then",
      "  curl -fL --retry 3 -o /var/tmp/opnsense.img.bz2 ${local.opnsense_img_url}",
      "  bzip2 -dc /var/tmp/opnsense.img.bz2 > /var/tmp/opnsense.img",
      "  qemu-img convert -f raw -O qcow2 /var/tmp/opnsense.img /var/lib/vz/import/${local.opnsense_img_file}.part",
      "  mv /var/lib/vz/import/${local.opnsense_img_file}.part /var/lib/vz/import/${local.opnsense_img_file}",
      "  rm -f /var/tmp/opnsense.img.bz2 /var/tmp/opnsense.img",
      "fi",
    ]
  }

  provisioner "remote-exec" {
    when   = destroy
    inline = ["rm -f /var/lib/vz/import/${self.input.file}"]
  }
}

resource "proxmox_virtual_environment_vm" "opnsense" {
  name          = "opnsense"
  node_name     = "pve"
  vm_id         = 108
  on_boot       = true
  scsi_hardware = "virtio-scsi-single"
  boot_order    = ["scsi0"]

  # The lab can't reach anything until its router is up.
  startup {
    order = 1
  }

  operating_system {
    type = "other" # FreeBSD
  }

  agent {
    enabled = false # needs the os-qemu-guest-agent plugin
  }

  cpu {
    cores = 2
    type  = "x86-64-v2-AES"
  }

  memory {
    dedicated = 2048 # nano keeps /var and /tmp in RAM
  }

  serial_device {}
  vga {
    type = "serial0"
  }

  disk {
    datastore_id = "local-lvm"
    interface    = "scsi0"
    iothread     = true
    discard      = "on"
    size         = 16
    import_from  = "local:import/${terraform_data.opnsense_img.output.file}"
  }

  # vtnet0: LAN, the isolated lab bridge. Listed first so OPNsense's
  # default LAN assignment lands on it.
  network_device {
    bridge   = proxmox_network_linux_bridge.lab.name
    model    = "virtio"
    firewall = false
  }

  # vtnet1: WAN, the home LAN behind the Orbi.
  network_device {
    bridge       = "vmbr0"
    model        = "virtio"
    firewall     = false
    disconnected = !local.opnsense_wan_connected
  }

  lifecycle {
    # Upgrades happen inside OPNsense; a new image must not rebuild the router.
    ignore_changes = [disk[0].import_from]
  }
}
