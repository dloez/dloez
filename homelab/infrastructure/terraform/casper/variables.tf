variable "state_passphrase" {
  description = "Passphrase for OpenTofu state and plan encryption (at least 16 characters). Supplied as TF_VAR_state_passphrase from 1Password."
  type        = string
  sensitive   = true
}

variable "name" {
  description = "Location name: a tag of both servers, and part of every Vultr resource's name (`dloez-<name>-pangolin-server`, `dloez-<name>-vpc`)."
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
  description = "The home network's static public IPv4, the only source allowed to query the secondary DNS (UDP/TCP 53, TCP 853) and to reach the monitoring server's ingest (TCP 443). From 1Password through op.env."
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

variable "region" {
  description = "Vultr region of both servers and their VPC, set in casper.auto.tfvars. Changing it would replace the servers, which prevent_destroy blocks."
  type        = string
}

variable "plan" {
  description = "Vultr plan of the server, set in casper.auto.tfvars: the smallest meeting Pangolin's minimum of 1 vCPU and 2 GB RAM. Changing it resizes the server in place."
  type        = string
}

variable "os" {
  description = "Name of the Vultr operating system the server is created with. The instance ignores later changes to its os_id, but the vultr_os lookup runs on every plan, so a name Vultr retires fails every plan until it is updated."
  type        = string
  default     = "Ubuntu 24.04 LTS x64"
}

variable "snapshot" {
  description = "ID of a Vultr snapshot to create the server from instead of the operating system, when rebuilding it from a backup. Read only when the server is created; empty otherwise."
  type        = string
  default     = ""
}

variable "monitoring_plan" {
  description = "Vultr plan of the monitoring server, set in casper.auto.tfvars. Changing it resizes the server in place."
  type        = string
}

variable "ui_hostname" {
  description = "Hostname of the Pangolin resource in front of the monitoring server's Perses, in dashboard_zone."
  type        = string
  default     = "monitoring.dloez.dev"
}

variable "ingest_hostname" {
  description = "Hostname of the monitoring server's authenticated ingest, in dashboard_zone."
  type        = string
  default     = "ingest.monitoring.dloez.dev"
}
