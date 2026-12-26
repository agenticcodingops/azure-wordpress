# Plan-only unit test; all provider operations are mocked.
mock_provider "azurerm" {}

variables {
  project_name        = "example"
  site_name           = "site"
  environment         = "nonprod"
  location            = "eastus"
  resource_group_name = "rg-example"
  app_service_id      = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Web/sites/app"
  app_service_plan_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Web/serverFarms/asp"
}

run "documented_defaults" {
  command = plan
  assert {
    condition     = azurerm_log_analytics_workspace.main[0].retention_in_days == 30
    error_message = "Monitoring must retain non-production logs for 30 days by default."
  }
}

run "security_inputs_unset" {
  command = plan
  assert {
    condition     = toset([for l in azurerm_monitor_diagnostic_setting.app_service.enabled_log : l.category]) == toset(["AppServiceHTTPLogs", "AppServiceConsoleLogs", "AppServiceAppLogs", "AppServicePlatformLogs"])
    error_message = "By default the web app must send the same four log categories as every earlier release."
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
}

run "application_insights_local_authentication_off" {
  command = plan
  variables { application_insights_local_authentication_enabled = false }
  assert {
    condition     = !azurerm_application_insights.main.local_authentication_enabled
    error_message = "application_insights_local_authentication_enabled = false must turn local authentication off."
  }
}
