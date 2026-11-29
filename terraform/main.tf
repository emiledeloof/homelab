resource "proxmox_download_file" "debian_cloud_img" {
  content_type = "import"
  datastore_id = "local"
  node_name    = "pve"
  url          = "https://cloud.debian.org/images/cloud/trixie/latest/debian-13-generic-amd64.qcow2"

  # Don't re-download when "latest" changes upstream; that would replace the
  # file and force every VM importing it to be recreated.
  overwrite = false
}

# Home Assistant OS only ships as .qcow2.xz. Proxmox's download-url API (and so
# proxmox_download_file's decompression_algorithm) only handles gz/lzo/zst/bz2,
# so we fetch and decompress it on the PVE host over SSH and drop it straight
# into the "local" storage's import directory.
locals {
  haos_version = "18.4"
  haos_file    = "haos_ova-${local.haos_version}.qcow2"
  haos_url     = "https://github.com/home-assistant/operating-system/releases/download/${local.haos_version}/${local.haos_file}.xz"
  pve_host     = regex("^https?://([^:/]+)", var.pve_endpoint)[0]
}

resource "terraform_data" "homeassistant_img" {
  # Bumping haos_version re-downloads the image.
  triggers_replace = [local.haos_version]

  input = {
    host = local.pve_host
    file = local.haos_file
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
      "if [ ! -f /var/lib/vz/import/${local.haos_file} ]; then",
      "  curl -fL --retry 3 -o /var/tmp/${local.haos_file}.xz ${local.haos_url}",
      "  xz -dc /var/tmp/${local.haos_file}.xz > /var/lib/vz/import/${local.haos_file}.part",
      "  mv /var/lib/vz/import/${local.haos_file}.part /var/lib/vz/import/${local.haos_file}",
      "  rm -f /var/tmp/${local.haos_file}.xz",
      "fi",
    ]
  }

  provisioner "remote-exec" {
    when   = destroy
    inline = ["rm -f /var/lib/vz/import/${self.input.file}"]
  }
}

locals {
  # Volume ID in the same format proxmox_download_file.*.id returns, usable as image_id / import_from.
  homeassistant_img_id = "local:import/${terraform_data.homeassistant_img.output.file}"
}
