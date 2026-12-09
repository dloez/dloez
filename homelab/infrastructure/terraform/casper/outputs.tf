output "ipv4" {
  description = "Public IPv4 of casper, the Vultr server since the switch; it belongs to the server."
  value       = local.ipv4
}

output "ipv6" {
  description = "Public IPv6 of casper, the Vultr server since the switch; it belongs to the server."
  value       = local.ipv6
}

output "dashboard_url" {
  description = "Pangolin dashboard."
  value       = "https://${var.dashboard_hostname}"
}

output "initial_setup_url" {
  description = "First-run page that takes the setup token from the Pangolin logs."
  value       = "https://${var.dashboard_hostname}/auth/initial-setup"
}

output "ssh" {
  description = "SSH command, usable only while SSH is opened from the owner's machine."
  value       = "ssh root@${local.ipv4}"
}

output "dns_records" {
  description = "Hostnames with DNS-only records pointing at the server."
  value       = sort(concat(local.hostnames, [var.dashboard_hostname]))
}

output "managed_files" {
  description = "Every host file cloud-init writes, for sync-host.sh to compare with or push to the live server."
  value       = local.managed_files
  sensitive   = true
}

output "upcloud_ipv4" {
  description = "Public IPv4 of the UpCloud server, which served as casper until the switch to Vultr."
  value       = local.upcloud_ipv4
}
