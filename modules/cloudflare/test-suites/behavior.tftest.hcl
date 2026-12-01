mock_provider "cloudflare" {}

# Override the read rather than filling mock_data defaults: the zones schema has
# computed attributes Terraform 1.9.8 cannot synthesize. DNS resources stay
# unmodified so the assertions below exercise the real proxy/TTL/target logic.
override_data {
  target = data.cloudflare_zones.main
  values = {
    result = [{ id = "00000000000000000000000000000001", name = "example.com" }]
  }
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
