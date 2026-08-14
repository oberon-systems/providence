// Deliberately weak SSH honeypot, derived from the base Alpine image.
//
// This image is meant to be broken into. It carries guessable credentials and
// leaves password root login wide open, so a scanner that brute-forces SSH
// gets in and its payload can be captured host-side. Never expose it anywhere
// but an isolated honeypot network.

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

variable "weak_root_password" {
  type        = string
  default     = "root"
  description = "Guessable root password baked into the honeypot."
}

variable "image_name" {
  type    = string
  default = "vuln-ssh"
}

variable "output_directory" {
  type    = string
  default = "build/ssh"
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

source "qemu" "ssh" {
  // Boot the already-installed base disk instead of an ISO; no install needed.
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
  name    = "ssh"
  sources = ["source.qemu.ssh"]

  provisioner "shell" {
    inline = [
      // Guessable root password and password root login left open on purpose.
      "echo 'root:${var.weak_root_password}' | chpasswd",
      "sed -i 's/^#*PermitRootLogin.*/PermitRootLogin yes/' /etc/ssh/sshd_config",
      "sed -i 's/^#*PasswordAuthentication.*/PasswordAuthentication yes/' /etc/ssh/sshd_config",

      // Common bait accounts a credential scanner will try first.
      "adduser -D admin 2>/dev/null || true",
      "echo 'admin:admin' | chpasswd",
      "adduser -D test 2>/dev/null || true",
      "echo 'test:test' | chpasswd",

      "rm -rf /var/cache/apk/*",
    ]
  }

  post-processor "manifest" {
    output     = "${var.output_directory}/manifest.json"
    strip_path = true
  }
}
