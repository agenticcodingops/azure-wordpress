# Outputs

output "app_service_url" {
  description = "App Service default hostname"
  value       = "https://${module.wordpress.app_service_default_hostname}"
}

output "wordpress_url" {
  description = "WordPress site URL"
  value       = module.wordpress.wordpress_url
}

output "wordpress_admin_url" {
  description = "WordPress admin URL"
  value       = module.wordpress.wordpress_admin_url
}

output "resource_group_name" {
  description = "Resource group containing site resources"
  value       = module.wordpress.resource_group_name
}
