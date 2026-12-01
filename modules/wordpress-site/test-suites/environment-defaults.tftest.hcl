# README promises: environment defaults and explicit caller overrides.
# Plan the real child modules; inspect composition locals where their resource
# attributes are not exposed as outputs, plus the workspace's planned retention.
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
  project_name  = "defaultscheck"
  site_name     = "defaultscheck"
  environment   = "nonprod"
  location      = "eastus"
  tenant_id     = "00000000-0000-0000-0000-000000000001"
  custom_domain = "defaultscheck.example.com"
  cdn_provider  = "azure_front_door"
}

run "nonprod_defaults" {
  command = plan

  assert {
    condition     = local.db_config.sku_name == "B_Standard_B2s" && local.db_config.backup_retention_days == 7 && !local.db_config.geo_redundant_backup
    error_message = "Nonprod must default to Burstable MySQL, 7-day backups and no geo-redundancy."
  }
  assert {
    condition     = !local.kv_config.purge_protection_enabled && local.kv_config.soft_delete_retention_days == 7
    error_message = "Nonprod must default to no vault purge protection and 7-day soft-delete retention."
  }
  assert {
    condition     = azurerm_log_analytics_workspace.main[0].retention_in_days == 30 && local.fd_config.waf_mode == "Detection"
    error_message = "Nonprod must default to 30-day logs and WAF Detection mode."
  }
}

run "production_defaults" {
  command = plan
  variables { environment = "production" }

  assert {
    condition     = local.db_config.sku_name == "GP_Standard_D2ds_v4" && local.db_config.backup_retention_days == 30 && local.db_config.geo_redundant_backup
    error_message = "Production must default to General Purpose MySQL, 30-day backups and geo-redundancy."
  }
  assert {
    condition     = local.kv_config.purge_protection_enabled && local.kv_config.soft_delete_retention_days == 90
    error_message = "Production must default to vault purge protection and 90-day soft-delete retention."
  }
  assert {
    condition     = azurerm_log_analytics_workspace.main[0].retention_in_days == 90 && local.fd_config.waf_mode == "Prevention"
    error_message = "Production must default to 90-day logs and WAF Prevention mode."
  }
}

run "explicit_overrides_win" {
  command = plan
  variables {
    environment = "production"
    database = {
      sku_name              = "B_Standard_B2s"
      backup_retention_days = 14
      geo_redundant_backup  = false
    }
    key_vault_purge_protection_enabled   = false
    key_vault_soft_delete_retention_days = 14
    monitoring                           = { retention_days = 60 }
    front_door                           = { waf_mode = "Detection" }
  }

  assert {
    condition     = local.db_config.sku_name == "B_Standard_B2s" && local.db_config.backup_retention_days == 14 && !local.db_config.geo_redundant_backup
    error_message = "Explicit database settings, including false, must override production defaults."
  }
  assert {
    condition     = !local.kv_config.purge_protection_enabled && local.kv_config.soft_delete_retention_days == 14
    error_message = "Explicit vault settings, including false, must override production defaults."
  }
  assert {
    condition     = azurerm_log_analytics_workspace.main[0].retention_in_days == 60 && local.fd_config.waf_mode == "Detection"
    error_message = "Explicit log retention and WAF mode must override production defaults."
  }
}
