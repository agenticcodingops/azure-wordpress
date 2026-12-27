# A consumer root that passes the whole module object through, which v5.0.0 planned. A sensitive
# output anywhere in modules/wordpress-site makes this root fail with "Output refers to sensitive
# values", so its plan is the test. It is a root of its own because a suite inside the module cannot
# show that. scripts/tests/run_module_suite.sh runs it with the module's suite.

terraform {
  required_version = ">= 1.6.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.6"
    }
    azapi = {
      source  = "azure/azapi"
      version = ">= 1.13.0, < 3.0"
    }
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "~> 5.0"
    }
  }
}

module "wordpress" {
  # This is the only local caller of the composition module, so Checkov evaluates it here, and only here reports
  # the private endpoint subnet of modules/networking, which has no network security group. The module is as it was;
  # changing its network is not part of a test fixture.
  #checkov:skip=CKV2_AZURE_31:test fixture that is never applied; the finding is in modules/networking, not in this root
  source = "../.."

  project_name  = "outputcheck"
  site_name     = "outputcheck"
  environment   = "nonprod"
  location      = "eastus"
  tenant_id     = "00000000-0000-0000-0000-000000000001"
  custom_domain = "outputcheck.example.com"
  cdn_provider  = "direct"
}

output "wordpress" {
  value = module.wordpress
}
