# Plan-only unit test; all provider operations are mocked.
mock_provider "azurerm" {}
mock_provider "null" {}
mock_provider "time" {}

variables {
  project_name        = "example"
  site_name           = "site"
  environment         = "nonprod"
  location            = "eastus"
  resource_group_name = "rg-example"
  db_subnet_id        = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/v/subnets/db"
  private_dns_zone_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/privateDnsZones/private.mysql.database.azure.com"
  admin_password      = "NotARealPassword123!"
}

run "documented_defaults" {
  command = plan
  assert {
    condition     = azurerm_mysql_flexible_server.main.backup_retention_days == 7
    error_message = "The non-production database must use the documented seven-day backup retention."
  }
}

run "no_discriminator_keeps_the_name" {
  command = plan
  assert {
    condition     = azurerm_mysql_flexible_server.main.name == "mysql-example-site-np"
    error_message = "Without a discriminator the server name must stay as every earlier release built it."
  }
}

# 24 and 22 characters are the longest project and site names the site module accepts.
run "longest_name_with_discriminator_is_63_characters" {
  command = plan
  variables {
    project_name       = "abcdefghijklmnopqrstuvwx"
    site_name          = "abcdefghijklmnopqrstuv"
    environment        = "production"
    name_discriminator = "b123"
  }
  assert {
    condition     = azurerm_mysql_flexible_server.main.name == "mysql-abcdefghijklmnopqrstuvwx-abcdefghijklmnopqrstuv-b123-prod" && length(azurerm_mysql_flexible_server.main.name) == 63
    error_message = "The longest server name must carry the discriminator before the suffix and stay within 63 characters."
  }
}

# This module, called directly, accepts a longer site name than the site module does.
run "name_over_63_characters_is_rejected" {
  command = plan
  variables {
    project_name       = "abcdefghijklmnopqrstuvwx"
    site_name          = "abcdefghijklmnopqrstuvw"
    environment        = "production"
    name_discriminator = "b123"
  }
  expect_failures = [azurerm_mysql_flexible_server.main]
}

run "hyphen_discriminator_is_rejected" {
  command = plan
  variables { name_discriminator = "b-" }
  expect_failures = [var.name_discriminator]
}

run "audit_log_is_unmanaged_by_default" {
  command = plan
  assert {
    condition     = length(azurerm_mysql_flexible_server_configuration.audit_log_enabled) == 0 && length(azurerm_mysql_flexible_server_configuration.audit_log_events) == 0
    error_message = "Without audit_log_enabled the module must manage neither audit log parameter."
  }
  assert {
    condition     = output.audit_log_events == null
    error_message = "The audit_log_events output must be null while the audit log is off."
  }
}

# The events alone must not turn the log on.
run "audit_log_events_alone_change_nothing" {
  command = plan
  variables { audit_log_events = ["DDL"] }
  assert {
    condition     = length(azurerm_mysql_flexible_server_configuration.audit_log_enabled) == 0 && length(azurerm_mysql_flexible_server_configuration.audit_log_events) == 0
    error_message = "audit_log_events must have no effect while audit_log_enabled is false."
  }
}

run "audit_log_default_events" {
  command = plan
  variables { audit_log_enabled = true }
  assert {
    condition     = azurerm_mysql_flexible_server_configuration.audit_log_enabled[0].name == "audit_log_enabled" && azurerm_mysql_flexible_server_configuration.audit_log_enabled[0].value == "ON"
    error_message = "audit_log_enabled = true must set the audit_log_enabled server parameter to ON."
  }
  assert {
    condition     = azurerm_mysql_flexible_server_configuration.audit_log_events[0].name == "audit_log_events" && azurerm_mysql_flexible_server_configuration.audit_log_events[0].value == "CONNECTION,DCL,DDL,ADMIN"
    error_message = "The default audit events must be CONNECTION, DCL, DDL and ADMIN, with no event that records the site's own queries."
  }
}

run "audit_log_accepts_every_documented_event_in_the_given_order" {
  command = plan
  variables {
    audit_log_enabled = true
    audit_log_events  = ["TABLE_ACCESS", "GENERAL", "ADMIN", "DCL", "DDL", "DML", "DML_NONSELECT", "DML_SELECT", "CONNECTION_V2", "CONNECTION"]
  }
  assert {
    condition     = azurerm_mysql_flexible_server_configuration.audit_log_events[0].value == "TABLE_ACCESS,GENERAL,ADMIN,DCL,DDL,DML,DML_NONSELECT,DML_SELECT,CONNECTION_V2,CONNECTION"
    error_message = "Every documented event must be accepted and joined with commas in the order given."
  }
}

run "unknown_audit_event_is_rejected" {
  command = plan
  variables { audit_log_events = ["CONNECTION", "LOGIN"] }
  expect_failures = [var.audit_log_events]
}

run "lowercase_audit_event_is_rejected" {
  command = plan
  variables { audit_log_events = ["connection"] }
  expect_failures = [var.audit_log_events]
}

run "empty_audit_event_list_is_rejected" {
  command = plan
  variables { audit_log_events = [] }
  expect_failures = [var.audit_log_events]
}

run "duplicate_audit_event_is_rejected" {
  command = plan
  variables { audit_log_events = ["DDL", "DDL"] }
  expect_failures = [var.audit_log_events]
}
