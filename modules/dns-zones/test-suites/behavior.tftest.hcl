# Plan-only unit test; all provider operations are mocked.
mock_provider "azurerm" {}

variables {
  project_name        = "example"
  site_name           = "site"
  resource_group_name = "rg-example"
  vnet_id             = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/v"
}

run "documented_defaults" {
  command = plan
  assert {
    condition     = azurerm_private_dns_zone.mysql.name == "privatelink.mysql.database.azure.com"
    error_message = "The module must create the MySQL private DNS zone."
  }
}
