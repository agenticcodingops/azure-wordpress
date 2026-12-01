mock_provider "azurerm" {}

variables {
  project_name                  = "example"
  site_name                     = "site"
  environment                   = "nonprod"
  location                      = "eastus"
  resource_group_name           = "rg-example"
  app_subnet_id                 = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-example/providers/Microsoft.Network/virtualNetworks/vnet/subnets/app"
  database_host                 = "db.example.test"
  database_name                 = "wordpress"
  database_username             = "wordpress"
  key_vault_uri                 = "https://kv-example.vault.azure.net/"
  database_password_secret_uri  = "https://kv-example.vault.azure.net/secrets/password"
  storage_account_name          = "stexample"
  storage_container_name        = "uploads"
  storage_access_key_secret_uri = "https://kv-example.vault.azure.net/secrets/storage"
  custom_domain                 = "example.com"
  cdn_provider                  = "direct"
}

run "basic_sku_has_no_staging_slot" {
  command = plan
  variables { sku_name = "B1" }
  assert {
    condition     = !output.staging_slot_enabled && length(azurerm_linux_web_app_slot.staging) == 0
    error_message = "A B1 App Service plan must not create a staging slot."
  }
}

run "standard_sku_has_staging_slot" {
  command = plan
  variables { sku_name = "S1" }
  assert {
    condition     = output.staging_slot_enabled && length(azurerm_linux_web_app_slot.staging) == 1
    error_message = "An S1 App Service plan must create a staging slot by default."
  }
}

run "standard_sku_can_disable_staging_slot" {
  command = plan
  variables {
    sku_name             = "S1"
    staging_slot_enabled = false
  }
  assert {
    condition     = !output.staging_slot_enabled && length(azurerm_linux_web_app_slot.staging) == 0
    error_message = "An S1 caller must be able to opt out of the staging slot."
  }
}

run "direct_allows_origin" {
  command = plan
  variables {
    sku_name     = "B1"
    cdn_provider = "direct"
  }
  assert {
    condition     = azurerm_linux_web_app.main.site_config[0].ip_restriction_default_action == "Allow" && length(azurerm_linux_web_app.main.site_config[0].ip_restriction) == 1
    error_message = "Direct mode must allow origin traffic and keep only the health-probe rule."
  }
}

run "cloudflare_restricts_origin" {
  command = plan
  variables {
    sku_name                    = "B1"
    cdn_provider                = "cloudflare"
    cloudflare_ipv4_cidr_blocks = ["192.0.2.0/24"]
    cloudflare_ipv6_cidr_blocks = ["2001:db8::/32"]
  }
  assert {
    condition     = azurerm_linux_web_app.main.site_config[0].ip_restriction_default_action == "Deny"
    error_message = "Cloudflare mode must deny traffic which does not match an allow rule."
  }
  assert {
    condition     = contains([for rule in azurerm_linux_web_app.main.site_config[0].ip_restriction : rule.ip_address], "192.0.2.0/24") && contains([for rule in azurerm_linux_web_app.main.site_config[0].ip_restriction : rule.ip_address], "2001:db8::/32")
    error_message = "Cloudflare mode must add both IPv4 and IPv6 Cloudflare ranges."
  }
}
