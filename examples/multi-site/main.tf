# Multi-Site Example with Shared App Service Plan
# Deploy multiple WordPress sites sharing a single App Service Plan

terraform {
  required_version = ">= 1.6.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.6"
    }
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "~> 5.0"
    }
  }
}

# Configure providers
provider "azurerm" {
  # 5.x defaults this to "none". "legacy" is the 4.x registration set.
  resource_provider_registrations = "legacy"
  subscription_id                 = var.azure_subscription_id

  features {
    # 5.x turns both of these off. They were on in 4.x, so plan still
    # rejects an unknown location or resource provider.
    enhanced_validation {
      locations          = true
      resource_providers = true
    }
  }
}

provider "cloudflare" {
  api_token = var.cloudflare_api_token
}

# Get current Azure configuration
data "azurerm_client_config" "current" {}

# ============================================================================
# SHARED INFRASTRUCTURE
# One App Service Plan hosts multiple WordPress sites
# ============================================================================

module "shared" {
  # Pin to a specific version tag for stability
  source = "github.com/agenticcodingops/azure-wordpress//modules/shared-infrastructure?ref=v5.0.0"

  project_name    = var.project_name
  environment     = var.environment
  location        = var.location
  app_service_sku = var.app_service_sku

  tags = var.tags
}

# ============================================================================
# WORDPRESS SITES
# Each site uses the shared App Service Plan
# ============================================================================

module "wordpress_sites" {
  for_each = var.sites
  # Pin to a specific version tag for stability
  source = "github.com/agenticcodingops/azure-wordpress//modules/wordpress-site?ref=v5.0.0"

  project_name  = var.project_name
  site_name     = each.key
  environment   = var.environment
  location      = var.location
  tenant_id     = data.azurerm_client_config.current.tenant_id
  custom_domain = each.value.custom_domain

  # Use shared App Service Plan
  app_service = {
    plan_id           = module.shared.app_service_plan_id
    use_shared_plan   = true
    sku_name          = var.app_service_sku
    always_on         = !startswith(var.app_service_sku, "B") # B-tier doesn't support always_on
    health_check_path = "/wp-includes/images/blank.gif"

    extra_app_settings             = { "WP_ENVIRONMENT_TYPE" = "production" }
    extra_sticky_app_setting_names = ["WP_ENVIRONMENT_TYPE"]
    staging_app_settings_override  = { "WP_ENVIRONMENT_TYPE" = "staging" }
    # Enable only after an edge transform overwrites X-Azure-FDID for this zone.
    cdn_origin_header_name = lookup(var.cdn_origin_header_names, each.key, null)
  }
  cdn_origin_header_values   = lookup(var.cdn_origin_header_values, each.key, [])
  shared_resource_group_name = module.shared.resource_group_name
  shared_plan_sku            = var.app_service_sku

  # ---------------------------------------------------------------------------
  # Data-plane network access. Both Key Vault and Storage DENY public access by
  # default (v2.0.0+); leaving these unset makes a first apply fail. See
  # examples/basic-site/main.tf for the full rationale and the tighter
  # (IP-allow-list) alternative to opening the Key Vault endpoint.
  # ---------------------------------------------------------------------------
  key_vault_public_network_access_enabled = true
  storage_network_rules_default_action    = "Allow"

  # Key Vault lifecycle (v3.0.0) defaults by environment: production true/90,
  # nonprod false/7. Set both explicitly to keep pre-v3.0.0 behaviour on an
  # existing nonprod deployment and avoid a vault replacement.
  #   key_vault_purge_protection_enabled   = true
  #   key_vault_soft_delete_retention_days = 90

  # Cloudflare CDN
  cdn_provider = "cloudflare"
  cloudflare = {
    enabled   = true
    domain    = var.cloudflare_domain
    subdomain = each.value.subdomain
    proxied   = true
  }

  # Database per site (required for isolation)
  database = {
    sku_name        = each.value.database_sku
    storage_size_gb = each.value.database_storage_gb
    # For a new server only: 8.4 on an existing 8.0 server plans an in-place upgrade that cannot be
    # undone. Set "8.0.21" for such a site. docs/operations/mysql-major-version-upgrade.md
    mysql_version = each.value.mysql_version
  }

  # Storage -- backup container for UpdraftPlus
  storage = {
    additional_containers = {
      "wp-backups" = { access_type = "private" }
    }
  }

  tags = var.tags
}

# ============================================================================
# OUTPUTS
# ============================================================================

output "shared_resource_group" {
  description = "Shared resource group name"
  value       = module.shared.resource_group_name
}

output "shared_app_service_plan" {
  description = "Shared App Service Plan ID"
  value       = module.shared.app_service_plan_id
}

output "sites" {
  description = "Deployed WordPress sites"
  value = {
    for site_name, site in module.wordpress_sites : site_name => {
      wordpress_url  = site.wordpress_url
      admin_url      = site.wordpress_admin_url
      resource_group = site.resource_group_name
      app_service    = site.app_service_default_hostname
    }
  }
}
