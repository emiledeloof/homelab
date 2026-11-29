# Home Assistant OS appliance. Not built on modules/vm: HAOS needs UEFI and
# ignores cloud-init, so networking is done via DHCP (reserve the MAC below for
# 192.168.1.107 in your router) or from the HA UI / console afterwards.
resource "proxmox_virtual_environment_vm" "home_assistant" {
  name          = "home-assistant"
  node_name     = "pve"
  vm_id         = 107
  on_boot       = true
  bios          = "ovmf"
  machine       = "q35"
  scsi_hardware = "virtio-scsi-single"
  boot_order    = ["scsi0"]
  tablet_device = false

  operating_system {
    type = "l26"
  }

  agent {
    enabled = true # HAOS ships qemu-guest-agent
  }

  cpu {
    cores = 2
    type  = "x86-64-v2-AES"
  }

  memory {
    dedicated = 4096
  }

  efi_disk {
    datastore_id      = "local-lvm"
    type              = "4m"
    pre_enrolled_keys = false # HAOS doesn't support Secure Boot
  }

  disk {
    datastore_id = "local-lvm"
    interface    = "scsi0"
    iothread     = true
    discard      = "on"
    size         = 50 # image is 32G, must be >= that
    import_from  = local.homeassistant_img_id
  }

  network_device {
    bridge      = "vmbr0"
    model       = "virtio"
    mac_address = "BC:24:11:00:01:07" # fixed so a DHCP reservation survives VM recreation
  }

  serial_device {}

  lifecycle {
    # HAOS updates itself; bumping haos_version must not wipe this VM.
    ignore_changes = [disk[0].import_from]
  }
}
