# check blocks run after every plan and apply and emit a warning (without blocking) when an
# invariant is violated. They are the place to enforce module-wide consistency.

# The module does nothing without at least one certificate.
check "has_certificates" {
  assert {
    condition     = length(var.certificates) > 0
    error_message = "No certificates were supplied, so this module creates nothing."
  }
}

# ACM renews a certificate validated by DNS with nobody involved, so DNS is the baseline.
check "certificates_validate_by_dns" {
  assert {
    condition     = alltrue([for c in values(var.certificates) : c.validation_method != "EMAIL"])
    error_message = "A certificate has validation_method = EMAIL, so somebody has to click a link in a message at every renewal. AWS takes no new request for one after 31 March 2027 and renews none after 30 September 2027. Use DNS where you can add a record to the zone."
  }
}

# Nothing renews an imported certificate, so this always reminds.
check "imported_certificates_are_renewed_by_you" {
  assert {
    condition     = !anytrue(values(local.imported))
    error_message = "A certificate is imported, and AWS does not renew an imported certificate. Watch its date in the output not_after, and import the new one before then."
  }
}

# ACM logs every public certificate, and browsers refuse one that is not logged.
check "certificate_transparency_is_on" {
  assert {
    condition     = alltrue([for c in values(var.certificates) : c.options.certificate_transparency_logging_preference != "DISABLED"])
    error_message = "A certificate has certificate_transparency_logging_preference = DISABLED. AWS no longer offers that opt-out: it logs every public certificate, so the domain names are public either way. Leave the option out."
  }
}

# A key in state can be read by anyone who can read the state, so write-only is the baseline.
check "private_keys_kept_out_of_state" {
  assert {
    condition     = length(local.in_state) == 0
    error_message = "An imported certificate takes its private key from private_keys_in_state, so the key is stored in Terraform state. Fine for a key that is in this state already."
  }
}

# The key of a certificate that cannot be exported never leaves ACM, so that is the baseline.
check "private_keys_cannot_be_exported" {
  assert {
    condition     = alltrue([for c in values(var.certificates) : c.options.export != "ENABLED"])
    error_message = "A certificate has options.export = ENABLED, so anyone allowed acm:ExportCertificate can take its private key out of AWS. Fine for a server that ACM cannot install the certificate on."
  }
}
