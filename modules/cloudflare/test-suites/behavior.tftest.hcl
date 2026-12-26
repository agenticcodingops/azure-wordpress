# Run through scripts/tests/run_cloudflare_suite.py, which serves the provider's
# loopback-only zones fixture. Terraform 1.9.8 cannot mock a
# computed nested list: object defaults produce an empty list and list values
# are rejected. Use the real provider so the zone lookup and DNS plans are tested.
provider "cloudflare" {
  api_token = "0000000000000000000000000000000000000000"
  # A literal loopback URL also fails closed without the fixture runner.
  base_url = "http://127.0.0.1:18765/"
}
variables {
  domain            = "example.com"
  sites             = { site = { origin_hostname = "app.azurewebsites.net", environment = "nonprod" } }
  enable_waf        = false
  enable_page_rules = false
}
run "cloudflare_proxies_dns" {
  command = plan
  variables { cdn_provider = "cloudflare" }
  assert {
    condition     = cloudflare_dns_record.site["site"].zone_id == "00000000000000000000000000000001"
    error_message = "Site DNS records must use the deterministic zone ID from the zones fixture."
  }
  assert {
    condition     = cloudflare_dns_record.site["site"].proxied && cloudflare_dns_record.site["site"].ttl == 1 && cloudflare_dns_record.site["site"].content == "app.azurewebsites.net"
    error_message = "Cloudflare mode must proxy site DNS records with automatic TTL."
  }
}
run "front_door_uses_dns_only" {
  command = plan
  variables {
    cdn_provider         = "azure_front_door"
    front_door_hostnames = { site = "frontdoor.azurefd.net" }
  }
  assert {
    condition     = !cloudflare_dns_record.site["site"].proxied && cloudflare_dns_record.site["site"].ttl == 300 && cloudflare_dns_record.site["site"].content == "frontdoor.azurefd.net"
    error_message = "Front Door mode must create a DNS-only record targeting Front Door."
  }
}

run "direct_uses_origin_dns_only" {
  command = plan
  variables { cdn_provider = "direct" }
  assert {
    condition     = !cloudflare_dns_record.site["site"].proxied && cloudflare_dns_record.site["site"].ttl == 300 && cloudflare_dns_record.site["site"].content == "app.azurewebsites.net"
    error_message = "Direct mode must create a DNS-only record targeting the origin with a 300-second TTL."
  }
}

run "site_can_disable_proxy" {
  command = plan
  variables {
    cdn_provider = "cloudflare"
    sites = {
      site = { origin_hostname = "app.azurewebsites.net", environment = "nonprod", proxied = false }
    }
  }
  assert {
    condition     = !cloudflare_dns_record.site["site"].proxied && cloudflare_dns_record.site["site"].ttl == 300
    error_message = "A per-site proxy opt-out must keep DNS-only mode even with the Cloudflare CDN selected."
  }
}

run "two_label_ending_zone_plans" {
  command = plan
  variables { domain = "example.co.uk" }
  assert {
    condition     = output.zone_name == "example.co.uk" && cloudflare_dns_record.www["site"].content == "example.co.uk"
    error_message = "A zone such as example.co.uk must be the zone name and the www record's target."
  }
}

run "empty_label_domain_rejected" {
  command = plan
  variables { domain = "example..uk" }
  expect_failures = [var.domain]
}
