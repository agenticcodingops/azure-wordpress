# Plan-only unit test; all provider operations are mocked.
mock_provider "azurerm" {}
mock_provider "null" {}
mock_provider "time" {}

variables {
  project_name        = "example"
  site_name           = "site"
  environment         = "nonprod"
  location            = "eastus"
  resource_group_name = "rg-example"
  db_subnet_id        = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/v/subnets/db"
  private_dns_zone_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/privateDnsZones/private.mysql.database.azure.com"
  admin_password      = "NotARealPassword123!"
}

run "documented_defaults" {
  command = plan
  assert {
    condition     = azurerm_mysql_flexible_server.main.backup_retention_days == 7
    error_message = "The non-production database must use the documented seven-day backup retention."
  }
}

run "no_discriminator_keeps_the_name" {
  command = plan
  assert {
    condition     = azurerm_mysql_flexible_server.main.name == "mysql-example-site-np"
    error_message = "Without a discriminator the server name must stay as every earlier release built it."
  }
}

# 24 and 22 characters are the longest project and site names the site module accepts.
run "longest_name_with_discriminator_is_63_characters" {
  command = plan
  variables {
    project_name       = "abcdefghijklmnopqrstuvwx"
    site_name          = "abcdefghijklmnopqrstuv"
    environment        = "production"
    name_discriminator = "b123"
  }
  assert {
    condition     = azurerm_mysql_flexible_server.main.name == "mysql-abcdefghijklmnopqrstuvwx-abcdefghijklmnopqrstuv-b123-prod" && length(azurerm_mysql_flexible_server.main.name) == 63
    error_message = "The longest server name must carry the discriminator before the suffix and stay within 63 characters."
  }
}

# This module, called directly, accepts a longer site name than the site module does.
run "name_over_63_characters_is_rejected" {
  command = plan
  variables {
    project_name       = "abcdefghijklmnopqrstuvwx"
    site_name          = "abcdefghijklmnopqrstuvw"
    environment        = "production"
    name_discriminator = "b123"
  }
  expect_failures = [azurerm_mysql_flexible_server.main]
}

run "hyphen_discriminator_is_rejected" {
  command = plan
  variables { name_discriminator = "b-" }
  expect_failures = [var.name_discriminator]
}
