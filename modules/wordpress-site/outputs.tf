# WordPress Site Composition Outputs

output "site_name" {
  description = "The site name"
  value       = var.site_name
}

output "resource_group_name" {
  description = "Name of the resource group"
  value       = azurerm_resource_group.main.name
}

output "resource_group_id" {
  description = "ID of the resource group"
  value       = azurerm_resource_group.main.id
}

# Networking outputs
output "vnet_id" {
  description = "Virtual Network ID"
  value       = module.networking.vnet_id
}

output "vnet_name" {
  description = "Virtual Network name"
  value       = module.networking.vnet_name
}

# Database outputs
output "database_server_id" {
  description = "MySQL server ID"
  value       = module.database.server_id
}

output "database_server_name" {
  description = "MySQL server name"
  value       = module.database.server_name
}

output "database_server_fqdn" {
  description = "MySQL server FQDN"
  value       = module.database.server_fqdn
}

output "mysql_entra_stage" {
  description = "How far the passwordless database path has gone, 0 to 4: 0 none, 1 identity and administrator, 2 app switched to the token login, 3 DATABASE_PASSWORD dropped from the production app, 4 aad_auth_only ON. Known at plan time. The stage flags must be turned on in order, so this is also the number of flags that are on."
  value       = local.mysql_entra_stage
}

output "database_name" {
  description = "WordPress database name"
  value       = module.database.database_name
}

# App Service outputs
output "app_service_id" {
  description = "Web App ID"
  value       = module.app_service.id
}

output "app_service_name" {
  description = "Web App name"
  value       = module.app_service.name
}

output "app_service_default_hostname" {
  description = "Web App default hostname"
  value       = module.app_service.default_hostname
}

output "app_service_plan_id" {
  description = "App Service Plan ID"
  value       = module.app_service.plan_id
}

output "app_service_principal_id" {
  description = "Web App managed identity principal ID. Use this to grant the site access to resources the module does not own, without re-reading the app via a data source."
  value       = module.app_service.principal_id
}

output "staging_slot_hostname" {
  description = "Staging slot hostname"
  value       = module.app_service.staging_slot_hostname
}

output "staging_slot_principal_id" {
  description = "Staging slot managed identity principal ID"
  value       = module.app_service.staging_slot_principal_id
}

output "staging_slot_enabled" {
  description = "Whether the staging slot is created: app_service.staging_slot_enabled is true and the SKU is S* or P*. Known at plan time; staging_slot_hostname and staging_slot_principal_id are null when this is false."
  value       = module.app_service.staging_slot_enabled
}

# Key Vault outputs
output "key_vault_id" {
  description = "Key Vault ID"
  value       = module.key_vault.id
}

output "key_vault_uri" {
  description = "Key Vault URI"
  value       = module.key_vault.uri
}

output "key_vault_secret_versionless_uris" {
  description = "Map of Key Vault secret names to versionless URIs, including any supplied via extra_secrets"
  value       = module.key_vault.secret_versionless_uris
}

# Storage outputs
output "storage_account_name" {
  description = "Storage Account name"
  value       = module.storage.account_name
}

output "storage_blob_endpoint" {
  description = "Storage blob endpoint"
  value       = module.storage.primary_blob_endpoint
}

output "storage_additional_container_names" {
  description = "Additional storage container names created"
  value       = module.storage.additional_container_names
}

# App Service backup outputs. The SAS itself is never an output; these two dates let a
# scheduled plan-only run warn before a rotation is due.
output "app_service_backup_sas_rotation_rfc3339" {
  description = "When the backup container SAS is next re-issued: the first plan after this time replaces it, which is the date to act on. Null when app_service_backup_enabled is false."
  value       = one(time_rotating.backup_sas[*].rotation_rfc3339)
}

output "app_service_backup_sas_expiry_rfc3339" {
  description = "When the current backup container SAS expires. The backup fails after this if no plan has been applied since the rotation date. Null when app_service_backup_enabled is false."
  value       = one(time_offset.backup_sas_expiry[*].rfc3339)
}

