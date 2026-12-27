# ============================================================================
# OUTPUTS
# ============================================================================

output "shared_resource_group" {
  description = "Shared resource group name"
  value       = module.shared.resource_group_name
}

output "shared_app_service_plan" {
  description = "Shared App Service Plan ID"
  value       = module.shared.app_service_plan_id
}

output "sites" {
  description = "Deployed WordPress sites"
  value = {
    for site_name, site in module.wordpress_sites : site_name => {
      wordpress_url  = site.wordpress_url
      admin_url      = site.wordpress_admin_url
      resource_group = site.resource_group_name
      app_service    = site.app_service_default_hostname
    }
  }
}
