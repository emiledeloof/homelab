# Isolated lab network. vmbr1 has no physical port: the only way in or out is
# through the OPNsense VM, whose WAN side sits on the home LAN (vmbr0).
resource "proxmox_network_linux_bridge" "lab" {
  node_name = "pve"
  name      = "vmbr1"
  comment   = "Homelab network behind OPNsense"
}

locals {
  lab_cidr    = "192.168.10.0/24"
  lab_gateway = "192.168.10.1" # OPNsense LAN

  # OPNsense WAN on the home LAN. Must be static, outside the Orbi DHCP pool:
  # the Orbi's static route for lab_cidr points at it.
  opnsense_wan_ip = "192.168.1.108"
}
