mock_provider "azurerm" {
  mock_data "azurerm_client_config" {
    defaults = {
      tenant_id       = "00000000-0000-0000-0000-000000000001"
      object_id       = "00000000-0000-0000-0000-000000000002"
      subscription_id = "00000000-0000-0000-0000-000000000003"
    }
  }
}
# The zone lookup needs a nested list that Terraform cannot mock.
# The suite runner serves Cloudflare reads on loopback.
provider "cloudflare" {
  api_token = "0000000000000000000000000000000000000000"
  base_url  = "http://127.0.0.1:18765/"
}
mock_provider "null" {}
mock_provider "random" {}
mock_provider "time" {}

variables {
  azure_subscription_id = "00000000-0000-0000-0000-000000000003"
  cloudflare_domain     = "example.com"
  cloudflare_api_token  = "unused-by-mock"
  project_name          = "example"
  sites = {
    blog = { custom_domain = "blog.example.com", subdomain = "blog" }
    news = { custom_domain = "news.example.com", subdomain = "news" }
  }
}

run "plan_example" {
  command = plan

  assert {
    condition     = alltrue([for name, site in var.sites : output.sites[name].wordpress_url == "https://${site.custom_domain}"])
    error_message = "Each site URL must use its configured domain."
  }
}
