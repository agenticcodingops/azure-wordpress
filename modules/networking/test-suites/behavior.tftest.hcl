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
    condition     = length(azurerm_virtual_network.main.address_space) == 1 && contains(azurerm_virtual_network.main.address_space, "10.0.0.0/16")
    error_message = "Networking must use the documented default VNet address space."
  }
}
