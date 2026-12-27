# A consumer root that passes the whole module object through, which v5.0.0 planned. A sensitive
# output anywhere in modules/wordpress-site makes this root fail with "Output refers to sensitive
# values", so its plan is the test. It is a root of its own because a suite inside the module cannot
# show that. scripts/tests/run_module_suite.sh runs it with the module's suite. It is never applied.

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

# A consumer root configures its providers; the suite replaces them with mocks.
provider "azurerm" {
  features {}
}

provider "azapi" {}

provider "cloudflare" {}

module "wordpress" {
  source = "../.."

  project_name  = "outputcheck"
  site_name     = "outputcheck"
  environment   = "nonprod"
  location      = "eastus"
  tenant_id     = "00000000-0000-0000-0000-000000000001"
  custom_domain = "outputcheck.example.com"
  cdn_provider  = "direct"
}
