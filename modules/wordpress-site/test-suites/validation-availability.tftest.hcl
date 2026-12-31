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

run "accept_probe_limits" {
  command = plan
  variables {
    availability_tests = {
      a = {
        path                        = "/"
        http_verb                   = "HEAD"
        headers                     = { Accept = "text/html" }
        expected_status_code        = 100
        content_match               = "x"
        frequency                   = 300
        timeout                     = 30
        geo_locations               = ["us-va-ash-azr"]
        failed_location_count       = 1
        ssl_cert_remaining_lifetime = 1
        alert_severity              = 0
      }
      probe-12345678901234 = {
        url                  = "HTTPS://example.org/"
        http_verb            = "OPTIONS"
        expected_status_code = 599
        frequency            = 900
        timeout              = 120
        geo_locations = [
          "us-va-ash-azr", "us-il-ch1-azr", "us-tx-sn1-azr", "us-ca-sjc-azr",
          "us-fl-mia-edge", "emea-ru-msa-edge", "emea-se-sto-edge", "emea-nl-ams-azr",
          "emea-gb-db3-azr", "emea-fr-pra-edge", "emea-ch-zrh-edge", "apac-hk-hkn-azr",
          "apac-sg-sin-azr", "apac-jp-kaw-edge", "emea-au-syd-edge", "latam-br-gru-edge",
        ]
        failed_location_count       = 16
        ssl_check_enabled           = true
        ssl_cert_remaining_lifetime = 365
        alert_severity              = 4
      }
    }
  }
}

run "reject_empty_key" {
  command = plan
  variables { availability_tests = { "" = {} } }
  expect_failures = [var.availability_tests]
}

run "reject_long_key" {
  command = plan
  variables { availability_tests = { "aaaaaaaaaaaaaaaaaaaaa" = {} } }
  expect_failures = [var.availability_tests]
}

run "reject_leading_hyphen" {
  command = plan
  variables { availability_tests = { "-a" = {} } }
  expect_failures = [var.availability_tests]
}

run "reject_upper_key" {
  command = plan
  variables { availability_tests = { "A" = {} } }
  expect_failures = [var.availability_tests]
}

run "reject_ftp" {
  command = plan
  variables { availability_tests = { probe = { url = "ftp://example.org" } } }
  expect_failures = [var.availability_tests]
}

run "reject_relative_path" {
  command = plan
  variables { availability_tests = { probe = { path = "health" } } }
  expect_failures = [var.availability_tests]
}

run "reject_unknown_verb" {
  command = plan
  variables { availability_tests = { probe = { http_verb = "TRACE" } } }
  expect_failures = [var.availability_tests]
}

run "reject_reserved_host" {
  command = plan
  variables { availability_tests = { probe = { headers = { hOSt = "example.org" } } } }
  expect_failures = [var.availability_tests]
}

run "reject_reserved_agent" {
  command = plan
  variables { availability_tests = { probe = { headers = { User-AGENT = "test" } } } }
  expect_failures = [var.availability_tests]
}

run "reject_status_low" {
  command = plan
  variables { availability_tests = { probe = { expected_status_code = 99 } } }
  expect_failures = [var.availability_tests]
}

run "reject_status_high" {
  command = plan
  variables { availability_tests = { probe = { expected_status_code = 600 } } }
  expect_failures = [var.availability_tests]
}

run "reject_fractional_status" {
  command = plan
  variables { availability_tests = { probe = { expected_status_code = 200.5 } } }
  expect_failures = [var.availability_tests]
}

run "reject_empty_match" {
  command = plan
  variables { availability_tests = { probe = { content_match = "" } } }
  expect_failures = [var.availability_tests]
}

run "reject_frequency" {
  command = plan
  variables { availability_tests = { probe = { frequency = 301 } } }
  expect_failures = [var.availability_tests]
}

run "reject_timeout" {
  command = plan
  variables { availability_tests = { probe = { timeout = 31 } } }
  expect_failures = [var.availability_tests]
}

run "reject_no_locations" {
  command = plan
  variables { availability_tests = { probe = { geo_locations = [] } } }
  expect_failures = [var.availability_tests]
}

run "reject_unknown_location" {
  command = plan
  variables { availability_tests = { probe = { geo_locations = ["unknown"] } } }
  expect_failures = [var.availability_tests]
}

run "reject_duplicate_locations" {
  command = plan
  variables { availability_tests = { probe = { geo_locations = ["us-va-ash-azr", "us-va-ash-azr"] } } }
  expect_failures = [var.availability_tests]
}

run "accept_whole_and_null_probe_counts" {
  command = plan
  variables {
    availability_tests = {
      explicit = { failed_location_count = 2, ssl_cert_remaining_lifetime = 30 }
      defaults = { failed_location_count = null, ssl_cert_remaining_lifetime = null }
    }
  }
}

run "reject_fractional_failed_location_count" {
  command = plan
  variables { availability_tests = { probe = { failed_location_count = 1.5 } } }
  expect_failures = [var.availability_tests]
}

run "reject_zero_failures" {
  command = plan
  variables { availability_tests = { probe = { failed_location_count = 0 } } }
  expect_failures = [var.availability_tests]
}

run "reject_too_many_failures" {
  command = plan
  variables { availability_tests = { probe = { geo_locations = ["us-va-ash-azr"], failed_location_count = 2 } } }
  expect_failures = [var.availability_tests]
}

run "reject_fractional_ssl_cert_remaining_lifetime" {
  command = plan
  variables { availability_tests = { probe = { ssl_cert_remaining_lifetime = 1.5 } } }
  expect_failures = [var.availability_tests]
}

run "reject_zero_lifetime" {
  command = plan
  variables { availability_tests = { probe = { ssl_cert_remaining_lifetime = 0 } } }
  expect_failures = [var.availability_tests]
}

run "reject_long_lifetime" {
  command = plan
  variables { availability_tests = { probe = { ssl_cert_remaining_lifetime = 366 } } }
  expect_failures = [var.availability_tests]
}

run "reject_lifetime_without_check" {
  command = plan
  variables { availability_tests = { probe = { ssl_cert_remaining_lifetime = 1, ssl_check_enabled = false } } }
  expect_failures = [var.availability_tests]
}

run "reject_lifetime_on_http" {
  command = plan
  variables { availability_tests = { probe = { ssl_cert_remaining_lifetime = 1, url = "http://example.org" } } }
  expect_failures = [var.availability_tests]
}

run "reject_ssl_on_http" {
  command = plan
  variables { availability_tests = { probe = { ssl_check_enabled = true, url = "http://example.org" } } }
  expect_failures = [var.availability_tests]
}

run "reject_severity_low" {
  command = plan
  variables { availability_tests = { probe = { alert_severity = -1 } } }
  expect_failures = [var.availability_tests]
}

run "reject_severity_high" {
  command = plan
  variables { availability_tests = { probe = { alert_severity = 5 } } }
  expect_failures = [var.availability_tests]
}
