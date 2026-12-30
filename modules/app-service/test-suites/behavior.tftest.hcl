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

run "discriminator_changes_the_app_name_and_slot_url_only" {
  command = plan
  variables {
    sku_name           = "S1"
    environment        = "production"
    name_discriminator = "b"
  }
  assert {
    condition     = azurerm_linux_web_app.main.name == "app-example-site-b-prod"
    error_message = "The app name must carry the discriminator directly before the environment suffix."
  }
  assert {
    condition     = azurerm_linux_web_app_slot.staging[0].app_settings["WP_HOME"] == "https://app-example-site-b-prod-staging.azurewebsites.net" && azurerm_linux_web_app_slot.staging[0].app_settings["WP_SITEURL"] == "https://app-example-site-b-prod-staging.azurewebsites.net"
    error_message = "The staging slot's own URL must follow the app name."
  }
  assert {
    condition     = azurerm_service_plan.main[0].name == "asp-example-site-prod" && azurerm_monitor_autoscale_setting.main[0].name == "autoscale-example-site-prod"
    error_message = "The discriminator must not change the plan or autoscale names."
  }
}

run "no_discriminator_keeps_the_app_name_and_slot_url" {
  command = plan
  variables { sku_name = "S1" }
  assert {
    condition     = azurerm_linux_web_app.main.name == "app-example-site-np" && azurerm_linux_web_app_slot.staging[0].app_settings["WP_HOME"] == "https://app-example-site-np-staging.azurewebsites.net"
    error_message = "Without a discriminator the app name and slot URL must stay as every earlier release built them."
  }
}

# 24 and 22 characters are the longest project and site names the site module accepts.
# Three more characters give exactly 60 in production, and four give 61.
run "longest_app_name_with_discriminator_is_60_characters" {
  command = plan
  variables {
    sku_name           = "B1"
    project_name       = "abcdefghijklmnopqrstuvwx"
    site_name          = "abcdefghijklmnopqrstuv"
    environment        = "production"
    name_discriminator = "b12"
  }
  assert {
    condition     = length(azurerm_linux_web_app.main.name) == 60
    error_message = "An app name of exactly 60 characters must plan."
  }
}

run "app_name_over_60_characters_is_rejected" {
  command = plan
  variables {
    sku_name           = "B1"
    project_name       = "abcdefghijklmnopqrstuvwx"
    site_name          = "abcdefghijklmnopqrstuv"
    environment        = "production"
    name_discriminator = "b123"
  }
  expect_failures = [azurerm_linux_web_app.main]
}

run "hyphen_discriminator_is_rejected" {
  command = plan
  variables { name_discriminator = "b-" }
  expect_failures = [var.name_discriminator]
}

# With a staging slot, Microsoft limits the app name to 40 characters, for the slot's URL.
run "app_name_of_40_characters_with_a_slot" {
  command = plan
  variables {
    sku_name           = "S1"
    project_name       = "abcdefghijklmn"
    site_name          = "abcdefghijklmn"
    environment        = "production"
    name_discriminator = "b"
  }
  assert {
    condition     = length(azurerm_linux_web_app.main.name) == 40 && length(azurerm_linux_web_app_slot.staging) == 1
    error_message = "An app name of exactly 40 characters must plan with a staging slot."
  }
}

run "app_name_over_40_characters_with_a_slot_is_rejected" {
  command = plan
  variables {
    sku_name           = "S1"
    project_name       = "abcdefghijklmn"
    site_name          = "abcdefghijklmn"
    environment        = "production"
    name_discriminator = "b1"
  }
  expect_failures = [azurerm_linux_web_app.main]
}

run "app_name_over_40_characters_without_a_slot" {
  command = plan
  variables {
    sku_name             = "S1"
    staging_slot_enabled = false
    project_name         = "abcdefghijklmn"
    site_name            = "abcdefghijklmn"
    environment          = "production"
    name_discriminator   = "b1"
  }
  assert {
    condition     = length(azurerm_linux_web_app.main.name) == 41 && length(azurerm_linux_web_app_slot.staging) == 0
    error_message = "Without a staging slot the limit must stay at 60 characters."
  }
}

run "app_name_over_40_characters_with_a_slot_and_no_discriminator" {
  command = plan
  variables {
    sku_name     = "S1"
    project_name = "abcdefghijklmnop"
    site_name    = "abcdefghijklmnop"
    environment  = "production"
  }
  assert {
    condition     = length(azurerm_linux_web_app.main.name) == 42 && length(azurerm_linux_web_app_slot.staging) == 1
    error_message = "A caller that sets no discriminator must see no new failure."
  }
}

run "reject_free_sku" {
  command = plan
  variables { sku_name = "F1" }
  expect_failures = [var.sku_name]
}

run "reject_shared_sku" {
  command = plan
  variables { sku_name = "D1" }
  expect_failures = [var.sku_name]
}

run "premium_zero_has_staging_slot" {
  command = plan
  variables { sku_name = "P0v3" }
  assert {
    condition     = output.staging_slot_enabled && length(azurerm_linux_web_app_slot.staging) == 1
    error_message = "P0v3 must create one staging slot by default."
  }
}
