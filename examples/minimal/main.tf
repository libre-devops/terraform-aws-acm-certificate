locals {
  region = lookup(var.regions, var.loc, "eu-west-2")

  certificate_name = "acm-${var.short}-${var.loc}-${terraform.workspace}-min-001"
}

# A self-signed certificate, only so that the example needs no domain. Its key is in this state,
# because tls_private_key keeps it there: a real certificate is requested from ACM, not made here.
resource "tls_private_key" "this" {
  algorithm = "RSA"
  rsa_bits  = 2048
}

resource "tls_self_signed_cert" "this" {
  private_key_pem = tls_private_key.this.private_key_pem

  subject {
    common_name = "www.example.com"
  }

  dns_names             = ["www.example.com"]
  validity_period_hours = 720
  allowed_uses          = ["digital_signature", "key_encipherment", "server_auth"]
}

# Minimal call: one imported certificate. The private key goes to ACM through a write-only argument,
# so the module stores none of it.
# The environment comes from the Terraform workspace (terraform.workspace), not a variable.
module "acm" {
  source = "../../"

  certificates = {
    (local.certificate_name) = {
      certificate_body = tls_self_signed_cert.this.cert_pem
    }
  }

  private_keys = {
    (local.certificate_name) = tls_private_key.this.private_key_pem
  }
}
