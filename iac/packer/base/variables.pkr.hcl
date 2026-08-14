variable "alpine_branch" {
  type        = string
  default     = "v3.24"
  description = "Alpine stable branch the ISO is downloaded from."
}

variable "alpine_version" {
  type        = string
  default     = "3.24.1"
  description = "Alpine point release the base image is built from."
}

variable "iso_checksum" {
  type        = string
  default     = "sha256:e73a6241bd5f3c5c2d4d38c02cc52c378c0415a7c888bd292066bf36e0f41a39"
  description = "Checksum of alpine-virt-<version>-x86_64.iso, from latest-releases.yaml."
}

variable "image_name" {
  type        = string
  default     = "alpine-base"
  description = "Base name of the produced qcow2 image."
}

variable "output_directory" {
  type        = string
  default     = "build/base"
  description = "Where the qcow2 lands. Must not exist when the build starts."
}

variable "disk_size" {
  type        = string
  default     = "2G"
  description = "Virtual disk size. Derived images grow from this."
}

variable "memory" {
  type        = number
  default     = 1024
  description = "Guest RAM in MB during the build only."
}

variable "cpus" {
  type        = number
  default     = 2
  description = "Guest CPU count during the build only."
}

// Not marked sensitive on purpose: packer redacts every occurrence of a
// sensitive value from its output, and "providence" is also the repository
// directory name, which turned every path in the build log into <sensitive>.
// This is a documented honeypot credential, not a secret.
variable "root_password" {
  type        = string
  default     = "providence"
  description = "Root password baked into the image so packer and derived builds can log in."
}

variable "admin_user" {
  type        = string
  default     = "providence"
  description = "Unprivileged admin account created by setup-alpine."
}

variable "accelerator" {
  type        = string
  default     = "kvm"
  description = "QEMU accelerator. Use 'none' where /dev/kvm is unavailable."
}

variable "headless" {
  type        = bool
  default     = true
  description = "Run QEMU without a display window."
}
