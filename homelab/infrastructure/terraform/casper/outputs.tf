output "ipv4" {
  description = "Public IPv4 of casper; it belongs to the server."
  value       = local.ipv4
}

output "ipv6" {
  description = "Public IPv6 of casper; it belongs to the server."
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

output "vultr_ipv4" {
  description = "Public IPv4 of the Vultr server, which takes over as casper at the switch."
  value       = vultr_instance.casper.main_ip
}

output "vultr_ipv6" {
  description = "Public IPv6 of the Vultr server, which takes over as casper at the switch."
  value       = vultr_instance.casper.v6_main_ip
}
