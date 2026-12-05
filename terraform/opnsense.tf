locals {
  opnsense_version = "26.7"

  # The WAN NIC starts unplugged. The nano image boots with LAN at 192.168.1.1
  # running a DHCP server; if that landed on the home LAN it would clash with
  # the Orbi. Set to true once the console setup (LAN 192.168.10.1, WAN
  # 192.168.1.108) is done.
  opnsense_wan_connected = false
}

# Nano image: preinstalled, serial console, no installer.
resource "proxmox_download_file" "opnsense_img" {
  content_type            = "import"
  datastore_id            = "local"
  node_name               = "pve"
  url                     = "https://pkg.opnsense.org/releases/${local.opnsense_version}/OPNsense-${local.opnsense_version}-nano-amd64.img.bz2"
  file_name               = "OPNsense-${local.opnsense_version}-nano-amd64.raw"
  decompression_algorithm = "bz2"
  overwrite               = false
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
    import_from  = proxmox_download_file.opnsense_img.id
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
