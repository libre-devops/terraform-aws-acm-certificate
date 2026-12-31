<!--
  Header for the complete example README. Edit this file, then run `just docs`
  (or ./Sort-LdoTerraform.ps1 -IncludeExamples) to regenerate the section between the markers.
  The example's main.tf is embedded into the README automatically (see .terraform-docs.yml).
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="200">
    </picture>
  </a>
</div>

# Complete example

A certificate requested from ACM for a domain and its wildcard, validated by DNS, and an imported
certificate, both tagged. The environment comes from the Terraform workspace
(`terraform.workspace`), not a variable. Run it with `just e2e complete`, which applies the stack
then always destroys it.

The requested certificate stays pending: the output `domain_validation_records` says which records
to create, and nothing here creates them. A pending certificate costs nothing and is deleted on
destroy. Set `domain_name` to a domain of your own to try the whole of it. The module warns at plan
that the imported certificate is not renewed by AWS, which is expected.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)

<!-- BEGIN_TF_DOCS -->
## Example configuration

```hcl
locals {
  region = lookup(var.regions, var.loc, "eu-west-2")

  requested_name = "acm-${var.short}-${var.loc}-${terraform.workspace}-cmp-001"
  imported_name  = "acm-${var.short}-${var.loc}-${terraform.workspace}-cmp-002"
}

module "tags" {
  source  = "libre-devops/tags/aws"
  version = "~> 6.0"

  environment = "prd"
  cost_centre = "1888/67"
  owner       = "platform@example.com"

  deployed_branch = var.deployed_branch
  deployed_repo   = var.deployed_repo

  additional_tags = {
    Application = "terraform-aws-acm-certificate"
    ManagedBy   = "Terraform"
  }
}

# A self-signed certificate that stands in for one from another certificate authority. Its key is
# in this state, because tls_private_key keeps it there.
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

# Complete call: a certificate requested from ACM, and an imported one.
module "acm" {
  source = "../../"

  region = local.region
  tags   = module.tags.tags

  certificates = {
    # Requested, and validated by DNS. It stays PENDING_VALIDATION until the records in the output
    # domain_validation_records exist, so nothing here waits for it.
    (local.requested_name) = {
      domain_name               = var.domain_name
      subject_alternative_names = ["*.${var.domain_name}"]
      key_algorithm             = "RSA_2048"
      validation_method         = "DNS"
      wait_for_validation       = false
      tags                      = { Component = "web" }

      options = {
        certificate_transparency_logging_preference = "ENABLED"
        export                                      = "DISABLED"
      }
    }

    # Imported. A self-signed certificate has no certificate_chain: one from a certificate authority
    # usually has. Raise private_key_wo_version to send the key again on its own.
    (local.imported_name) = {
      certificate_body       = tls_self_signed_cert.this.cert_pem
      private_key_wo_version = 1
    }
  }

  # Write-only, never stored by the module. Keyed by the same name as the entry in certificates.
  private_keys = {
    (local.imported_name) = tls_private_key.this.private_key_pem
  }
}
```

## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | >= 6.47.0, < 7.0.0 |
| <a name="requirement_tls"></a> [tls](#requirement\_tls) | >= 4.0.0, < 5.0.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_tls"></a> [tls](#provider\_tls) | >= 4.0.0, < 5.0.0 |

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_acm"></a> [acm](#module\_acm) | ../../ | n/a |
| <a name="module_tags"></a> [tags](#module\_tags) | libre-devops/tags/aws | ~> 6.0 |

## Resources

| Name | Type |
| ---- | ---- |
| [tls_private_key.this](https://registry.terraform.io/providers/hashicorp/tls/latest/docs/resources/private_key) | resource |
| [tls_self_signed_cert.this](https://registry.terraform.io/providers/hashicorp/tls/latest/docs/resources/self_signed_cert) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_deployed_branch"></a> [deployed\_branch](#input\_deployed\_branch) | Git branch the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_branch. | `string` | `""` | no |
| <a name="input_deployed_repo"></a> [deployed\_repo](#input\_deployed\_repo) | Repository URL the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_repo. | `string` | `""` | no |
| <a name="input_domain_name"></a> [domain\_name](#input\_domain\_name) | Domain name to request the certificate for, along with its wildcard. Use one of your own: the certificate is issued only when its DNS records exist. | `string` | `"acm-example.libredevops.org"` | no |
| <a name="input_loc"></a> [loc](#input\_loc) | Outfix: short AWS region code used in resource names (for example euw2). | `string` | `"euw2"` | no |
| <a name="input_regions"></a> [regions](#input\_regions) | Map of short region codes to AWS region names. | `map(string)` | <pre>{<br/>  "eun1": "eu-north-1",<br/>  "euw1": "eu-west-1",<br/>  "euw2": "eu-west-2",<br/>  "use1": "us-east-1"<br/>}</pre> | no |
| <a name="input_short"></a> [short](#input\_short) | Infix: short product code used in resource names. | `string` | `"ldo"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_domain_validation_records"></a> [domain\_validation\_records](#output\_domain\_validation\_records) | Map of certificate name to the DNS records to create, keyed by domain name. |
| <a name="output_not_after"></a> [not\_after](#output\_not\_after) | Map of certificate name to the date and time it expires. |
| <a name="output_statuses"></a> [statuses](#output\_statuses) | Map of certificate name to its status. |
| <a name="output_types"></a> [types](#output\_types) | Map of certificate name to where it came from. |
<!-- END_TF_DOCS -->
