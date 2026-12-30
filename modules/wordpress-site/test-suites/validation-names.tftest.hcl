# Regenerate with scripts/tests/generate_validation_rows.py.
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

run "accept_project_name_0" {
  command = plan
  variables { project_name = "a00000000000000000000009" }
}

run "reject_project_name_0" {
  command = plan
  variables { project_name = "a_0000000000000000000009" }
  expect_failures = [var.project_name]
}

run "accept_site_name_1" {
  command = plan
  variables { site_name = "a000000000000000000009" }
}

run "reject_site_name_1" {
  command = plan
  variables { site_name = "a.00000000000000000009" }
  expect_failures = [var.site_name]
}

run "accept_name_discriminator_2" {
  command = plan
  variables { name_discriminator = "a009" }
}

run "reject_name_discriminator_2" {
  command = plan
  variables { name_discriminator = "a_09" }
  expect_failures = [var.name_discriminator]
}

run "accept_project_name_3" {
  command = plan
  variables { project_name = "a4am-mez0uip3wajvgtg02l9" }
}

run "reject_project_name_3" {
  command = plan
  variables { project_name = "a4am-mez0uip3wajv_tg02l9" }
  expect_failures = [var.project_name]
}

run "accept_site_name_4" {
  command = plan
  variables { site_name = "a-6m6t9k7yxfn2j4-mgrb9" }
}

run "reject_site_name_4" {
  command = plan
  variables { site_name = "a.6m6t9k7yxfn2j4-mgrb9" }
  expect_failures = [var.site_name]
}

run "accept_name_discriminator_5" {
  command = plan
  variables { name_discriminator = "ank9" }
}

run "reject_name_discriminator_5" {
  command = plan
  variables { name_discriminator = "a_k9" }
  expect_failures = [var.name_discriminator]
}
