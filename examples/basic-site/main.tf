# Basic Single Site Example
# Deploy a single WordPress site with Cloudflare CDN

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

# Deploy WordPress site
module "wordpress" {
  # Pin to a specific version tag for stability
  source = "github.com/agenticcodingops/azure-wordpress//modules/wordpress-site?ref=v5.0.0"

  project_name  = var.project_name
  site_name     = var.site_name
  environment   = var.environment
  location      = var.location
  tenant_id     = data.azurerm_client_config.current.tenant_id
  custom_domain = var.custom_domain

  # ---------------------------------------------------------------------------
  # Data-plane network access. Both Key Vault and Storage DENY public access by
  # default (v2.0.0+). The Key Vault default makes a first apply fail, so it is
  # changed explicitly here; the storage default works and is written out so the
  # choice is visible rather than left as an exercise.
  # ---------------------------------------------------------------------------

  # Terraform is not a trusted Azure service: its calls to create the Key Vault
  # secrets are refused unless the deploying principal can reach the vault.
  # GitHub-hosted runners have a large rotating egress range that cannot be
  # allow-listed, hence `true` here. On a self-hosted runner with a stable IP,
  # prefer the tighter option and delete this line:
  #   key_vault_network_acls_ip_rules = ["203.0.113.10"]
  key_vault_public_network_access_enabled = true

  # Media stays on the app's /home storage by default and the scheduled backup reaches
  # the account over the VNet integration, so the default "Deny" works. Set "Allow" only
  # if you install a Blob offload plugin that points media URLs at the account's own blob
  # endpoint: visitors then fetch media straight from Azure, from IPs that cannot be
  # allow-listed, and with "Deny" every image 403s. "Allow" removes only the firewall
  # gate; the README's "Network Access Defaults" table has the rest.
  storage_network_rules_default_action = "Deny"

  # Key Vault lifecycle (v3.0.0). Unset, these default by environment:
  # production true/90, nonprod false/7. Nonprod defaults to purge protection OFF
  # so a destroyed vault's name is immediately reusable. Uncomment to keep the
  # pre-v3.0.0 behaviour on an existing nonprod deployment and avoid a vault
  # replacement -- see modules/wordpress-site/README.md.
  #   key_vault_purge_protection_enabled   = true
  #   key_vault_soft_delete_retention_days = 90

  # ---------------------------------------------------------------------------
  # SCM/Kudu posture (v3.1.0). The SCM endpoint is a SEPARATE gate from the
  # Cloudflare IP restrictions below, and defaults to Allow -- so out of the box
  # Kudu is internet-reachable even though the site is not. Left at the defaults
  # here so this example applies cleanly; uncomment to close it.
  #
  # READ modules/app-service/README.md FIRST. Network and auth are independent
  # gates: "Deny" without an entry covering you costs the Kudu SSH console, which
  # is the only route to a manual `wp core update --major`. Terraform is
  # unaffected either way -- it uses the ARM control plane, not Kudu.
  #
  # 203.0.113.10/32 below is TEST-NET-3, reserved for documentation and routed
  # nowhere. REPLACE IT with your own egress address before uncommenting, or the
  # Deny default will lock you out of Kudu on the first apply.
  # ---------------------------------------------------------------------------
  #   app_service_scm_ip_restrictions = [
  #     { ip_address = "203.0.113.10/32", name = "OperatorHome" },
  #   ]
  #   app_service_scm_ip_restriction_default_action = "Deny"

  # Disabling basic-auth publishing keeps `az webapp ssh` (Azure CLI >= 2.48.1)
  # and the Entra-authenticated Kudu UI; it breaks FTP, local Git, and the
  # App Service build-service deploy paths. Both flags cover the staging slot too.
  #   app_service_ftp_publish_basic_authentication_enabled       = false
  #   app_service_webdeploy_publish_basic_authentication_enabled = false

  # Use Cloudflare for CDN (cost-optimized)
  cdn_provider = "cloudflare"
  # Bind the Cloudflare allow rules to this zone: enable only after an edge transform overwrites X-Azure-FDID.
  cdn_origin_header_values = var.cdn_origin_header_values
  cloudflare = {
    enabled   = true
    domain    = var.cloudflare_domain
    subdomain = var.cloudflare_subdomain
    proxied   = true
  }

  # Database configuration
  database = {
    sku_name        = "B_Standard_B2s" # Burstable for dev/test
    storage_size_gb = 100
    # MySQL 8.4 for a new server: 8.0 leaves standard support on 2027-01-31. On an existing 8.0
    # server this plans an in-place upgrade that cannot be undone:
    # docs/operations/mysql-major-version-upgrade.md
    mysql_version = "8.4"
  }

  # Storage configuration -- backup container for UpdraftPlus
  storage = {
    additional_containers = {
      "wp-backups" = { access_type = "private" }
    }
  }

  # App Service configuration (creates dedicated plan)
  # NOTE: B1 does not support deployment slots -- use S1+ for staging
  app_service = {
    sku_name          = "B1"
    always_on         = false # B1 doesn't support always_on
    health_check_path = "/wp-includes/images/blank.gif"
    # Pairs with cdn_origin_header_values above; null keeps IP-only Cloudflare rules.
    cdn_origin_header_name = var.cdn_origin_header_name

    extra_app_settings             = { "WP_ENVIRONMENT_TYPE" = "production" }
    extra_sticky_app_setting_names = ["WP_ENVIRONMENT_TYPE"]
    staging_app_settings_override  = { "WP_ENVIRONMENT_TYPE" = "staging" }
  }

  tags = {
    Owner = "DevOps"
  }
}

# Outputs
output "app_service_url" {
  description = "App Service default hostname"
  value       = "https://${module.wordpress.app_service_default_hostname}"
}

output "wordpress_url" {
  description = "WordPress site URL"
  value       = module.wordpress.wordpress_url
}

output "wordpress_admin_url" {
  description = "WordPress admin URL"
  value       = module.wordpress.wordpress_admin_url
}

output "resource_group_name" {
  description = "Resource group containing site resources"
  value       = module.wordpress.resource_group_name
}
