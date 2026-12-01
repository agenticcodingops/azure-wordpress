# Plan-only unit test; all provider operations are mocked.
mock_provider "azurerm" {}

variables {
  project_name        = "example"
  site_name           = "site"
  environment         = "nonprod"
  location            = "eastus"
  resource_group_name = "rg-example"
}

run "documented_defaults" {
  command = plan
  assert {
    condition     = azurerm_storage_account.main.network_rules[0].default_action == "Deny"
    error_message = "Storage must deny network access by default."
  }
}
