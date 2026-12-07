variable "state_passphrase" {
  description = "Passphrase for OpenTofu state and plan encryption (at least 16 characters). Supplied as TF_VAR_state_passphrase from 1Password."
  type        = string
  sensitive   = true
}

variable "location" {
  description = "Hetzner location for the server, its volume and its primary IPs."
  type        = string
  default     = "hel1"
}

variable "server_type" {
  description = "Hetzner server type: the smallest x86 type orderable in the location with at least 1 vCPU and 2 GB RAM (Pangolin's minimum). Checked by hand in the Hetzner Console and set in casper.auto.tfvars. Changing it resizes the server in place after powering it off."
  type        = string
}

variable "image" {
  description = "Hetzner OS image, or the ID of a snapshot to rebuild from. Read only when the server is created."
  type        = string
  default     = "ubuntu-24.04"
}

variable "name" {
  description = "Location name: the server's name and hostname, the prefix of every Hetzner resource, and the value of their homelab label."
  type        = string
  default     = "casper"
}

variable "ssh_public_key" {
  description = "OpenSSH public key allowed to log in as root. Installed only when the server is created."
  type        = string
  sensitive   = true
}

variable "ssh_allowed_cidrs" {
  description = "Source CIDRs allowed to reach TCP 22. Empty keeps SSH closed. Set only from the owner's machine with -var, never in CI."
  type        = list(string)
  sensitive   = true
  default     = []
}


variable "base_domain" {
  description = "Cloudflare zone and Pangolin base domain."
  type        = string
  default     = "enbraile.vip"
}

variable "dashboard_hostname" {
  description = "Hostname of the Pangolin dashboard and API."
  type        = string
  default     = "pangolin.enbraile.vip"
}
