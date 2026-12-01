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
