# README promises: name_discriminator and custom_hostname_binding_enabled, the two inputs for
# running a second copy of a site. Both are off by default and must then change nothing.
# The over-limit names are checked in the app-service, database and storage suites, because
# expect_failures cannot name a resource inside a child module.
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

variables {
  project_name       = "example"
  site_name          = "shop"
  environment        = "production"
  location           = "eastus"
  tenant_id          = "00000000-0000-0000-0000-000000000001"
  custom_domain      = "shop.example.com"
  cdn_provider       = "direct"
  alert_recipients   = ["ops@example.com"]
  availability_tests = { home = {} }
}

run "neither_input_keeps_names_and_binding" {
  command = plan

  assert {
    condition     = output.app_service_name == "app-example-shop-prod" && output.database_server_name == "mysql-example-shop-prod" && output.storage_account_name == "sttrshopprod"
    error_message = "Without a discriminator the three names must stay as every earlier release built them."
  }
  assert {
    condition     = length(azurerm_app_service_custom_hostname_binding.main) == 1
    error_message = "The custom hostname must be bound by default."
  }
}

run "discriminator_goes_before_the_environment_suffix" {
  command = plan
  variables { name_discriminator = "b" }

  assert {
    condition     = output.app_service_name == "app-example-shop-b-prod"
    error_message = "The web app name must carry the discriminator directly before the environment suffix."
  }
  assert {
    condition     = output.database_server_name == "mysql-example-shop-b-prod"
    error_message = "The MySQL server name must carry the discriminator directly before the environment suffix."
  }
  assert {
    condition     = output.storage_account_name == "sttrshopbprod"
    error_message = "The storage account name must carry the discriminator directly before the environment suffix."
  }
  assert {
    condition     = azurerm_resource_group.main.name == "rg-example-shop-prod" && azurerm_application_insights.main.name == "appi-example-shop-prod" && azurerm_log_analytics_workspace.main[0].name == "log-example-shop-prod" && azurerm_monitor_action_group.main[0].name == "ag-example-shop-prod"
    error_message = "The discriminator must not change the resource group, monitoring or action group names."
  }
  assert {
    condition     = azurerm_monitor_metric_alert.http_5xx[0].name == "alert-http5xx-example-shop-prod" && azurerm_monitor_metric_alert.availability["home"].name == "alert-avail-home-example-shop-prod"
    error_message = "The discriminator must not change the alert names."
  }
}

run "discriminator_in_nonprod" {
  command = plan
  variables {
    environment        = "nonprod"
    name_discriminator = "2024"
  }

  assert {
    condition     = output.app_service_name == "app-example-shop-2024-np" && output.database_server_name == "mysql-example-shop-2024-np" && output.storage_account_name == "sttrshop2024np"
    error_message = "A four-character, all-digit discriminator must work in nonprod and keep the -np ending."
  }
}

# The longest project (24) and site (22) names this module accepts. With three characters the
# web app name is exactly at Azure's limit of 60; a fourth goes over it (app-service suite).
run "longest_names_at_the_web_app_limit" {
  command = plan
  variables {
    project_name       = "abcdefghijklmnopqrstuvwx"
    site_name          = "abcdefghijklmnopqrstuv"
    name_discriminator = "b12"
    app_service        = { staging_slot_enabled = false } # with a slot the limit is 40
  }

  assert {
    condition     = length(output.app_service_name) == 60 && length(output.database_server_name) == 62 && length(output.storage_account_name) == 23
    error_message = "The longest project and site names must still plan with a three-character discriminator."
  }
}

run "longest_names_without_a_discriminator" {
  command = plan
  variables {
    project_name = "abcdefghijklmnopqrstuvwx"
    site_name    = "abcdefghijklmnopqrstuv"
  }

  assert {
    condition     = output.app_service_name == "app-abcdefghijklmnopqrstuvwx-abcdefghijklmnopqrstuv-prod"
    error_message = "The longest project and site names must plan as before without a discriminator."
  }
}

run "uppercase_discriminator_is_rejected" {
  command = plan
  variables { name_discriminator = "B" }
  expect_failures = [var.name_discriminator]
}

run "hyphen_discriminator_is_rejected" {
  command = plan
  variables { name_discriminator = "a-b" }
  expect_failures = [var.name_discriminator]
}

run "empty_discriminator_is_rejected" {
  command = plan
  variables { name_discriminator = "" }
  expect_failures = [var.name_discriminator]
}

run "five_character_discriminator_is_rejected" {
  command = plan
  variables { name_discriminator = "abcde" }
  expect_failures = [var.name_discriminator]
}

run "binding_off_still_plans_what_depends_on_it" {
  command = plan
  variables { custom_hostname_binding_enabled = false }

  assert {
    condition     = length(azurerm_app_service_custom_hostname_binding.main) == 0
    error_message = "custom_hostname_binding_enabled = false must create no hostname binding."
  }
  assert {
    condition     = length(azurerm_application_insights_standard_web_test.main) == 1 && length(azurerm_monitor_metric_alert.availability) == 1
    error_message = "The availability test and its alert depend on the binding and must still be planned without it."
  }
}

run "second_copy_with_cloudflare_records_off" {
  command = plan
  variables {
    name_discriminator              = "b"
    custom_hostname_binding_enabled = false
    cdn_provider                    = "cloudflare"
    cloudflare                      = { enabled = false, domain = "example.com", subdomain = "shop" }
  }

  assert {
    condition     = length(module.cloudflare) == 0 && length(time_sleep.dns_propagation) == 0 && length(azurerm_app_service_custom_hostname_binding.main) == 0
    error_message = "With both switches off the plan must hold no Cloudflare record, no DNS wait and no hostname binding."
  }
  assert {
    condition     = output.app_service_name == "app-example-shop-b-prod"
    error_message = "The discriminator must work together with both switches."
  }
}

# The real ID is known only after apply, so the app-service module's outputs are given here.
run "verification_id_is_an_output" {
  command = plan

  override_module {
    target = module.app_service
    outputs = {
      id                            = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-example-shop-prod/providers/Microsoft.Web/sites/app-example-shop-prod"
      name                          = "app-example-shop-prod"
      default_hostname              = "app-example-shop-prod.azurewebsites.net"
      principal_id                  = "00000000-0000-0000-0000-000000000004"
      plan_id                       = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-example-shop-prod/providers/Microsoft.Web/serverFarms/asp-example-shop-prod"
      staging_slot_id               = null
      staging_slot_hostname         = null
      staging_slot_principal_id     = "00000000-0000-0000-0000-000000000005"
      staging_slot_enabled          = true
      custom_domain_verification_id = "example-verification-id"
    }
  }

  assert {
    condition     = output.custom_domain_verification_id == "example-verification-id"
    error_message = "The value for the asuid TXT record must be an output of this module."
  }
}
