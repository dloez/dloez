output "ipv4" {
  description = "Public IPv4 of casper; a standalone primary IP that outlives the server."
  value       = hcloud_primary_ip.ipv4.ip_address
}

output "ipv6" {
  description = "Public IPv6 of casper; a standalone primary IP that outlives the server."
  value       = cidrhost(hcloud_primary_ip.ipv6.ip_network, 1)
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
  value       = "ssh root@${hcloud_primary_ip.ipv4.ip_address}"
}

output "dns_records" {
  description = "Hostnames with DNS-only records pointing at the server."
  value       = sort(tolist(local.hostnames))
}

output "managed_files" {
  description = "Every host file cloud-init writes, for sync-host.sh to compare with or push to the live server."
  value       = local.managed_files
  sensitive   = true
}
