// Base Alpine qcow2 for the Providence honeypot fleet.
//
// This template deliberately stays clean: it produces a plain, current Alpine
// system with sshd and nothing else. The deliberately vulnerable services from
// DESIGN.md section 4 belong in templates that build *on top* of this image,
// so that a compromised service definition can never leak into the base.

packer {
  required_version = ">= 1.11.0"

  required_plugins {
    qemu = {
      source  = "github.com/hashicorp/qemu"
      version = "~> 1.1"
    }
  }
}

locals {
  iso_url = join("", [
    "https://dl-cdn.alpinelinux.org/alpine/",
    var.alpine_branch,
    "/releases/x86_64/alpine-virt-",
    var.alpine_version,
    "-x86_64.iso",
  ])
}

source "qemu" "alpine" {
  iso_url      = local.iso_url
  iso_checksum = var.iso_checksum

  vm_name          = "${var.image_name}.qcow2"
  output_directory = var.output_directory
  format           = "qcow2"

  disk_size      = var.disk_size
  disk_interface = "virtio"
  net_device     = "virtio-net"

  memory      = var.memory
  cpus        = var.cpus
  accelerator = var.accelerator
  headless    = var.headless

  // Serves iac/packer/base/http/answers to the guest.
  http_directory = "${path.root}/http"

  communicator = "ssh"
  ssh_username = "root"
  ssh_password = var.root_password
  ssh_timeout  = "20m"

  shutdown_command = "poweroff"

  boot_wait = "30s"
  boot_command = [
    // The virt ISO drops straight to a login prompt with a passwordless root.
    "root<enter><wait5>",

    // -f accepts a URL and brings the network up on its own; -e leaves the
    // root password empty, which the chroot below replaces.
    "setup-alpine -e -f http://{{ .HTTPIP }}:{{ .HTTPPort }}/answers<enter>",
    "<wait3m>",

    // Still running from the ISO here: mount the freshly installed root and
    // make it reachable, since setup-alpine has no answer for either of these.
    "mount /dev/vda2 /mnt<enter><wait5>",
    "chroot /mnt /bin/sh -c 'echo \"root:${var.root_password}\" | chpasswd'<enter><wait5>",
    "chroot /mnt /bin/sh -c 'sed -i \"s/^#*PermitRootLogin.*/PermitRootLogin yes/\" /etc/ssh/sshd_config'<enter><wait5>",
    "umount /mnt<enter><wait5>",

    "reboot<enter>",
  ]
}

build {
  name    = "base"
  sources = ["source.qemu.alpine"]

  // The guest names itself on every boot; see the script for why the name is
  // not baked into the image.
  provisioner "file" {
    source      = "${path.root}/files/hostname-randomize"
    destination = "/etc/init.d/hostname-randomize"
  }

  provisioner "file" {
    source      = "${path.root}/files/hostname-randomize.conf"
    destination = "/etc/conf.d/hostname-randomize"
  }

  provisioner "shell" {
    inline = [
      "apk update",
      "apk upgrade --no-cache",
      // Python is what the Ansible roles from DESIGN.md section 4 will need.
      "apk add --no-cache python3",
      "rc-update add sshd default",

      // The image is headless, so without a serial console the only way to see
      // a guest that fails to reach sshd is a VNC window. Put the kernel on
      // ttyS0, which is what `make packer run-<image>` attaches to.
      //
      // Only the kernel needs changing: alpine-virt already ships an active
      // getty on ttyS0 at this speed. Uncommenting the second, dormant ttyS0
      // line in /etc/inittab gave two gettys respawning on one device, which
      // split typed input between them and made every console login fail.
      "sed -i 's|^default_kernel_opts=\"\\(.*\\)\"|default_kernel_opts=\"\\1 console=ttyS0,115200\"|' /etc/update-extlinux.conf",
      "update-extlinux",
      "test \"$(grep -c '^ttyS0::' /etc/inittab)\" -eq 1",

      // Runs in the boot runlevel, before the hostname service and the network.
      "chmod +x /etc/init.d/hostname-randomize",
      "rc-update add hostname-randomize boot",

      // Leave no build fingerprints for derived images to inherit.
      "rm -rf /var/cache/apk/*",
    ]
  }

  post-processor "manifest" {
    output     = "${var.output_directory}/manifest.json"
    strip_path = true
  }
}
