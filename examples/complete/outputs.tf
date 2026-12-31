output "domain_validation_records" {
  description = "Map of certificate name to the DNS records to create, keyed by domain name."
  value       = module.acm.domain_validation_records
}

output "not_after" {
  description = "Map of certificate name to the date and time it expires."
  value       = module.acm.not_after
}

output "statuses" {
  description = "Map of certificate name to its status."
  value       = module.acm.statuses
}

output "types" {
  description = "Map of certificate name to where it came from."
  value       = module.acm.types
}