# Monitoring outputs
output "app_insights_id" {
  description = "Application Insights ID"
  value       = azurerm_application_insights.main.id
}

output "app_insights_name" {
  description = "Application Insights name"
  value       = azurerm_application_insights.main.name
}

output "log_analytics_workspace_id" {
  description = "Log Analytics Workspace ID"
  value       = local.workspace_id
}

output "action_group_id" {
  description = "ID of the site action group, for routing your own alerts to the same recipients. Null when alert_recipients is empty (no group is created)."
  value       = one(azurerm_monitor_action_group.main[*].id)
}

output "availability_test_ids" {
  description = "Map of availability_tests key to standard web test ID. Empty when no tests are configured."
  value       = { for key, test in azurerm_application_insights_standard_web_test.main : key => test.id }
}

# Front Door outputs (conditional)
# NOTE: Uses local.fd_config.enabled which defaults to true via coalesce
output "front_door_endpoint_hostname" {
  description = "Front Door endpoint hostname (for DNS CNAME)"
  value       = local.fd_config.enabled ? module.front_door[0].endpoint_hostname : null
}

output "front_door_profile_id" {
  description = "Front Door profile ID"
  value       = local.fd_config.enabled ? module.front_door[0].profile_id : null
}

output "front_door_resource_guid" {
  description = "Front Door profile resource GUID (for App Service IP restriction)"
  value       = local.fd_config.enabled ? module.front_door[0].resource_guid : null
}

output "custom_domain_validation_token" {
  description = "TXT record value for custom domain validation"
  value       = local.fd_config.enabled ? module.front_door[0].custom_domain_validation_token : null
}

# Cloudflare outputs (conditional)
output "cloudflare_zone_id" {
  description = "Cloudflare zone ID (when cdn_provider = cloudflare)"
  value       = var.cdn_provider == "cloudflare" && length(module.cloudflare) > 0 ? module.cloudflare[0].zone_id : null
}

output "cloudflare_nameservers" {
  description = "Cloudflare nameservers for this zone"
  value       = var.cdn_provider == "cloudflare" && length(module.cloudflare) > 0 ? module.cloudflare[0].nameservers : null
}

output "cloudflare_dns_hostname" {
  description = "DNS hostname managed by Cloudflare"
  value       = var.cdn_provider == "cloudflare" && length(module.cloudflare) > 0 ? module.cloudflare[0].dns_record_hostnames[var.site_name] : null
}

output "cloudflare_proxied" {
  description = "Whether Cloudflare proxy (CDN) is active"
  value       = var.cdn_provider == "cloudflare" && length(module.cloudflare) > 0 ? module.cloudflare[0].proxied_status[var.site_name] : false
}

# CDN provider info
output "cdn_provider" {
  description = "Active CDN provider"
  value       = var.cdn_provider
}

# URLs
output "wordpress_url" {
  description = "WordPress site URL"
  value       = "https://${var.custom_domain}"
}

output "wordpress_admin_url" {
  description = "WordPress admin URL"
  value       = "https://${var.custom_domain}/wp-admin"
}

output "custom_domain_verification_id" {
  description = "Value of the asuid TXT record that proves ownership of custom_domain to App Service (asuid.<subdomain>, or asuid for an apex domain). Publish it before the hostname binding is created whenever this module does not manage the Cloudflare records. Not the Front Door token, which is custom_domain_validation_token."
  # Not sensitive, on purpose: the value is published in a public DNS TXT record, and one sensitive
  # output would stop a root that outputs the whole module object from planning, which worked in
  # v5.0.0 (.test-roots/whole-module-output). The app-service output is declared sensitive, so the
  # value always carries the mark nonsensitive() removes; Terraform 1.6 rejects the call otherwise.
  value = nonsensitive(module.app_service.custom_domain_verification_id)
}
