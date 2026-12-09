output "ipv4" {
  description = "Public IPv4 of the Pangolin server; it belongs to the server."
  value       = local.ipv4
}

output "ipv6" {
  description = "Public IPv6 of the Pangolin server; it belongs to the server."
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
  value       = sort(concat(local.hostnames, [var.dashboard_hostname, var.ui_hostname]))
}

output "managed_files" {
  description = "Every host file cloud-init writes, for sync-host.sh to compare with or push to the live server."
  value       = local.managed_files
  sensitive   = true
}

output "monitoring_ipv4" {
  description = "Public IPv4 of the monitoring server; it belongs to the server."
  value       = local.monitoring_ipv4
}

output "monitoring_ipv6" {
  description = "Public IPv6 of the monitoring server; it belongs to the server."
  value       = local.monitoring_ipv6
}

output "ingest_url" {
  description = "The monitoring server's authenticated ingest, reachable from home only."
  value       = "https://${var.ingest_hostname}"
}

output "monitoring_ssh" {
  description = "SSH command for the monitoring server, usable only while SSH is opened from the owner's machine."
  value       = "ssh root@${local.monitoring_ipv4}"
}

output "monitoring_managed_files" {
  description = "Every host file cloud-init writes on the monitoring server, for sync-host.sh."
  value       = local.monitoring_managed_files
  sensitive   = true
}
