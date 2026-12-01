# Plan-only unit test; all provider operations are mocked.
mock_provider "azurerm" {}

variables {
  project_name = "example"
  environment  = "nonprod"
  location     = "eastus"
}

run "documented_defaults" {
  command = plan
  assert {
    condition     = azurerm_service_plan.shared.sku_name == "B1" && length(azurerm_monitor_autoscale_setting.shared) == 0
    error_message = "Shared infrastructure must default to B1 without autoscale."
  }
}
