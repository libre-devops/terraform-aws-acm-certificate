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

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | >= 6.47.0, < 7.0.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_aws"></a> [aws](#provider\_aws) | >= 6.47.0, < 7.0.0 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [aws_acm_certificate.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/acm_certificate) | resource |
| [aws_acm_certificate_validation.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/acm_certificate_validation) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_certificates"></a> [certificates](#input\_certificates) | Certificates to create, keyed by a name of your own. A certificate has no name in AWS, so the<br/>key becomes its Name tag, 1 to 256 characters. A certificate belongs to one Region: CloudFront<br/>takes certificates from us-east-1 only, a load balancer from its own Region.<br/><br/>Each certificate is one of three kinds:<br/>- Requested from ACM, a public certificate: domain\_name.<br/>- Issued by a private CA: domain\_name and certificate\_authority\_arn, a CA in AWS Private CA that<br/>  exists. The module does not create it.<br/>- Imported: certificate\_body, with its private key under the same name in private\_keys or<br/>  private\_keys\_in\_state.<br/><br/>Secure defaults: a requested certificate is validated by DNS (validation\_method = DNS), its<br/>private key cannot be exported (options.export = DISABLED), and the private key of an imported<br/>one is written through a write-only argument and never stored in state.<br/><br/>REQUESTED OR PRIVATE: domain\_name is the first name, up to 64 characters, and<br/>subject\_alternative\_names the others, up to 253 each. *.example.com covers one level of names<br/>under example.com, and not example.com itself. AWS allows 10 names in a certificate until you<br/>ask for more, and never more than 100. key\_algorithm is RSA\_2048 when unset, or EC\_prime256v1 or<br/>EC\_secp384r1; a private CA signs only keys of its own family, RSA or elliptic curve.<br/><br/>REQUESTED: validation\_method is DNS when unset, and the output domain\_validation\_records says<br/>which records to make. EMAIL asks a person to click a link now and at every renewal, and AWS<br/>ends it during 2027; validation\_options then maps a domain name to the parent domain whose<br/>mailboxes get the message.<br/>options takes certificate\_transparency\_logging\_preference (ENABLED when unset) and export<br/>(DISABLED when unset). AWS does not change export on a certificate that exists.<br/><br/>wait\_for\_validation = true waits until ACM has issued the certificate, which it does when the DNS<br/>records exist. Use it when the same apply makes the records, and see validation\_record\_fqdns:<br/>otherwise the apply waits until it times out. timeouts sets how long, in create; unset, it is the<br/>provider's 75m.<br/><br/>PRIVATE: ACM renews the certificate 60 days before it ends. early\_renewal\_duration starts that<br/>earlier, such as P90D or 2160h.<br/><br/>IMPORTED: certificate\_body and certificate\_chain are PEM. Leave the chain out when there is none,<br/>as for a self-signed certificate. AWS does not renew an imported certificate: put the new body<br/>here and the new key under the same name, and the ARN stays the same. The key goes along with a<br/>new body; raise private\_key\_wo\_version, which starts at 1, only to send the key again on its own.<br/><br/>tags are added to the module's tags. | <pre>map(object({<br/>    # Requested, or issued by a private CA.<br/>    domain_name               = optional(string)<br/>    subject_alternative_names = optional(set(string), [])<br/>    key_algorithm             = optional(string)<br/><br/>    # Requested only.<br/>    validation_method  = optional(string)<br/>    validation_options = optional(map(string), {})<br/>    options = optional(object({<br/>      certificate_transparency_logging_preference = optional(string)<br/>      export                                      = optional(string)<br/>    }), {})<br/>    wait_for_validation = optional(bool, false)<br/>    timeouts = optional(object({<br/>      create = optional(string)<br/>    }), {})<br/><br/>    # Issued by a private CA only.<br/>    certificate_authority_arn = optional(string)<br/>    early_renewal_duration    = optional(string)<br/><br/>    # Imported only. The private key itself is never given here.<br/>    certificate_body       = optional(string)<br/>    certificate_chain      = optional(string)<br/>    private_key_wo_version = optional(number)<br/><br/>    tags = optional(map(string), {})<br/>  }))</pre> | `{}` | no |
| <a name="input_private_keys"></a> [private\_keys](#input\_private\_keys) | The private keys of imported certificates, keyed by the same name used in certificates, as<br/>unencrypted PEM. This is the default way to give a key. The variable is ephemeral: its values are<br/>used only during the run, written through the provider's write-only private\_key\_wo, and never<br/>stored in the plan or the state. A name goes in this map or in private\_keys\_in\_state, never in<br/>both. | `map(string)` | `{}` | no |
| <a name="input_private_keys_in_state"></a> [private\_keys\_in\_state](#input\_private\_keys\_in\_state) | Private keys written through the provider's private\_key argument instead, so they are kept in<br/>Terraform state (marked sensitive), keyed by the same name used in certificates. Anyone who can<br/>read the state can read them. In return Terraform follows the key: a change here is planned and<br/>imported with no private\_key\_wo\_version bump. Use it for a key that is in this state already;<br/>use private\_keys otherwise. | `map(string)` | `{}` | no |
| <a name="input_region"></a> [region](#input\_region) | Region to create the certificates in. Unset means the provider's region. A certificate for CloudFront goes in us-east-1. | `string` | `null` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags to apply to the certificates. Each one also gets a Name tag, which is its own name. | `map(string)` | `{}` | no |
| <a name="input_validation_record_fqdns"></a> [validation\_record\_fqdns](#input\_validation\_record\_fqdns) | The full names of the DNS records that validate a certificate, keyed by the certificate's name,<br/>for certificates with wait\_for\_validation = true whose records the same apply makes. Give the<br/>names from the records themselves (aws\_route53\_record's fqdn), so that the wait starts after the<br/>records are made, and stops at once with an error when one is missing. It is a variable of its<br/>own because the records are built from this module's output: inside certificates the two would<br/>form a cycle. Left out, the module waits for the certificate and looks at no records. | `map(set(string))` | `{}` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_arns"></a> [arns](#output\_arns) | Map of certificate name to ARN. ACM may not have issued a requested certificate yet: see validated\_arns. |
| <a name="output_certificates"></a> [certificates](#output\_certificates) | Map of certificate name to the whole aws\_acm\_certificate resource. Sensitive, because the resource has the private\_key argument. |
| <a name="output_domain_validation_records"></a> [domain\_validation\_records](#output\_domain\_validation\_records) | Map of certificate name to the DNS records that validate it, keyed by domain name: name, type and value. Create them in whichever DNS hosts the zone and leave them there, because ACM looks them up again at every renewal. A domain and its wildcard share one record. Empty for a certificate that DNS does not validate. |
| <a name="output_not_after"></a> [not\_after](#output\_not\_after) | Map of certificate name to the date and time it expires, in RFC 3339. Empty until ACM has issued a requested certificate. Watch it for an imported one, which AWS does not renew. |
| <a name="output_statuses"></a> [statuses](#output\_statuses) | Map of certificate name to its status when Terraform last read it, such as PENDING\_VALIDATION or ISSUED. |
| <a name="output_types"></a> [types](#output\_types) | Map of certificate name to where it came from: AMAZON\_ISSUED, IMPORTED or PRIVATE. |
| <a name="output_validated_arns"></a> [validated\_arns](#output\_validated\_arns) | Map of certificate name to ARN, for the certificates with wait\_for\_validation = true, once ACM has issued them. A listener or a distribution that takes its ARN from here waits for a certificate that works. |
<!-- END_TF_DOCS -->
