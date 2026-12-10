terraform {
  required_version = ">= 1.10.0"

  required_providers {
    b2 = {
      source  = "backblaze/b2"
      version = "0.15.0"
    }
  }

  backend "s3" {
    key                         = "sully/terraform.tfstate"
    workspace_key_prefix        = "sully"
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

provider "b2" {}
