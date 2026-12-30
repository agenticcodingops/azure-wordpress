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

run "accept_urls_with_hosts" {
  command = plan
  variables {
    availability_tests = {
      query       = { url = "https://example.org/?probe=1" }
      port        = { url = "https://example.org:8443" }
      upper       = { url = "HTTPS://EXAMPLE.ORG" }
      plain       = { url = "http://localhost" }
      userinfo    = { url = "https://user@example.org/path" }
      empty-port  = { url = "https://example.org:/path" }
      unspecified = { url = "https://[::]/" }
      mapped      = { url = "http://[::ffff:192.0.2.1]/" }
      ipv6        = { url = "https://[::1]:8443/" }
    }
  }
}

run "reject_hostless_query" {
  command = plan
  variables { availability_tests = { probe = { url = "https://?probe=1" } } }
  expect_failures = [var.availability_tests]
}

run "reject_hostless_fragment" {
  command = plan
  variables { availability_tests = { probe = { url = "https://#section" } } }
  expect_failures = [var.availability_tests]
}

run "reject_hostless_port" {
  command = plan
  variables { availability_tests = { probe = { url = "https://:443" } } }
  expect_failures = [var.availability_tests]
}

run "reject_hostless_path" {
  command = plan
  variables { availability_tests = { probe = { url = "https:///path" } } }
  expect_failures = [var.availability_tests]
}

run "reject_hostless_empty" {
  command = plan
  variables { availability_tests = { probe = { url = "https://" } } }
  expect_failures = [var.availability_tests]
}

run "reject_hostless_space" {
  command = plan
  variables { availability_tests = { probe = { url = "https:// " } } }
  expect_failures = [var.availability_tests]
}

run "reject_hostless_userinfo" {
  command = plan
  variables { availability_tests = { probe = { url = "https://user@:443" } } }
  expect_failures = [var.availability_tests]
}

run "reject_empty_ip_literal" {
  command = plan
  variables { availability_tests = { probe = { url = "https://[]:443" } } }
  expect_failures = [var.availability_tests]
}

run "reject_bracketed_port" {
  command = plan
  variables { availability_tests = { probe = { url = "https://[:443]" } } }
  expect_failures = [var.availability_tests]
}

run "reject_bracketed_colon" {
  command = plan
  variables { availability_tests = { probe = { url = "https://[:]" } } }
  expect_failures = [var.availability_tests]
}
