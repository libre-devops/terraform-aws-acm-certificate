terraform {
  required_version = ">= 1.17.0, < 2.0.0"

  required_providers {
    # 6.47.0 is the first aws provider with private_key_wo, which keeps an imported key out of state.
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.47.0, < 7.0.0"
    }
  }
}
