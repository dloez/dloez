variable "state_passphrase" {
  description = "Passphrase for OpenTofu state and plan encryption (at least 16 characters). Supplied as TF_VAR_state_passphrase from 1Password."
  type        = string
  sensitive   = true
}

variable "zone" {
  description = "UpCloud zone of the server, set in casper.auto.tfvars. Changing it would replace the server, which prevent_destroy blocks."
  type        = string
}

variable "plan" {
  description = "UpCloud server plan, set in casper.auto.tfvars: the smallest plan meeting Pangolin's minimum of 1 vCPU and 2 GB RAM. Changing it resizes the server in place; its disk keeps its size."
  type        = string
}

variable "disk_size" {
  description = "Size in GB of the server's disk; matches the storage included in the plan, so nothing is billed on top. Read only when the server is created."
  type        = number
  default     = 20
}

variable "template" {
  description = "UpCloud public template name, or the UUID of a private template to rebuild from. Read only when the server is created."
  type        = string
  default     = "Ubuntu Server 24.04 LTS (Noble Numbat)"
}

variable "name" {
  description = "Location name: the server's hostname and title and the value of its homelab label."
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

variable "home_ipv4" {
  description = "The home network's static public IPv4, the only source allowed to query the secondary DNS (UDP/TCP 53, TCP 853). From 1Password through op.env."
  type        = string
  sensitive   = true
}

variable "base_domain" {
  description = "Cloudflare zone and Pangolin base domain."
  type        = string
  default     = "enbraile.vip"
}

variable "dashboard_zone" {
  description = "Cloudflare zone of the Pangolin dashboard's hostname."
  type        = string
  default     = "dloez.dev"
}

variable "dashboard_hostname" {
  description = "Hostname of the Pangolin dashboard and API, in dashboard_zone."
  type        = string
  default     = "pangolin.dloez.dev"
}

variable "vultr_region" {
  description = "Vultr region of the server, set in casper.auto.tfvars. Changing it would replace the server, which prevent_destroy blocks."
  type        = string
}

variable "vultr_plan" {
  description = "Vultr plan of the server, set in casper.auto.tfvars: the smallest meeting Pangolin's minimum of 1 vCPU and 2 GB RAM. Changing it resizes the server in place."
  type        = string
}

variable "vultr_os" {
  description = "Name of the Vultr operating system the server is created with. The instance ignores later changes to its os_id, but the vultr_os lookup runs on every plan, so a name Vultr retires fails every plan until it is updated."
  type        = string
  default     = "Ubuntu 24.04 LTS x64"
}
