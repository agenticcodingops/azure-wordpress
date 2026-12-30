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

run "accept_daily_backup_minimum" {
  command = plan
  variables {
    app_service_backup = {
      container_name        = "a-0"
      frequency_unit        = "Day"
      frequency_interval    = 1
      retention_period_days = 0
      start_time            = "2026-11-01T02:00:00Z"
      sas_rotation_days     = 1
      sas_validity_days     = 2
    }
  }
}

run "accept_hourly_backup_minimum" {
  command = plan
  variables { app_service_backup = { frequency_unit = "Hour", frequency_interval = 2 } }
}

run "accept_backup_maxima" {
  command = plan
  variables {
    app_service_backup = {
      container_name        = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
      frequency_interval    = 1000
      retention_period_days = 30
    }
  }
}

run "reject_backup_short_container" {
  command = plan
  variables { app_service_backup = { container_name = "ab" } }
  expect_failures = [var.app_service_backup]
}

run "reject_backup_long_container" {
  command = plan
  variables { app_service_backup = { container_name = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" } }
  expect_failures = [var.app_service_backup]
}

run "reject_backup_double_hyphen" {
  command = plan
  variables { app_service_backup = { container_name = "a--b" } }
  expect_failures = [var.app_service_backup]
}

run "reject_backup_trailing_hyphen" {
  command = plan
  variables { app_service_backup = { container_name = "ab-" } }
  expect_failures = [var.app_service_backup]
}

run "reject_backup_leading_hyphen" {
  command = plan
  variables { app_service_backup = { container_name = "-ab" } }
  expect_failures = [var.app_service_backup]
}

run "reject_backup_zero_interval" {
  command = plan
  variables { app_service_backup = { frequency_interval = 0 } }
  expect_failures = [var.app_service_backup]
}

run "reject_backup_large_interval" {
  command = plan
  variables { app_service_backup = { frequency_interval = 1001 } }
  expect_failures = [var.app_service_backup]
}

run "reject_backup_fractional_interval" {
  command = plan
  variables { app_service_backup = { frequency_interval = 1.5 } }
  expect_failures = [var.app_service_backup]
}

run "reject_backup_unit" {
  command = plan
  variables { app_service_backup = { frequency_unit = "Week" } }
  expect_failures = [var.app_service_backup]
}

run "reject_backup_hourly_interval_one" {
  command = plan
  variables { app_service_backup = { frequency_unit = "Hour", frequency_interval = 1 } }
  expect_failures = [var.app_service_backup]
}

run "reject_backup_negative_retention" {
  command = plan
  variables { app_service_backup = { retention_period_days = -1 } }
  expect_failures = [var.app_service_backup]
}

run "reject_backup_long_retention" {
  command = plan
  variables { app_service_backup = { retention_period_days = 31 } }
  expect_failures = [var.app_service_backup]
}

run "reject_backup_fractional_retention" {
  command = plan
  variables { app_service_backup = { retention_period_days = 1.5 } }
  expect_failures = [var.app_service_backup]
}

run "reject_backup_invalid_start" {
  command = plan
  variables { app_service_backup = { start_time = "2026-11-01" } }
  expect_failures = [var.app_service_backup]
}

run "reject_backup_zero_rotation" {
  command = plan
  variables { app_service_backup = { sas_rotation_days = 0 } }
  expect_failures = [var.app_service_backup]
}

run "reject_backup_short_validity" {
  command = plan
  variables { app_service_backup = { sas_rotation_days = 2, sas_validity_days = 3 } }
  expect_failures = [var.app_service_backup]
}

run "reject_backup_fractional_validity" {
  command = plan
  variables { app_service_backup = { sas_rotation_days = 1, sas_validity_days = 2.5 } }
  expect_failures = [var.app_service_backup]
}

run "reject_backup_fractional_rotation" {
  command = plan
  variables { app_service_backup = { sas_rotation_days = 1.5, sas_validity_days = 3 } }
  expect_failures = [var.app_service_backup]
}

run "accept_external_workspace" {
  command = plan
  variables {
    monitoring = {
      log_analytics_workspace_id       = "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-logs/providers/Microsoft.OperationalInsights/workspaces/log-central"
      log_analytics_workspace_location = "eastus"
    }
    extra_action_group_ids = [
      "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-logs/providers/Microsoft.Insights/actionGroups/ops",
      "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-logs/providers/Microsoft.Insights/actionGroups/ops2",
    ]
  }
}

run "reject_workspace_location_alone" {
  command = plan
  variables { monitoring = { log_analytics_workspace_location = "eastus" } }
  expect_failures = [var.monitoring]
}

run "reject_wrong_resource_type" {
  command = plan
  variables {
    extra_action_group_ids = [
      "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-logs/providers/Microsoft.OperationalInsights/workspaces/log-central",
    ]
  }
  expect_failures = [var.extra_action_group_ids]
}

run "reject_duplicate_groups" {
  command = plan
  variables {
    extra_action_group_ids = [
      "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-logs/providers/Microsoft.Insights/actionGroups/ops",
      "/subscriptions/00000000-0000-0000-0000-000000000003/resourceGroups/rg-logs/providers/Microsoft.Insights/actionGroups/ops",
    ]
  }
  expect_failures = [var.extra_action_group_ids]
}

run "accept_alert_limits" {
  command = plan
  variables {
    monitoring = {
      alerts = {
        db_failure_threshold = 0
        mysql = {
          severity                        = 0
          cpu_percent_threshold           = 0
          memory_percent_threshold        = 100
          storage_percent_threshold       = 100
          cpu_credits_remaining_threshold = 0
          active_connections_threshold    = 1
        }
        http_5xx_rate = {
          severity             = 4
          threshold_percent    = 99
          minimum_requests     = 1
          window_duration      = "PT5M"
          evaluation_frequency = "PT5M"
        }
        health_check = {
          severity    = 0
          threshold   = 0
          window_size = "PT1H"
        }
        resource_health = {
          current  = ["Unavailable"]
          previous = ["Available"]
          reasons  = ["UserInitiated"]
        }
      }
    }
  }
}

run "accept_longest_window" {
  command = plan
  variables {
    monitoring = {
      alerts = {
        http_5xx_rate = {
          threshold_percent    = 0
          window_duration      = "P2D"
          evaluation_frequency = "P1D"
        }
        health_check = {
          threshold   = 100
          window_size = "PT5M"
        }
      }
    }
  }
}

run "reject_negative_failures" {
  command = plan
  variables { monitoring = { alerts = { db_failure_threshold = -1 } } }
  expect_failures = [var.monitoring]
}

run "reject_mysql_severity" {
  command = plan
  variables { monitoring = { alerts = { mysql = { severity = 5 } } } }
  expect_failures = [var.monitoring]
}

run "reject_http_severity" {
  command = plan
  variables { monitoring = { alerts = { http_5xx_rate = { severity = -1 } } } }
  expect_failures = [var.monitoring]
}

run "reject_health_severity" {
  command = plan
  variables { monitoring = { alerts = { health_check = { severity = 5 } } } }
  expect_failures = [var.monitoring]
}

run "reject_mysql_percent" {
  command = plan
  variables { monitoring = { alerts = { mysql = { cpu_percent_threshold = 101 } } } }
  expect_failures = [var.monitoring]
}

run "reject_negative_credits" {
  command = plan
  variables { monitoring = { alerts = { mysql = { cpu_credits_remaining_threshold = -1 } } } }
  expect_failures = [var.monitoring]
}

run "reject_zero_connections" {
  command = plan
  variables { monitoring = { alerts = { mysql = { active_connections_threshold = 0 } } } }
  expect_failures = [var.monitoring]
}

run "reject_http_percent" {
  command = plan
  variables { monitoring = { alerts = { http_5xx_rate = { threshold_percent = 100 } } } }
  expect_failures = [var.monitoring]
}

run "reject_zero_requests" {
  command = plan
  variables { monitoring = { alerts = { http_5xx_rate = { minimum_requests = 0 } } } }
  expect_failures = [var.monitoring]
}

run "reject_short_window" {
  command = plan
  variables { monitoring = { alerts = { http_5xx_rate = { window_duration = "PT5M", evaluation_frequency = "PT10M" } } } }
  expect_failures = [var.monitoring]
}

run "reject_minute_frequency" {
  command = plan
  variables { monitoring = { alerts = { http_5xx_rate = { evaluation_frequency = "PT1M" } } } }
  expect_failures = [var.monitoring]
}

run "reject_unknown_window" {
  command = plan
  variables { monitoring = { alerts = { http_5xx_rate = { window_duration = "P3D" } } } }
  expect_failures = [var.monitoring]
}

run "reject_health_window" {
  command = plan
  variables { monitoring = { alerts = { health_check = { window_size = "PT10M" } } } }
  expect_failures = [var.monitoring]
}

run "reject_health_percent" {
  command = plan
  variables { monitoring = { alerts = { health_check = { threshold = 101 } } } }
  expect_failures = [var.monitoring]
}

run "reject_empty_states" {
  command = plan
  variables { monitoring = { alerts = { resource_health = { current = [] } } } }
  expect_failures = [var.monitoring]
}

run "reject_unknown_state" {
  command = plan
  variables { monitoring = { alerts = { resource_health = { previous = ["Offline"] } } } }
  expect_failures = [var.monitoring]
}

run "reject_unknown_reason" {
  command = plan
  variables { monitoring = { alerts = { resource_health = { reasons = ["Manual"] } } } }
  expect_failures = [var.monitoring]
}
