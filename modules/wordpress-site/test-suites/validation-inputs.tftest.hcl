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
mock_provider "cloudflare" {
  mock_data "cloudflare_ip_ranges" {
    defaults = {
      ipv4_cidrs = ["192.0.2.0/24"]
      ipv6_cidrs = ["2001:db8::/32"]
    }
  }
}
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

run "accept_short_names" {
  command = plan
  variables {
    project_name       = "a0"
    site_name          = "b1"
    name_discriminator = "0"
  }
}

run "accept_long_project" {
  command = plan
  variables {
    project_name = "abc-defghijklmnopqrstuv9"
    site_name    = "b1"
  }
}

run "accept_long_site" {
  command = plan
  variables {
    project_name       = "ab"
    site_name          = "abc-defghijklmnopqrstu"
    environment        = "production"
    name_discriminator = "a1b2"
    app_service        = { sku_name = "B1" }
  }
  assert {
    condition     = output.storage_account_name == "sttrabcdefghijkla1b2prod"
    error_message = "Storage names must strip hyphens before truncation and keep the discriminator and environment."
  }
}

run "accept_identity_minima" {
  command = plan
  variables {
    deployer_object_id                   = "abcdef00-1234-1234-1234-123456789012"
    deployer_tenant_id                   = "abcdef00-1234-1234-1234-123456789012"
    mysql_entra_admin                    = { login = "a", object_id = "abcdef00-1234-1234-1234-123456789012", tenant_id = "abcdef00-1234-1234-1234-123456789012" }
    mysql_entra_app_database_user        = "b"
    mysql_entra_admin_wait_seconds       = 0
    key_vault_soft_delete_retention_days = 7
  }
}

run "accept_identity_maxima" {
  command = plan
  variables {
    mysql_entra_admin = {
      login     = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
      object_id = "abcdef00-1234-1234-1234-123456789012"
      tenant_id = "abcdef00-1234-1234-1234-123456789012"
    }
    mysql_entra_app_database_user        = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
    mysql_entra_admin_wait_seconds       = 300
    key_vault_soft_delete_retention_days = 90
  }
}

run "accept_access_rules" {
  command = plan
  variables {
    storage_network_rules_default_action          = "Deny"
    app_service_scm_ip_restrictions               = [{ ip_address = "192.0.2.0/24", action = "Deny" }, { service_tag = "AzureCloud", action = "Allow" }]
    app_service_scm_ip_restriction_default_action = "Allow"
  }
}

run "accept_origin_header" {
  command = plan
  variables {
    cdn_provider             = "cloudflare"
    app_service              = { cdn_origin_header_name = "x_forwarded_host" }
    cdn_origin_header_values = ["shop.example.org"]
  }
}

run "accept_lock_limits" {
  command = plan
  variables {
    lock = {
      kind  = "CanNotDelete"
      name  = "a.a.a.a.a.a.a.a.a.a.a.a.a.a.a.a.a.a.a.a.a.a.a.a.a.a.a.a.a.a.a.a.a.a.a.a.a.a.a.a.a.a.a.a._9"
      notes = join("", [for i in range(512) : "a"])
    }
    mysql_audit_log_events = ["CONNECTION_V2", "DDL"]
  }
}

run "accept_single_letter_lock" {
  command = plan
  variables { lock = { kind = "CanNotDelete", name = "a" } }
}

run "reject_project_name_short" {
  command = plan
  variables { project_name = "a" }
  expect_failures = [var.project_name]
}

run "reject_project_name_long" {
  command = plan
  variables { project_name = "aaaaaaaaaaaaaaaaaaaaaaaaa" }
  expect_failures = [var.project_name]
}

run "reject_project_name_leading_hyphen" {
  command = plan
  variables { project_name = "-a" }
  expect_failures = [var.project_name]
}

run "reject_project_name_trailing_hyphen" {
  command = plan
  variables { project_name = "a-" }
  expect_failures = [var.project_name]
}

