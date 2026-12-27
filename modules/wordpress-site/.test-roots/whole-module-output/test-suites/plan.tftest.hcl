mock_provider "azapi" {}
mock_provider "azurerm" {
  mock_data "azurerm_client_config" {
    defaults = {
      tenant_id       = "00000000-0000-0000-0000-000000000001"
      object_id       = "00000000-0000-0000-0000-000000000002"
      subscription_id = "00000000-0000-0000-0000-000000000003"
    }
  }
}
mock_provider "cloudflare" {}
mock_provider "null" {}
mock_provider "random" {}
mock_provider "time" {}

run "root_outputs_the_whole_module_object" {
  command = plan
}
