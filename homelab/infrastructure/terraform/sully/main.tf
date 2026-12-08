resource "b2_bucket" "tom_backups" {
  bucket_name = "dloez-tom-backups"
  bucket_type = "allPrivate"

  default_server_side_encryption {
    mode      = "SSE-B2"
    algorithm = "AES256"
  }

  lifecycle_rules {
    file_name_prefix                                       = ""
    days_from_hiding_to_deleting                           = 1
    days_from_starting_to_canceling_unfinished_large_files = 1
  }

  lifecycle {
    prevent_destroy = true
  }
}

resource "b2_application_key" "tom_longhorn" {
  key_name   = "dloez-tom-longhorn"
  bucket_ids = [b2_bucket.tom_backups.bucket_id]
  capabilities = [
    "listAllBucketNames",
    "listBuckets",
    "listFiles",
    "readFiles",
    "writeFiles",
    "deleteFiles",
  ]
}

resource "b2_bucket" "tom_pkmn_staging" {
  bucket_name = "dloez-tom-pkmn-staging"
  bucket_type = "allPrivate"

  default_server_side_encryption {
    mode      = "SSE-B2"
    algorithm = "AES256"
  }

  cors_rules {
    cors_rule_name     = "pkmn-staging"
    allowed_origins    = ["https://staging.pkmn.enbraile.vip"]
    allowed_operations = ["s3_head", "s3_put", "s3_get"]
    allowed_headers    = ["*"]
    expose_headers     = ["etag"]
    max_age_seconds    = 3600
  }

  lifecycle_rules {
    file_name_prefix                                       = ""
    days_from_hiding_to_deleting                           = 1
    days_from_starting_to_canceling_unfinished_large_files = 1
  }
}

resource "b2_application_key" "tom_pkmn_staging" {
  key_name   = "dloez-tom-pkmn-staging"
  bucket_ids = [b2_bucket.tom_pkmn_staging.bucket_id]
  capabilities = [
    "listAllBucketNames",
    "listFiles",
    "readFiles",
    "writeFiles",
  ]
}

data "b2_bucket" "pkmn_site" {
  bucket_name = "pkmn-site-enbraile"
}

resource "b2_application_key" "tom_pkmn_site" {
  key_name   = "dloez-tom-pkmn-site"
  bucket_ids = [data.b2_bucket.pkmn_site.bucket_id]
  capabilities = [
    "listAllBucketNames",
    "listFiles",
    "readFiles",
    "writeFiles",
  ]
}
