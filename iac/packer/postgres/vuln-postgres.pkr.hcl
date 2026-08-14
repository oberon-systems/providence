// Deliberately exposed PostgreSQL honeypot, derived from the base Alpine image.
//
// The server listens on every interface, trusts a weak superuser password and
// accepts md5 auth from any address. It is bait: never run it outside an
// isolated honeypot network.

packer {
  required_version = ">= 1.11.0"

  required_plugins {
    qemu = {
      source  = "github.com/hashicorp/qemu"
      version = "~> 1.1"
    }
  }
}

variable "base_image" {
  type        = string
  default     = ""
  description = "Base qcow2 to derive from. Empty locates the default base artifact."
}

variable "build_password" {
  type        = string
  default     = "providence"
  sensitive   = true
  description = "Root password of the base image, used to log in during the build."
}

variable "postgres_password" {
  type        = string
  default     = "postgres"
  sensitive   = true
  description = "Guessable password for the postgres superuser."
}

variable "image_name" {
  type    = string
  default = "vuln-postgres"
}

variable "output_directory" {
  type    = string
  default = "build/postgres"
}

variable "memory" {
  type    = number
  default = 1024
}

variable "cpus" {
  type    = number
  default = 2
}

variable "accelerator" {
  type    = string
  default = "kvm"
}

variable "headless" {
  type    = bool
  default = true
}

locals {
  base_image = var.base_image != "" ? var.base_image : abspath("${path.root}/../../../build/base/alpine-base.qcow2")
}

source "qemu" "postgres" {
  iso_url          = local.base_image
  iso_checksum     = "none"
  disk_image       = true
  use_backing_file = false

  vm_name          = "${var.image_name}.qcow2"
  output_directory = var.output_directory
  format           = "qcow2"

  disk_size      = "2G"
  disk_interface = "virtio"
  net_device     = "virtio-net"

  memory      = var.memory
  cpus        = var.cpus
  accelerator = var.accelerator
  headless    = var.headless

  communicator = "ssh"
  ssh_username = "root"
  ssh_password = var.build_password
  ssh_timeout  = "10m"

  shutdown_command = "poweroff"

  boot_wait = "20s"
}

build {
  name    = "postgres"
  sources = ["source.qemu.postgres"]

  provisioner "shell" {
    inline = [
      "apk update",
      "apk add --no-cache postgresql postgresql-contrib",

      // `setup` runs initdb into /var/lib/postgresql/<version>/data.
      "rc-service postgresql setup",
      "rc-service postgresql start",

      // Listen everywhere and hand out a guessable superuser password.
      "su postgres -c \"psql -c \\\"ALTER SYSTEM SET listen_addresses = '*';\\\"\"",
      "su postgres -c \"psql -c \\\"ALTER USER postgres PASSWORD '${var.postgres_password}';\\\"\"",

      // Accept md5 auth from any address. hba_file is queried so the path stays
      // version independent.
      "HBA=$(su postgres -c \"psql -tAc 'SHOW hba_file'\"); echo 'host all all 0.0.0.0/0 md5' >> \"$HBA\"",

      "rc-service postgresql stop",
      "rc-update add postgresql default",
      "rm -rf /var/cache/apk/*",
    ]
  }

  post-processor "manifest" {
    output     = "${var.output_directory}/manifest.json"
    strip_path = true
  }
}
