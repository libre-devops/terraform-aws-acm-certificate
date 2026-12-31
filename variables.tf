variable "certificates" {
  description = <<-EOT
    Certificates to create, keyed by a name of your own. A certificate has no name in AWS, so the
    key becomes its Name tag, 1 to 256 characters. A certificate belongs to one Region: CloudFront
    takes certificates from us-east-1 only, a load balancer from its own Region.

    Each certificate is one of three kinds:
    - Requested from ACM, a public certificate: domain_name.
    - Issued by a private CA: domain_name and certificate_authority_arn, a CA in AWS Private CA that
      exists. The module does not create it.
    - Imported: certificate_body, with its private key under the same name in private_keys or
      private_keys_in_state.

    Secure defaults: a requested certificate is validated by DNS (validation_method = DNS), its
    private key cannot be exported (options.export = DISABLED), and the private key of an imported
    one is written through a write-only argument and never stored in state.

    REQUESTED OR PRIVATE: domain_name is the first name, up to 64 characters, and
    subject_alternative_names the others, up to 253 each. *.example.com covers one level of names
    under example.com, and not example.com itself. AWS allows 10 names in a certificate until you
    ask for more, and never more than 100. key_algorithm is RSA_2048 when unset, or EC_prime256v1 or
    EC_secp384r1; a private CA signs only keys of its own family, RSA or elliptic curve.

    REQUESTED: validation_method is DNS when unset, and the output domain_validation_records says
    which records to make. EMAIL asks a person to click a link now and at every renewal, and AWS
    ends it during 2027; validation_options then maps a domain name to the parent domain whose
    mailboxes get the message.
    options takes certificate_transparency_logging_preference (ENABLED when unset) and export
    (DISABLED when unset). AWS does not change export on a certificate that exists.

    wait_for_validation = true waits until ACM has issued the certificate, which it does when the DNS
    records exist. Use it when the same apply makes the records, and see validation_record_fqdns:
    otherwise the apply waits until it times out. timeouts sets how long, in create; unset, it is the
    provider's 75m.

    PRIVATE: ACM renews the certificate 60 days before it ends. early_renewal_duration starts that
    earlier, such as P90D or 2160h.

    IMPORTED: certificate_body and certificate_chain are PEM. Leave the chain out when there is none,
    as for a self-signed certificate. AWS does not renew an imported certificate: put the new body
    here and the new key under the same name, and the ARN stays the same. The key goes along with a
    new body; raise private_key_wo_version, which starts at 1, only to send the key again on its own.

    tags are added to the module's tags.
  EOT
  type = map(object({
    # Requested, or issued by a private CA.
    domain_name               = optional(string)
    subject_alternative_names = optional(set(string), [])
    key_algorithm             = optional(string)

    # Requested only.
    validation_method  = optional(string)
    validation_options = optional(map(string), {})
    options = optional(object({
      certificate_transparency_logging_preference = optional(string)
      export                                      = optional(string)
    }), {})
    wait_for_validation = optional(bool, false)
    timeouts = optional(object({
      create = optional(string)
    }), {})

    # Issued by a private CA only.
    certificate_authority_arn = optional(string)
    early_renewal_duration    = optional(string)

    # Imported only. The private key itself is never given here.
    certificate_body       = optional(string)
    certificate_chain      = optional(string)
    private_key_wo_version = optional(number)

    tags = optional(map(string), {})
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for name in keys(var.certificates) : length(name) >= 1 && length(name) <= 256])
    error_message = "Each certificate name must be 1 to 256 characters. It is the certificate's Name tag."
  }

  validation {
    condition     = alltrue([for c in values(var.certificates) : (c.domain_name == null) != (c.certificate_body == null)])
    error_message = "Each certificate is one kind: requested (domain_name), issued by a private CA (domain_name and certificate_authority_arn) or imported (certificate_body, and its private key in private_keys or private_keys_in_state). Give domain_name or certificate_body, not both."
  }

  validation {
    condition     = alltrue([for c in values(var.certificates) : c.domain_name == null ? true : length(c.domain_name) <= 64 && can(regex("^(\\*\\.)?([a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\\.)+[a-zA-Z0-9][a-zA-Z0-9-]{0,61}[a-zA-Z0-9]$", c.domain_name))])
    error_message = "domain_name must be a domain name (www.example.com) or a wildcard (*.example.com) of up to 64 characters. Put a longer name in subject_alternative_names, which takes up to 253, and a shorter one here."
  }

  validation {
    condition     = alltrue(flatten([for c in values(var.certificates) : [for san in c.subject_alternative_names : length(san) <= 253 && can(regex("^(\\*\\.)?([a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\\.)+[a-zA-Z0-9][a-zA-Z0-9-]{0,61}[a-zA-Z0-9]$", san))]]))
    error_message = "Each of subject_alternative_names must be a domain name (www.example.com) or a wildcard (*.example.com) of up to 253 characters."
  }

  validation {
    condition     = alltrue([for c in values(var.certificates) : length(setunion(c.subject_alternative_names, c.domain_name == null ? [] : [c.domain_name])) <= 100])
    error_message = "A certificate takes at most 100 domain names, domain_name included. An account starts with a quota of 10: ask for more in Service Quotas first."
  }

  validation {
    condition     = alltrue([for c in values(var.certificates) : c.key_algorithm == null ? true : contains(["RSA_2048", "EC_prime256v1", "EC_secp384r1"], c.key_algorithm)])
    error_message = "key_algorithm must be RSA_2048, EC_prime256v1 or EC_secp384r1. ACM takes the other algorithms only in an imported certificate, whose key you make."
  }

  validation {
    condition     = alltrue([for c in values(var.certificates) : c.validation_method == null ? true : contains(["DNS", "EMAIL"], c.validation_method)])
    error_message = "validation_method must be DNS or EMAIL. HTTP is only for a certificate that CloudFront requests itself."
  }

  validation {
    condition     = alltrue([for c in values(var.certificates) : length(c.validation_options) == 0 || c.validation_method == "EMAIL"])
    error_message = "validation_options says which domain's mailboxes get the validation message, so it needs validation_method = \"EMAIL\"."
  }

  validation {
    condition = alltrue(flatten([
      for c in values(var.certificates) : [
        for domain, mail_domain in c.validation_options : (domain == c.domain_name || contains(c.subject_alternative_names, domain)) && (domain == mail_domain || endswith(domain, ".${mail_domain}"))
      ]
    ]))
    error_message = "validation_options maps a domain name in the certificate to the same domain or a parent of it, such as \"www.example.com\" = \"example.com\"."
  }

  validation {
    condition     = alltrue(flatten([for c in values(var.certificates) : [for option in [c.options.certificate_transparency_logging_preference, c.options.export] : option == null ? true : contains(["ENABLED", "DISABLED"], option)]]))
    error_message = "options.certificate_transparency_logging_preference and options.export must be ENABLED or DISABLED."
  }

  validation {
    condition = alltrue([
      for c in values(var.certificates) : c.domain_name != null ? true : alltrue([
        length(c.subject_alternative_names) == 0,
        c.key_algorithm == null,
        c.validation_method == null,
        length(c.validation_options) == 0,
        c.options.certificate_transparency_logging_preference == null,
        c.options.export == null,
        c.certificate_authority_arn == null,
        c.early_renewal_duration == null,
      ])
    ])
    error_message = "An imported certificate brings its names and key with it: leave out subject_alternative_names, key_algorithm, validation_method, validation_options, options, certificate_authority_arn and early_renewal_duration."
  }

  validation {
    condition     = alltrue([for c in values(var.certificates) : c.certificate_authority_arn == null ? true : c.validation_method == null && length(c.validation_options) == 0])
    error_message = "A certificate from a private CA is not validated: leave out validation_method and validation_options."
  }

  validation {
    condition     = alltrue([for c in values(var.certificates) : c.early_renewal_duration == null ? true : c.certificate_authority_arn != null])
    error_message = "early_renewal_duration is only for a certificate from a private CA (certificate_authority_arn). ACM decides when it renews a public one."
  }

  validation {
    condition     = alltrue([for c in values(var.certificates) : !c.wait_for_validation || (c.domain_name != null && c.certificate_authority_arn == null)])
    error_message = "wait_for_validation is only for a requested certificate: an imported one, or one from a private CA, has nothing to validate."
  }

  validation {
    condition     = alltrue([for c in values(var.certificates) : c.certificate_chain == null && c.private_key_wo_version == null ? true : c.domain_name == null])
    error_message = "certificate_chain and private_key_wo_version are only for an imported certificate (certificate_body)."
  }

  validation {
    condition     = alltrue(flatten([for c in values(var.certificates) : [for pem in [c.certificate_body, c.certificate_chain] : pem == null ? true : strcontains(pem, "-----BEGIN CERTIFICATE-----")]]))
    error_message = "certificate_body and certificate_chain must be PEM text, which has a line -----BEGIN CERTIFICATE-----."
  }

  validation {
    condition     = alltrue([for c in values(var.certificates) : c.private_key_wo_version == null ? true : c.private_key_wo_version >= 1 && floor(c.private_key_wo_version) == c.private_key_wo_version])
    error_message = "private_key_wo_version must be a whole number of at least 1: start at 1 and raise it to send the key again."
  }

  # The checks across certificates and the two key variables live here only: Terraform orders
  # validations after the variables they read, so checks on both sides would form a cycle.
  validation {
    condition = alltrue([
      for name in concat(keys(var.private_keys), nonsensitive(keys(var.private_keys_in_state))) : try(var.certificates[name].domain_name == null, false)
    ])
    error_message = "Every name in private_keys and private_keys_in_state must be an imported certificate in certificates: ACM makes the key of any other."
  }

  validation {
    condition = alltrue([
      for name, c in var.certificates : c.domain_name != null ? true : contains(keys(var.private_keys), name) != contains(nonsensitive(keys(var.private_keys_in_state)), name)
    ])
    error_message = "Each imported certificate needs its private key under the same name in one place: private_keys, or private_keys_in_state."
  }

  validation {
    condition     = alltrue([for name, c in var.certificates : c.private_key_wo_version == null ? true : !contains(nonsensitive(keys(var.private_keys_in_state)), name)])
    error_message = "private_key_wo_version is for a write-only key: leave it unset for a key in private_keys_in_state, where Terraform sees a change itself."
  }
}