run "reject_project_name_leading_digit" {
  command = plan
  variables { project_name = "1a" }
  expect_failures = [var.project_name]
}

run "reject_project_name_upper" {
  command = plan
  variables { project_name = "aB" }
  expect_failures = [var.project_name]
}

run "reject_site_name_short" {
  command = plan
  variables { site_name = "a" }
  expect_failures = [var.site_name]
}

run "reject_site_name_long" {
  command = plan
  variables { site_name = "aaaaaaaaaaaaaaaaaaaaaaa" }
  expect_failures = [var.site_name]
}

run "reject_site_name_leading_hyphen" {
  command = plan
  variables { site_name = "-a" }
  expect_failures = [var.site_name]
}

run "reject_site_name_trailing_hyphen" {
  command = plan
  variables { site_name = "a-" }
  expect_failures = [var.site_name]
}

run "reject_site_name_leading_digit" {
  command = plan
  variables { site_name = "1a" }
  expect_failures = [var.site_name]
}

run "reject_site_name_upper" {
  command = plan
  variables { site_name = "aB" }
  expect_failures = [var.site_name]
}

run "reject_environment_unknown" {
  command = plan
  variables { environment = "prod" }
  expect_failures = [var.environment]
}

run "reject_name_discriminator_empty" {
  command = plan
  variables { name_discriminator = "" }
  expect_failures = [var.name_discriminator]
}

run "reject_name_discriminator_hyphen" {
  command = plan
  variables { name_discriminator = "a-b" }
  expect_failures = [var.name_discriminator]
}

run "reject_name_discriminator_long" {
  command = plan
  variables { name_discriminator = "abcde" }
  expect_failures = [var.name_discriminator]
}

run "reject_name_discriminator_upper" {
  command = plan
  variables { name_discriminator = "A" }
  expect_failures = [var.name_discriminator]
}

run "reject_deployer_object_id_upper" {
  command = plan
  variables {
    deployer_object_id = "ABCDEF00-1234-1234-1234-123456789012"
    deployer_tenant_id = "abcdef00-1234-1234-1234-123456789012"
  }
  expect_failures = [var.deployer_object_id]
}

run "reject_deployer_tenant_id_upper" {
  command = plan
  variables {
    deployer_tenant_id = "ABCDEF00-1234-1234-1234-123456789012"
    deployer_object_id = "abcdef00-1234-1234-1234-123456789012"
  }
  expect_failures = [var.deployer_tenant_id]
}

run "reject_mysql_entra_admin_empty" {
  command = plan
  variables {
    mysql_entra_admin = { login = "", object_id = "abcdef00-1234-1234-1234-123456789012", tenant_id = "abcdef00-1234-1234-1234-123456789012" }
  }
  expect_failures = [var.mysql_entra_admin]
}

run "reject_mysql_entra_admin_long" {
  command = plan
  variables {
    mysql_entra_admin = {
      login     = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
      object_id = "abcdef00-1234-1234-1234-123456789012"
      tenant_id = "abcdef00-1234-1234-1234-123456789012"
    }
  }
  expect_failures = [var.mysql_entra_admin]
}

run "reject_mysql_entra_app_database_user_empty" {
  command = plan
  variables { mysql_entra_app_database_user = "" }
  expect_failures = [var.mysql_entra_app_database_user]
}

