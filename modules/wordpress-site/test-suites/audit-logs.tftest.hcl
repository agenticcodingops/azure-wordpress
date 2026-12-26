# README promises: app_service_audit_logs_enabled, mysql_audit_log_events and
# application_insights_local_authentication_enabled. Unset, they must change nothing.
# The two MySQL server parameters are resources of a child module, which a test here cannot
# read: the database suite checks them, and this one checks the module's audit_log_events output.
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
  project_name  = "example"
  site_name     = "shop"
  environment   = "nonprod"
  location      = "eastus"
  tenant_id     = "00000000-0000-0000-0000-000000000001"
  custom_domain = "shop.example.com"
  cdn_provider  = "direct"
  app_service   = { sku_name = "S1" } # a SKU with a staging slot
  staging_slot_diagnostic_settings = {
    defaults = {}
    chosen = {
      logs                  = [{ category = "AppServiceHTTPLogs" }]
      workspace_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-logs/providers/Microsoft.OperationalInsights/workspaces/log-central"
    }
  }
}

run "security_inputs_unset_change_nothing" {
  command = plan
  assert {
    condition     = toset([for l in azurerm_monitor_diagnostic_setting.app_service.enabled_log : l.category]) == toset(["AppServiceHTTPLogs", "AppServiceConsoleLogs", "AppServiceAppLogs", "AppServicePlatformLogs"])
    error_message = "By default the web app must send the same four log categories as every earlier release."
  }
  assert {
    condition     = toset([for l in azurerm_monitor_diagnostic_setting.staging_slot["defaults"].enabled_log : l.category]) == toset(["AppServiceHTTPLogs", "AppServiceConsoleLogs", "AppServiceAppLogs", "AppServicePlatformLogs"])
    error_message = "By default a staging slot setting must send the same four log categories as every earlier release."
  }
  assert {
    condition     = module.database.audit_log_events == null
    error_message = "By default the MySQL audit log must stay unmanaged."
  }
  assert {
    condition     = azurerm_application_insights.main.local_authentication_enabled
    error_message = "Local authentication on Application Insights must stay on by default, as the provider sets it."
  }
}

run "app_service_audit_logs_are_added" {
  command = plan
  variables { app_service_audit_logs_enabled = true }
  assert {
    condition     = toset([for l in azurerm_monitor_diagnostic_setting.app_service.enabled_log : l.category]) == toset(["AppServiceHTTPLogs", "AppServiceConsoleLogs", "AppServiceAppLogs", "AppServicePlatformLogs", "AppServiceAuditLogs"])
    error_message = "app_service_audit_logs_enabled must add AppServiceAuditLogs to the four default categories."
  }
  assert {
    condition     = toset([for l in azurerm_monitor_diagnostic_setting.staging_slot["defaults"].enabled_log : l.category]) == toset(["AppServiceHTTPLogs", "AppServiceConsoleLogs", "AppServiceAppLogs", "AppServicePlatformLogs", "AppServiceAuditLogs"])
    error_message = "app_service_audit_logs_enabled must add AppServiceAuditLogs to a staging slot setting that leaves logs null."
  }
  assert {
    condition     = toset([for l in azurerm_monitor_diagnostic_setting.staging_slot["chosen"].enabled_log : l.category]) == toset(["AppServiceHTTPLogs"])
    error_message = "A staging slot setting that lists its logs must keep exactly that list."
  }
}

run "application_insights_local_authentication_off" {
  command = plan
  variables { application_insights_local_authentication_enabled = false }
  assert {
    condition     = !azurerm_application_insights.main.local_authentication_enabled
    error_message = "application_insights_local_authentication_enabled = false must turn local authentication off."
  }
}

run "mysql_audit_log_default_events" {
  command = plan
  variables { mysql_audit_log_enabled = true }
  assert {
    condition     = module.database.audit_log_events == "CONNECTION,DCL,DDL,ADMIN"
    error_message = "mysql_audit_log_enabled must turn the audit log on with the four default events."
  }
}

run "mysql_audit_log_chosen_events" {
  command = plan
  variables {
    mysql_audit_log_enabled = true
    mysql_audit_log_events  = ["CONNECTION_V2", "DCL"]
  }
  assert {
    condition     = module.database.audit_log_events == "CONNECTION_V2,DCL"
    error_message = "mysql_audit_log_events must reach the database module unchanged."
  }
}

run "unknown_mysql_audit_event_is_rejected" {
  command = plan
  variables { mysql_audit_log_events = ["CONNECTION", "LOGIN"] }
  expect_failures = [var.mysql_audit_log_events]
}

run "empty_mysql_audit_event_list_is_rejected" {
  command = plan
  variables { mysql_audit_log_events = [] }
  expect_failures = [var.mysql_audit_log_events]
}

run "duplicate_mysql_audit_event_is_rejected" {
  command = plan
  variables { mysql_audit_log_events = ["DDL", "DDL"] }
  expect_failures = [var.mysql_audit_log_events]
}
