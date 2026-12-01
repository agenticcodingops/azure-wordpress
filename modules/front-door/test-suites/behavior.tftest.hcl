# Plan-only unit test; all provider operations are mocked.
mock_provider "azurerm" {}

variables {
  project_name        = "example"
  site_name           = "site"
  environment         = "nonprod"
  resource_group_name = "rg-example"
  origin_hostname     = "app.azurewebsites.net"
  custom_domain       = "example.com"
}

run "documented_defaults" {
  command = plan
  assert {
    condition     = azurerm_cdn_frontdoor_firewall_policy.main.mode == "Prevention"
    error_message = "The default Front Door WAF mode must be Prevention."
  }
}