run "reject_mysql_entra_app_database_user_long" {
  command = plan
  variables { mysql_entra_app_database_user = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" }
  expect_failures = [var.mysql_entra_app_database_user]
}

run "reject_mysql_entra_admin_wait_seconds_negative" {
  command = plan
  variables { mysql_entra_admin_wait_seconds = -1 }
  expect_failures = [var.mysql_entra_admin_wait_seconds]
}

run "reject_mysql_entra_admin_wait_seconds_long" {
  command = plan
  variables { mysql_entra_admin_wait_seconds = 301 }
  expect_failures = [var.mysql_entra_admin_wait_seconds]
}

run "reject_mysql_entra_admin_wait_seconds_fraction" {
  command = plan
  variables { mysql_entra_admin_wait_seconds = 1.5 }
  expect_failures = [var.mysql_entra_admin_wait_seconds]
}

run "accept_whole_key_vault_soft_delete_retention_days" {
  command = plan
  variables { key_vault_soft_delete_retention_days = 30 }
}

run "accept_null_key_vault_soft_delete_retention_days" {
  command = plan
  variables { key_vault_soft_delete_retention_days = null }
}

run "reject_fractional_key_vault_soft_delete_retention_days" {
  command = plan
  variables { key_vault_soft_delete_retention_days = 7.5 }
  expect_failures = [var.key_vault_soft_delete_retention_days]
}

run "reject_key_vault_soft_delete_retention_days_short" {
  command = plan
  variables { key_vault_soft_delete_retention_days = 6 }
  expect_failures = [var.key_vault_soft_delete_retention_days]
}

run "reject_key_vault_soft_delete_retention_days_long" {
  command = plan
  variables { key_vault_soft_delete_retention_days = 91 }
  expect_failures = [var.key_vault_soft_delete_retention_days]
}

run "reject_storage_network_rules_default_action_lower" {
  command = plan
  variables { storage_network_rules_default_action = "allow" }
  expect_failures = [var.storage_network_rules_default_action]
}

run "reject_app_service_scm_ip_restrictions_empty" {
  command = plan
  variables { app_service_scm_ip_restrictions = [{}] }
  expect_failures = [var.app_service_scm_ip_restrictions]
}

run "reject_app_service_scm_ip_restrictions_both" {
  command = plan
  variables { app_service_scm_ip_restrictions = [{ ip_address = "192.0.2.0/24", service_tag = "AzureCloud" }] }
  expect_failures = [var.app_service_scm_ip_restrictions]
}

run "reject_app_service_scm_ip_restrictions_action" {
  command = plan
  variables { app_service_scm_ip_restrictions = [{ ip_address = "192.0.2.0/24", action = "deny" }] }
  expect_failures = [var.app_service_scm_ip_restrictions]
}

run "reject_app_service_scm_ip_restriction_default_action_lower" {
  command = plan
  variables { app_service_scm_ip_restriction_default_action = "allow" }
  expect_failures = [var.app_service_scm_ip_restriction_default_action]
}

run "reject_app_service_header" {
  command = plan
  variables { app_service = { cdn_origin_header_name = "host" } }
  expect_failures = [var.app_service]
}

run "reject_cdn_provider_unknown" {
  command = plan
  variables { cdn_provider = "none" }
  expect_failures = [var.cdn_provider]
}

run "reject_lock_kind" {
  command = plan
  variables { lock = { kind = "ReadOnly" } }
  expect_failures = [var.lock]
}

run "reject_lock_name_empty" {
  command = plan
  variables { lock = { kind = "CanNotDelete", name = "" } }
  expect_failures = [var.lock]
}

run "reject_lock_name_long" {
  command = plan
  variables {
    lock = { kind = "CanNotDelete", name = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" }
  }
  expect_failures = [var.lock]
}

run "reject_lock_name_dot" {
  command = plan
  variables { lock = { kind = "CanNotDelete", name = "a." } }
  expect_failures = [var.lock]
}

run "reject_lock_notes_long" {
  command = plan
  variables { lock = { kind = "CanNotDelete", notes = join("", [for i in range(513) : "a"]) } }
  expect_failures = [var.lock]
}

run "reject_mysql_audit_log_events_empty" {
  command = plan
  variables { mysql_audit_log_events = [] }
  expect_failures = [var.mysql_audit_log_events]
}

run "reject_mysql_audit_log_events_lower" {
  command = plan
  variables { mysql_audit_log_events = ["ddl"] }
  expect_failures = [var.mysql_audit_log_events]
}

run "reject_mysql_audit_log_events_duplicate" {
  command = plan
  variables { mysql_audit_log_events = ["DDL", "DDL"] }
  expect_failures = [var.mysql_audit_log_events]
}
