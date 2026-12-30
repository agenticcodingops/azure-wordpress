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
  project_name     = "example"
  site_name        = "shop"
  environment      = "nonprod"
  location         = "eastus"
  tenant_id        = "00000000-0000-0000-0000-000000000001"
  custom_domain    = "shop.example.com"
  cdn_provider     = "direct"
  alert_recipients = ["ops@example.org"]
}

run "accept_empty_maps" {
  command = plan
  variables {
    key_vault_diagnostic_settings    = {}
    storage_blob_diagnostic_settings = {}
    staging_slot_diagnostic_settings = {}
    availability_tests               = {}
  }
}

run "accept_five_destinations" {
  command = plan
  variables {
    key_vault_diagnostic_settings = {
      site = {
        logs                           = [{ category_group = "allLogs" }]
        log_analytics_destination_type = "Dedicated"
      }
      hub = {
        event_hub_name                           = "events"
        event_hub_authorization_rule_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-logs/providers/Microsoft.EventHub/namespaces/logs/authorizationRules/send"
      }
      one   = { workspace_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-logs/providers/Microsoft.OperationalInsights/workspaces/log-one" }
      two   = { workspace_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-logs/providers/Microsoft.OperationalInsights/workspaces/log-two" }
      three = { workspace_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-logs/providers/Microsoft.OperationalInsights/workspaces/log-three" }
    }
    storage_blob_diagnostic_settings = {
      site = {
        logs                           = [{ category_group = "allLogs" }]
        log_analytics_destination_type = "Dedicated"
        metrics                        = [{ category = "Transaction" }]
      }
      hub = {
        event_hub_name                           = "events"
        event_hub_authorization_rule_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-logs/providers/Microsoft.EventHub/namespaces/logs/authorizationRules/send"
      }
      one   = { workspace_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-logs/providers/Microsoft.OperationalInsights/workspaces/log-one" }
      two   = { workspace_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-logs/providers/Microsoft.OperationalInsights/workspaces/log-two" }
      three = { workspace_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-logs/providers/Microsoft.OperationalInsights/workspaces/log-three" }
    }
    staging_slot_diagnostic_settings = {
      site = {
        logs                           = [{ category_group = "allLogs" }]
        log_analytics_destination_type = "Dedicated"
      }
      hub = {
        event_hub_name                           = "events"
        event_hub_authorization_rule_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-logs/providers/Microsoft.EventHub/namespaces/logs/authorizationRules/send"
      }
      one   = { workspace_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-logs/providers/Microsoft.OperationalInsights/workspaces/log-one" }
      two   = { workspace_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-logs/providers/Microsoft.OperationalInsights/workspaces/log-two" }
      three = { workspace_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-logs/providers/Microsoft.OperationalInsights/workspaces/log-three" }
    }
  }
}

run "reject_key_vault_no_category" {
  command = plan
  variables { key_vault_diagnostic_settings = { test = { logs = [{}] } } }
  expect_failures = [var.key_vault_diagnostic_settings]
}

run "reject_key_vault_two_categories" {
  command = plan
  variables { key_vault_diagnostic_settings = { test = { logs = [{ category = "AuditEvent", category_group = "allLogs" }] } } }
  expect_failures = [var.key_vault_diagnostic_settings]
}

run "reject_key_vault_unknown_destination" {
  command = plan
  variables { key_vault_diagnostic_settings = { test = { log_analytics_destination_type = "Other" } } }
  expect_failures = [var.key_vault_diagnostic_settings]
}

run "reject_key_vault_hub_without_rule" {
  command = plan
  variables { key_vault_diagnostic_settings = { test = { event_hub_name = "events" } } }
  expect_failures = [var.key_vault_diagnostic_settings]
}

run "reject_key_vault_type_without_workspace" {
  command = plan
  variables {
    key_vault_diagnostic_settings = {
      test = {
        log_analytics_destination_type = "Dedicated"
        storage_account_resource_id    = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-logs/providers/Microsoft.Storage/storageAccounts/stlogs"
      }
    }
  }
  expect_failures = [var.key_vault_diagnostic_settings]
}

run "reject_key_vault_six_settings" {
  command = plan
  variables {
    key_vault_diagnostic_settings = {
      for i in range(6) : "log-${i}" => {
        workspace_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-logs/providers/Microsoft.OperationalInsights/workspaces/log-${i}"
      }
    }
  }
  expect_failures = [var.key_vault_diagnostic_settings]
}

run "reject_key_vault_two_fallbacks" {
  command = plan
  variables { key_vault_diagnostic_settings = { one = {}, two = {} } }
  expect_failures = [var.key_vault_diagnostic_settings]
}

run "reject_storage_blob_no_category" {
  command = plan
  variables { storage_blob_diagnostic_settings = { test = { logs = [{}] } } }
  expect_failures = [var.storage_blob_diagnostic_settings]
}

run "reject_storage_blob_two_categories" {
  command = plan
  variables { storage_blob_diagnostic_settings = { test = { logs = [{ category = "AuditEvent", category_group = "allLogs" }] } } }
  expect_failures = [var.storage_blob_diagnostic_settings]
}

run "reject_storage_blob_unknown_destination" {
  command = plan
  variables { storage_blob_diagnostic_settings = { test = { log_analytics_destination_type = "Other" } } }
  expect_failures = [var.storage_blob_diagnostic_settings]
}

run "reject_storage_blob_hub_without_rule" {
  command = plan
  variables { storage_blob_diagnostic_settings = { test = { event_hub_name = "events" } } }
  expect_failures = [var.storage_blob_diagnostic_settings]
}

run "reject_storage_blob_type_without_workspace" {
  command = plan
  variables {
    storage_blob_diagnostic_settings = {
      test = {
        log_analytics_destination_type = "Dedicated"
        storage_account_resource_id    = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-logs/providers/Microsoft.Storage/storageAccounts/stlogs"
      }
    }
  }
  expect_failures = [var.storage_blob_diagnostic_settings]
}

run "reject_storage_blob_all_metrics" {
  command = plan
  variables { storage_blob_diagnostic_settings = { test = { metrics = [{ category = "AllMetrics" }] } } }
  expect_failures = [var.storage_blob_diagnostic_settings]
}

run "reject_storage_blob_six_settings" {
  command = plan
  variables {
    storage_blob_diagnostic_settings = {
      for i in range(6) : "log-${i}" => {
        workspace_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-logs/providers/Microsoft.OperationalInsights/workspaces/log-${i}"
      }
    }
  }
  expect_failures = [var.storage_blob_diagnostic_settings]
}

run "reject_storage_blob_two_fallbacks" {
  command = plan
  variables { storage_blob_diagnostic_settings = { one = {}, two = {} } }
  expect_failures = [var.storage_blob_diagnostic_settings]
}

run "reject_staging_slot_no_category" {
  command = plan
  variables { staging_slot_diagnostic_settings = { test = { logs = [{}] } } }
  expect_failures = [var.staging_slot_diagnostic_settings]
}

run "reject_staging_slot_two_categories" {
  command = plan
  variables { staging_slot_diagnostic_settings = { test = { logs = [{ category = "AuditEvent", category_group = "allLogs" }] } } }
  expect_failures = [var.staging_slot_diagnostic_settings]
}

run "reject_staging_slot_unknown_destination" {
  command = plan
  variables { staging_slot_diagnostic_settings = { test = { log_analytics_destination_type = "Other" } } }
  expect_failures = [var.staging_slot_diagnostic_settings]
}

run "reject_staging_slot_hub_without_rule" {
  command = plan
  variables { staging_slot_diagnostic_settings = { test = { event_hub_name = "events" } } }
  expect_failures = [var.staging_slot_diagnostic_settings]
}

run "reject_staging_slot_type_without_workspace" {
  command = plan
  variables {
    staging_slot_diagnostic_settings = {
      test = {
        log_analytics_destination_type = "Dedicated"
        storage_account_resource_id    = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-logs/providers/Microsoft.Storage/storageAccounts/stlogs"
      }
    }
  }
  expect_failures = [var.staging_slot_diagnostic_settings]
}

run "reject_staging_slot_six_settings" {
  command = plan
  variables {
    staging_slot_diagnostic_settings = {
      for i in range(6) : "log-${i}" => {
        workspace_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-logs/providers/Microsoft.OperationalInsights/workspaces/log-${i}"
      }
    }
  }
  expect_failures = [var.staging_slot_diagnostic_settings]
}

run "reject_staging_slot_two_fallbacks" {
  command = plan
  variables { staging_slot_diagnostic_settings = { one = {}, two = {} } }
  expect_failures = [var.staging_slot_diagnostic_settings]
}
