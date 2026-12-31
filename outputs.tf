output "arns" {
  description = "Map of certificate name to ARN. ACM may not have issued a requested certificate yet: see validated_arns."
  value       = { for name, c in aws_acm_certificate.this : name => c.arn }
}

output "certificates" {
  description = "Map of certificate name to the whole aws_acm_certificate resource. Sensitive, because the resource has the private_key argument."
  value       = aws_acm_certificate.this
  sensitive   = true
}

output "domain_validation_records" {
  description = "Map of certificate name to the DNS records that validate it, keyed by domain name: name, type and value. Create them in whichever DNS hosts the zone and leave them there, because ACM looks them up again at every renewal. A domain and its wildcard share one record. Empty for a certificate that DNS does not validate."
  value = {
    for name, c in aws_acm_certificate.this : name => {
      for option in c.domain_validation_options : option.domain_name => {
        name  = option.resource_record_name
        type  = option.resource_record_type
        value = option.resource_record_value
      }
    }
  }
}

output "not_after" {
  description = "Map of certificate name to the date and time it expires, in RFC 3339. Empty until ACM has issued a requested certificate. Watch it for an imported one, which AWS does not renew."
  value       = { for name, c in aws_acm_certificate.this : name => c.not_after }
}

output "statuses" {
  description = "Map of certificate name to its status when Terraform last read it, such as PENDING_VALIDATION or ISSUED."
  value       = { for name, c in aws_acm_certificate.this : name => c.status }
}

output "types" {
  description = "Map of certificate name to where it came from: AMAZON_ISSUED, IMPORTED or PRIVATE."
  value       = { for name, c in aws_acm_certificate.this : name => c.type }
}

output "validated_arns" {
  description = "Map of certificate name to ARN, for the certificates with wait_for_validation = true, once ACM has issued them. A listener or a distribution that takes its ARN from here waits for a certificate that works."
  value       = { for name, v in aws_acm_certificate_validation.this : name => v.certificate_arn }
}
