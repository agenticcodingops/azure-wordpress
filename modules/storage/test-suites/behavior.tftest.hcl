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

run "no_discriminator_keeps_the_name" {
  command = plan
  assert {
    condition     = azurerm_storage_account.main.name == "sttrsitenp"
    error_message = "Without a discriminator the account name must stay as every earlier release built it."
  }
}

# The site name is cut to 12 characters, so four more plus the prod suffix is exactly the
# limit: no accepted input can go over it.
run "longest_name_with_discriminator_is_24_characters" {
  command = plan
  variables {
    site_name          = "abcdefghijkl-mnopqrstuvwxyz"
    environment        = "production"
    name_discriminator = "b123"
  }
  assert {
    condition     = azurerm_storage_account.main.name == "sttrabcdefghijklb123prod" && length(azurerm_storage_account.main.name) == 24
    error_message = "The longest account name must carry the discriminator before the suffix and stay within 24 characters."
  }
}

run "hyphen_discriminator_is_rejected" {
  command = plan
  variables { name_discriminator = "b-" }
  expect_failures = [var.name_discriminator]
}
