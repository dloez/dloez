terraform {
  required_version = ">= 1.10.0"

  required_providers {
    upcloud = {
      source  = "UpCloudLtd/upcloud"
      version = "5.50.1"
    }
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "5.30.0"
    }
    vultr = {
      source  = "vultr/vultr"
      version = "2.34.0"
    }
  }

  backend "s3" {
    key                         = "casper/terraform.tfstate"
    workspace_key_prefix        = "casper"
    skip_credentials_validation = true
    skip_region_validation      = true
    skip_requesting_account_id  = true
    skip_metadata_api_check     = true
    skip_s3_checksum            = true
  }

  encryption {
    key_provider "pbkdf2" "state" {
      passphrase = var.state_passphrase
    }

    method "aes_gcm" "state" {
      keys = key_provider.pbkdf2.state
    }

    state {
      method   = method.aes_gcm.state
      enforced = true
    }

    plan {
      method   = method.aes_gcm.state
      enforced = true
    }
  }
}

provider "upcloud" {}

provider "cloudflare" {}

provider "vultr" {}
