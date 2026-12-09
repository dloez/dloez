output "tom_backups_bucket" {
  value = b2_bucket.tom_backups.bucket_name
}

output "tom_longhorn_application_key_id" {
  value     = b2_application_key.tom_longhorn.application_key_id
  sensitive = true
}

output "tom_longhorn_application_key" {
  value     = b2_application_key.tom_longhorn.application_key
  sensitive = true
}

output "casper_monitoring_application_key_id" {
  value     = b2_application_key.casper_monitoring.application_key_id
  sensitive = true
}

output "casper_monitoring_application_key" {
  value     = b2_application_key.casper_monitoring.application_key
  sensitive = true
}
