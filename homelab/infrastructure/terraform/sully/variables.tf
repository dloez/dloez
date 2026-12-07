variable "state_passphrase" {
  description = "Passphrase for OpenTofu state and plan encryption (at least 16 characters). Supplied as TF_VAR_state_passphrase from 1Password."
  type        = string
  sensitive   = true
}
