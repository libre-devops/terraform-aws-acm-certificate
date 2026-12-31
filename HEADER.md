<!--
  Keep the title and badges OUTSIDE the centered <div>: the Terraform Registry's markdown renderer
  does not parse markdown inside an HTML block, so a # heading or [![badge]] in the div renders as
  literal text on the registry. Only the logo (HTML) goes in the div.
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="300">
    </picture>
  </a>
</div>

# Terraform AWS ACM Certificate

AWS Certificate Manager certificates keyed by name: requested and validated by DNS, issued by a private CA, or imported with the private key kept out of Terraform state.

[![CI](https://github.com/libre-devops/terraform-aws-acm-certificate/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/terraform-aws-acm-certificate/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/libre-devops/terraform-aws-acm-certificate?sort=semver&label=release)](https://github.com/libre-devops/terraform-aws-acm-certificate/releases/latest)
[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
[![License](https://img.shields.io/github/license/libre-devops/terraform-aws-acm-certificate)](./LICENSE)

---

## Overview

A certificate has no name in AWS, so the key of the `certificates` map is a name of your own and
becomes the `Name` tag. Each certificate is one of three kinds:

| Kind | What you give | Who renews it |
|------|---------------|---------------|
| Requested: a public certificate from ACM | `domain_name` | AWS, while an AWS service uses the certificate and its DNS records stay in place |
| Private: issued by a CA in AWS Private CA | `domain_name` and `certificate_authority_arn` | AWS, once the certificate is used by an AWS service or has been exported |
| Imported: made anywhere else | `certificate_body`, and its key in `private_keys` | You |

They are built with these defaults:

| Setting | Default | Why |
|---------|---------|-----|
| `validation_method` | `DNS` | ACM [renews a certificate validated by DNS](https://docs.aws.amazon.com/acm/latest/userguide/dns-renewal-validation.html) by itself. `EMAIL` needs a person to click a link at every renewal, and [AWS ends it during 2027](https://aws.amazon.com/blogs/security/aws-certificate-manager-will-discontinue-email-validation-to-prove-domain-validation-for-certificates/): no new requests after 31 March, no renewals after 30 September. |
| `key_algorithm` | `RSA_2048` | What ACM uses when nothing is said. It also makes `EC_prime256v1` and `EC_secp384r1` keys. [CloudFront](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/cnames-and-https-requirements.html) and an [Application Load Balancer](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/https-listener-certificates.html) take all three. |
| `options.certificate_transparency_logging_preference` | `ENABLED` | A browser may refuse a public certificate that is in no [certificate transparency log](https://docs.aws.amazon.com/acm/latest/userguide/acm-concepts.html#concept-transparency). ACM logs every one and no longer offers an opt-out, so the domain names in it are public. |
| `options.export` | `DISABLED` | The private key of a requested certificate stays in ACM. |
| `wait_for_validation` | false | The DNS records are usually made after this module has run, from its output, so waiting for them here would last until it timed out. |
| the private key of an imported certificate | written through `private_key_wo` | A write-only argument is sent to AWS and never stored in the plan or the state, so reading the state does not give the key away. |

The outputs are maps by certificate name. `arns` is what a listener or a distribution takes, and
`validated_arns` the same for the certificates that the module waited for. `domain_validation_records`
holds the DNS records to create; `statuses`, `types` and `not_after` describe the certificates, and
`certificates` holds the whole resources. That last one is sensitive.

### Validating a requested certificate

A requested certificate stays `PENDING_VALIDATION` until its DNS records exist.
`domain_validation_records` gives the name, type and value of each one, by domain name: create them
in whichever DNS hosts the zone (Route 53, Cloudflare, Azure DNS) and leave them there, because ACM
looks them up again at every renewal. The zone has to be public. A domain and its wildcard
[share one record](https://docs.aws.amazon.com/acm/latest/userguide/dns-validation.html), so create
it once.

ACM gives up after 72 hours without the records. The certificate is then `VALIDATION_TIMED_OUT`, and
the next apply requests a new one.

When the same apply makes the records, set `wait_for_validation = true`, give the records' names in
`validation_record_fqdns`, and take the ARN from `validated_arns`: whatever uses it is made only when
the certificate works. [Usage](#usage) shows it.

### Importing a certificate

The `certificates` map holds no private keys. A key goes under the certificate's name in
`private_keys`, an ephemeral variable that is never stored, or in `private_keys_in_state`, for a key
that this state holds already.

AWS does [not renew an imported certificate](https://docs.aws.amazon.com/acm/latest/userguide/import-certificate.html),
so the module warns at every plan that one is there: `not_after` is the date to watch. Before then,
put the new body and key under the same name. They are
[imported over the old ones](https://docs.aws.amazon.com/acm/latest/userguide/import-reimport.html)
and the ARN stays the same. The type and size of the key cannot change that way: give such a
certificate a new name.

### Region, quota and cost

A certificate belongs to one Region. CloudFront takes certificates from `us-east-1` only, and a load
balancer from its own Region: call the module once for each `region`. A certificate takes 10 domain
names until you [ask for more](https://docs.aws.amazon.com/acm/latest/userguide/acm-limits.html), up
to 100. Public and imported certificates have no charge; a private CA has. See
[AWS Certificate Manager pricing](https://aws.amazon.com/certificate-manager/pricing/).

### Replacing a certificate

New domain names or another key algorithm make a new certificate. AWS does not
[delete one that is in use](https://docs.aws.amazon.com/acm/latest/userguide/gs-acm-delete.html), so
the module makes the new one first, and deletes the old one after whatever used it has moved over.
AWS does not change `options.export` on a certificate that exists: give the certificate a new name.

## Azure equivalent

| Azure | AWS | Notes |
|-------|-----|-------|
| Azure Key Vault certificate, issued by an integrated CA or imported | AWS Certificate Manager certificate, requested or imported | A Key Vault certificate lives in a vault. An ACM certificate stands on its own in an account and Region. The Libre DevOps module below makes the vault: there is none for the certificate alone. |
| App Service managed certificate, Azure Front Door managed certificate | ACM public certificate | Free, and renewed by AWS. |
| Key Vault certificate auto-renewal | ACM managed renewal | For certificates validated by DNS and for private ones. |
| Key Vault certificate downloaded by a virtual machine | None by default | The key of an ACM public certificate cannot leave AWS unless it was requested with `options.export = "ENABLED"`. Load balancers, CloudFront and API Gateway use it by its ARN. |
| None: a private CA is a partner product | AWS Private CA | Not in this module, which only takes certificates issued by one (`certificate_authority_arn`). |
| Azure DNS record for domain validation | The record in `domain_validation_records` | Not in this module: create it in whichever DNS hosts the zone. |

Libre DevOps Azure module: [terraform-azurerm-keyvault](https://github.com/libre-devops/terraform-azurerm-keyvault).

## Usage

```hcl
module "acm" {
  source  = "libre-devops/acm-certificate/aws"
  version = "~> 6.0"

  tags = module.rg.tags[local.rg_name]

  certificates = {
    (local.certificate_name) = { domain_name = "www.example.com" }
  }
}
```

With the zone in Route 53, one apply can request the certificate, make the records and wait until
ACM has issued it:

```hcl
module "acm" {
  source  = "libre-devops/acm-certificate/aws"
  version = "~> 6.0"

  certificates = {
    (local.certificate_name) = {
      domain_name               = "example.com"
      subject_alternative_names = ["*.example.com"]
      wait_for_validation       = true
    }
  }

  validation_record_fqdns = {
    (local.certificate_name) = [for record in aws_route53_record.validation : record.fqdn]
  }
}

# A domain and its wildcard share a record, so the two are grouped into one.
resource "aws_route53_record" "validation" {
  for_each = {
    for domain, record in module.acm.domain_validation_records[local.certificate_name] :
    trimprefix(domain, "*.") => record...
  }

  zone_id = data.aws_route53_zone.this.zone_id
  name    = each.value[0].name
  type    = each.value[0].type
  records = [each.value[0].value]
  ttl     = 300
}

# Made only when ACM has issued the certificate.
module "next" {
  source = "libre-devops/<module>/aws"

  certificate_arn = module.acm.validated_arns[local.certificate_name]
}
```

## Examples

- [`examples/minimal`](./examples/minimal) - one imported certificate, self-signed in the example.
- [`examples/complete`](./examples/complete) - a certificate requested for a domain and its wildcard,
  with the DNS records to create as an output, and an imported one, with tags.

## Terraform policy

[`policies`](./policies) holds [Terraform policies](https://developer.hashicorp.com/terraform/policy) for
the resources this module manages. In an HCP Terraform or Terraform Enterprise policy set they check
every plan, whichever module or resource block a resource comes from.

| Policy | Resource | What it asks for |
|--------|----------|------------------|
| `validated_by_dns` | `aws_acm_certificate` | Set `validation_method` to `DNS` on a requested certificate, so that ACM can renew it without anybody clicking a link in a message. |
| `certificate_transparency_on` | `aws_acm_certificate` | Leave `certificate_transparency_logging_preference` at `ENABLED` on a requested certificate. ACM logs every public certificate and no longer offers an opt-out. |
| `rsa_key_2048_bits_or_more` | `aws_acm_certificate` | Use an RSA key of 2048 bits or more, or an elliptic curve key, instead of `RSA_1024`. ACM makes no such key itself, so this is about imported certificates. |

They warn and never stop a run, and the module works the same without them. To use them, copy the
folder at a release tag into the repository behind your policy set, and raise `enforcement_level` on
the ones that should stop a run. They need Terraform 1.17 or later. `just policy` checks them with
[`tfpolicy`](https://developer.hashicorp.com/terraform/policy/install), and the
[Terraform policy standards](https://libredevops.org/docs/documents/terraform-policy-standards) say how
they are written.

## Developing

Local work needs **PowerShell 7+** and **[`just`](https://github.com/casey/just)**, because the recipes
wrap the [LibreDevOpsHelpers](https://www.powershellgallery.com/packages/LibreDevOpsHelpers)
PowerShell module (the same engine the `libre-devops/terraform-aws` action runs in CI). Install
just with `brew install just`, or `uv tool add rust-just` then `uv run just <recipe>`.

Run `just` to list recipes: `just update-ldo-pwsh` (install or force-update LibreDevOpsHelpers from
PSGallery), `just validate`, `just scan` (Trivy only), `just pwsh-analyze` (PSScriptAnalyzer only),
`just schema-coverage` (every provider argument and block exposed; needs uv), `just plan`,
`just apply`, `just destroy`, `just e2e`, `just test`, `just policy` (the Terraform policies and
their tests; needs tfpolicy), and `just docs` (the plan/apply/destroy
recipes mirror the action; `just e2e` applies an example then always destroys it, defaulting to
`minimal`, so nothing is left running). Releasing is also `just`:
`just increment-release [patch|minor|major]` bumps, tags, and publishes a GitHub release, and the
Terraform Registry picks up the tag.

## Security scan exceptions

This module is scanned with [Trivy](https://github.com/aquasecurity/trivy); HIGH and CRITICAL
findings fail the build. Any waiver is a deliberate, reviewed decision, never a way to quiet a
finding that should be fixed. Waivers live in [`.trivyignore.yaml`](./.trivyignore.yaml) (the
machine-applied source of truth, passed to Trivy with `--ignorefile`) and are mirrored in the table
below so the reason is auditable.

| Trivy ID | Resource | Finding | Justification |
|----------|----------|---------|---------------|
| _None_   |          |         |               |

To add an exception: add an entry to `.trivyignore.yaml` (`id`, optional `paths` to scope it, and a
`statement` recording why), then add a matching row here. Both the file and this table are reviewed
in the pull request.

## Reference

The Requirements, Providers, Inputs, Outputs, and Resources below are generated by `terraform-docs`.
