# Plan-only unit test; all provider operations are mocked.
mock_provider "azurerm" {
  mock_data "azurerm_client_config" {
    defaults = {
      tenant_id       = "00000000-0000-0000-0000-000000000001"
      object_id       = "00000000-0000-0000-0000-000000000002"
      subscription_id = "00000000-0000-0000-0000-000000000003"
    }
  }
}

variables {
  project_name             = "example"
  site_name                = "site"
  environment              = "nonprod"
  location                 = "eastus"
  resource_group_name      = "rg-example"
  tenant_id                = "00000000-0000-0000-0000-000000000001"
  app_service_principal_id = "00000000-0000-0000-0000-000000000003"
}

run "documented_defaults" {
  command = plan
  assert {
    condition     = azurerm_key_vault.main.network_acls[0].default_action == "Deny"
    error_message = "Key Vault must deny network access by default."
  }
}
