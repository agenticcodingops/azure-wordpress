# Database Module Outputs
# These outputs are consumed by App Service and monitoring modules

output "server_id" {
  description = "ID of the MySQL Flexible Server"
  value       = azurerm_mysql_flexible_server.main.id
}

output "server_name" {
  description = "Name of the MySQL Flexible Server"
  value       = azurerm_mysql_flexible_server.main.name
}

output "server_fqdn" {
  description = "FQDN of the MySQL Flexible Server"
  value       = azurerm_mysql_flexible_server.main.fqdn
}

output "database_name" {
  description = "Name of the WordPress database"
  value       = azurerm_mysql_flexible_database.wordpress.name
}

output "admin_username" {
  description = "MySQL admin username"
  value       = azurerm_mysql_flexible_server.main.administrator_login
  sensitive   = true
}

output "audit_log_events" {
  description = "The events the server's audit log records, as a comma-separated string. Null while audit_log_enabled is false."
  value       = one(azurerm_mysql_flexible_server_configuration.audit_log_events[*].value)
}