variable "private_keys" {
  description = <<-EOT
    The private keys of imported certificates, keyed by the same name used in certificates, as
    unencrypted PEM. This is the default way to give a key. The variable is ephemeral: its values are
    used only during the run, written through the provider's write-only private_key_wo, and never
    stored in the plan or the state. A name goes in this map or in private_keys_in_state, never in
    both.
  EOT
  type        = map(string)
  default     = {}
  nullable    = false
  ephemeral   = true

  validation {
    condition     = alltrue([for key in values(var.private_keys) : strcontains(key, "PRIVATE KEY-----") && !strcontains(key, "ENCRYPTED")])
    error_message = "Each private key must be unencrypted PEM text: ACM takes no key with a password on it."
  }
}

variable "private_keys_in_state" {
  description = <<-EOT
    Private keys written through the provider's private_key argument instead, so they are kept in
    Terraform state (marked sensitive), keyed by the same name used in certificates. Anyone who can
    read the state can read them. In return Terraform follows the key: a change here is planned and
    imported with no private_key_wo_version bump. Use it for a key that is in this state already;
    use private_keys otherwise.
  EOT
  type        = map(string)
  default     = {}
  nullable    = false
  sensitive   = true

  validation {
    condition     = alltrue([for key in values(var.private_keys_in_state) : strcontains(key, "PRIVATE KEY-----") && !strcontains(key, "ENCRYPTED")])
    error_message = "Each private key must be unencrypted PEM text: ACM takes no key with a password on it."
  }
}

variable "region" {
  description = "Region to create the certificates in. Unset means the provider's region. A certificate for CloudFront goes in us-east-1."
  type        = string
  default     = null
}

variable "tags" {
  description = "Tags to apply to the certificates. Each one also gets a Name tag, which is its own name."
  type        = map(string)
  default     = {}
  nullable    = false
}

variable "validation_record_fqdns" {
  description = <<-EOT
    The full names of the DNS records that validate a certificate, keyed by the certificate's name,
    for certificates with wait_for_validation = true whose records the same apply makes. Give the
    names from the records themselves (aws_route53_record's fqdn), so that the wait starts after the
    records are made, and stops at once with an error when one is missing. It is a variable of its
    own because the records are built from this module's output: inside certificates the two would
    form a cycle. Left out, the module waits for the certificate and looks at no records.
  EOT
  type        = map(set(string))
  default     = {}
  nullable    = false

  validation {
    condition     = alltrue([for name in keys(var.validation_record_fqdns) : try(var.certificates[name].wait_for_validation && var.certificates[name].validation_method != "EMAIL", false)])
    error_message = "Every name in validation_record_fqdns must be a certificate in certificates with wait_for_validation = true and DNS validation."
  }
}
