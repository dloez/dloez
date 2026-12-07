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

output "tom_pkmn_staging_bucket" {
  value = b2_bucket.tom_pkmn_staging.bucket_name
}

output "tom_pkmn_staging_application_key_id" {
  value     = b2_application_key.tom_pkmn_staging.application_key_id
  sensitive = true
}

output "tom_pkmn_staging_application_key" {
  value     = b2_application_key.tom_pkmn_staging.application_key
  sensitive = true
}

output "tom_pkmn_site_application_key_id" {
  value     = b2_application_key.tom_pkmn_site.application_key_id
  sensitive = true
}

output "tom_pkmn_site_application_key" {
  value     = b2_application_key.tom_pkmn_site.application_key
  sensitive = true
}
