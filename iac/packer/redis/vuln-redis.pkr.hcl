// Deliberately exposed Redis honeypot, derived from the base Alpine image.
//
// Redis binds every interface with protected mode off and no password, the
// classic unauthenticated setup that lets an attacker rewrite keys and, via
// CONFIG SET, drop files on disk. It is bait: never run it outside an isolated
// honeypot network.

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

// Not marked sensitive on purpose: packer redacts every occurrence of a
// sensitive value from its output, and these words collide with paths,
// build names and package names. They are documented honeypot
// credentials, not secrets.
variable "build_password" {
  type        = string
  default     = "providence"
  description = "Root password of the base image, used to log in during the build."
}

variable "image_name" {
  type    = string
  default = "vuln-redis"
}

variable "output_directory" {
  type    = string
  default = "build/redis"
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

source "qemu" "redis" {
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
  name    = "redis"
  sources = ["source.qemu.redis"]

  provisioner "shell" {
    inline = [
      // The base image ships the community repository commented out, and redis
      // lives there. Uncomment it before installing.
      "sed -i 's|^#\\(http.*/community\\)$|\\1|' /etc/apk/repositories",
      "apk update",
      "apk add --no-cache redis",

      // Reachable from anywhere, protected mode off, no requirepass.
      "sed -i 's/^bind .*/bind 0.0.0.0/' /etc/redis.conf",
      "sed -i 's/^protected-mode yes/protected-mode no/' /etc/redis.conf",

      // Run the daemon as root. The whole point of this bait is the CONFIG SET
      // trick that writes authorized_keys or a cron entry, and as the packaged
      // redis user those writes fail on permissions before they reveal anything.
      // /etc/init.d/redis derives command_user from these two variables.
      "printf 'REDIS_USER=root\\nREDIS_GROUP=root\\n' > /etc/conf.d/redis",
      "chown root:root /var/lib/redis",

      "rc-update add redis default",

      // Redis is the bait here, so do not leave the inherited SSH way in. The
      // root password stays, reachable from the serial console for debugging.
      "sed -i 's/^#*PermitRootLogin.*/PermitRootLogin no/' /etc/ssh/sshd_config",
      "sed -i 's/^#*PasswordAuthentication.*/PasswordAuthentication no/' /etc/ssh/sshd_config",

      "rm -rf /var/cache/apk/*",
    ]
  }

  post-processor "manifest" {
    output     = "${var.output_directory}/manifest.json"
    strip_path = true
  }
}
