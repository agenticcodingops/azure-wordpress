mock_provider "cloudflare" {}

# Terraform 1.9.8 expects an object of defaults for each computed result element,
# even though the provider schema declares result as a list of objects. Keep the
# zone ID deterministic and let DNS resources exercise the real expressions.
override_data {
  target = data.cloudflare_zones.main
  values = {
    result = { id = "00000000000000000000000000000001", name = "example.com" }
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
    condition     = cloudflare_dns_record.site["site"].zone_id == "00000000000000000000000000000001"
    error_message = "Site DNS records must use the deterministic zone ID from the zones override."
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
