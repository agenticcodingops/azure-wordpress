# WordPress Site Composition Variables
# Orchestrates Layer 1 → Layer 2 modules for a complete WordPress site

variable "project_name" {
  description = "Project name used in resource naming (lowercase, 2-24 chars)"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,22}[a-z0-9]$", var.project_name))
    error_message = "Project name must be 2-24 lowercase alphanumeric characters with optional hyphens."
  }
}

variable "site_name" {
  description = "Site name used for resource naming (lowercase, hyphens only)"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,20}[a-z0-9]$", var.site_name))
    error_message = "Site name must be 2-22 characters, start with letter, end with letter/number, contain only lowercase letters, numbers, and hyphens."
  }
}

variable "environment" {
  description = "Environment name (nonprod or production)"
  type        = string

  validation {
    condition     = contains(["nonprod", "production"], var.environment)
    error_message = "Environment must be 'nonprod' or 'production'."
  }
}

variable "location" {
  description = "Azure region for all resources"
  type        = string
}

variable "tenant_id" {
  description = "Azure AD tenant ID"
  type        = string
}

# The deploying principal. Flat top-level variables, not object attributes, so a
# plan-time value never depends on how an object is assembled.
variable "deployer_object_id" {
  description = "Object ID of the principal that runs terraform apply; it gets the Terraform secret-management access policy on the site's Key Vault. Null (the default) keeps the module's own azurerm_client_config read. Set it, together with deployer_tenant_id, only when plan and apply run as different identities or when the caller needs its own depends_on on this module; pass a lowercase value known at plan time. The policy's object_id forces replacement, so a value that differs from the principal that created the existing policy replaces it: do that only as a planned identity cutover."
  type        = string
  default     = null

  validation {
    condition     = var.deployer_object_id == null || can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.deployer_object_id))
    error_message = "deployer_object_id must be a lowercase GUID (an uppercase value differs from the ID Azure returns and would force the policy to be replaced)."
  }
}

variable "deployer_tenant_id" {
  description = "Tenant ID of the principal that runs terraform apply, used on its Key Vault access policy. Null (the default) keeps the module's own azurerm_client_config read. Set it together with deployer_object_id, as a lowercase value."
  type        = string
  default     = null

  validation {
    condition     = var.deployer_tenant_id == null || can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.deployer_tenant_id))
    error_message = "deployer_tenant_id must be a lowercase GUID."
  }
}

# Site configuration
variable "custom_domain" {
  description = "Custom domain for the WordPress site"
  type        = string
}

variable "wordpress_version" {
  description = "Passed to app-service as docker_image_tag (the name is historical). Tag of Microsoft's WordPress container image (appsvc/wordpress-debian-php): the PHP version, not a WordPress version. Floating tags exist for 8.2 and 8.3 only; the 8.4 series is published as dated tags (for example 8.4_20260922.3.tuxprod), so \"8.4\" alone does not exist on the registry. A dated tag (8.x_YYYYMMDD.N.tuxprod) disables automatic platform image updates, which makes image patching the consumer's job."
  type        = string
  default     = "8.3"
}

# Database configuration
# NOTE: sku_name, backup_retention_days and geo_redundant_backup intentionally carry
# NO default. Their default is selected by environment in main.tf's db_config local;
# giving them an optional() default here would mean null never reaches that coalesce
# and the environment-aware branch could never run.
variable "database" {
  description = "Database configuration. sku_name, backup_retention_days and geo_redundant_backup default by environment when unset - see Environment-aware Defaults in the repository README. NOTE: geo_redundant_backup forces replacement of the MySQL server, so set it explicitly on an existing deployment before upgrading. mysql_version defaults to 8.0.21; changing it on an existing server is an in-place, irreversible major-version upgrade (see Upgrading MySQL 8.0 to 8.4 in this module's README). slow_query_log_enabled (default false) sets the slow_query_log and long_query_time server parameters (long_query_time defaults to 2 seconds), so the MySqlSlowLogs category of the MySQL diagnostic setting carries rows."
  type = object({
    sku_name                  = optional(string)
    storage_size_gb           = optional(number, 100)
    storage_iops              = optional(number, 700)
    backup_retention_days     = optional(number)
    geo_redundant_backup      = optional(bool)
    high_availability_mode    = optional(string, "Disabled")
    storage_auto_grow_enabled = optional(bool, true)
    # Constant default, not environment-aware. See mysql_version in modules/database.
    mysql_version = optional(string, "8.0.21")
    # Opt-in slow query log; constant defaults. The audit log inputs are flat: mysql_audit_log_*.
    slow_query_log_enabled = optional(bool, false)
    long_query_time        = optional(number, 2)
  })
  default = {}
}

# Passwordless database access with a managed identity. Off by default; nothing here
# changes a plan until a stage flag is set. The identities and the MySQL users are the
# caller's: this module creates neither, grants no Microsoft Graph permission and runs no
# CREATE AADUSER. The four stage flags are flat top-level bools, like the other
# security-relevant switches, and each needs the one before it (checked by preconditions on
# the resource group in main.tf: this module supports Terraform >= 1.6, and a validation that
# reads another variable needs 1.9). Each name says what its stage does, and mysql_entra_stage
# reports how many are on.
variable "mysql_entra_server_identity" {
  description = "The user-assigned identity the MySQL server uses to validate Microsoft Entra tokens: id (resource ID), client_id and principal_id. Created by the caller. Used from stage 1 (mysql_entra_stage_identity_enabled), where it is attached to the server and named as the administrator resource's identity_id; only id is read. Layout A (a separate server identity, an administrator that is a person or a group, and the app mapped to a non-admin MySQL user) needs the Microsoft Graph application permissions User.Read.All, GroupMember.Read.All and Application.Read.All granted to this identity by the caller. Layout B (the administrator is the app's own identity) needs no Graph permission. Null (the default) means unused."
  type = object({
    id           = string
    client_id    = string
    principal_id = string
  })
  default = null
}

variable "mysql_entra_admin" {
  description = "The MySQL server's Microsoft Entra administrator: login (the MySQL user name, at most 32 characters), object_id and tenant_id. Used from stage 1. The module passes object_id to the provider exactly as given and does not translate it. The azurerm documentation says that for a managed identity it should be the identity's client ID; the design rehearsal on a real server set the administrator by the identity's principal (object) ID and it worked. Confirm on the first stage-1 apply on a non-production server, and use the value that proves out for you. Layout B is the administrator and the app being the same identity: object_id equal to mysql_entra_app_identity.principal_id when the principal ID is the proven value, or mysql_entra_app_identity.client_id when the client ID is, with mysql_entra_app_database_user equal to login. Layout A uses different values. Null (the default) means unused."
  type = object({
    login     = string
    object_id = string
    tenant_id = string
  })
  default = null

  validation {
    condition     = var.mysql_entra_admin == null ? true : length(var.mysql_entra_admin.login) >= 1 && length(var.mysql_entra_admin.login) <= 32
    error_message = "mysql_entra_admin.login is a MySQL user name and must be 1 to 32 characters."
  }
}

variable "mysql_entra_app_identity" {
  description = "The user-assigned identity the WordPress app uses to log in to MySQL: id (resource ID), client_id and principal_id. Created by the caller. Used from stage 1, where it is attached to the production app only, never the staging slot, which makes that app SystemAssigned, UserAssigned; the system-assigned identity stays and keeps resolving Key Vault references. From stage 2 its client_id is the app's ENTRA_CLIENT_ID setting. The deploying principal needs Managed Identity Operator on it. Null (the default) means unused."
  type = object({
    id           = string
    client_id    = string
    principal_id = string
  })
  default = null
}

variable "mysql_entra_app_database_user" {
  description = "The MySQL user the app logs in as: its DATABASE_USERNAME from stage 2, at most 32 characters. The caller creates it (CREATE AADUSER) unless it is the administrator's login. Null (the default) means unused."
  type        = string
  default     = null

  validation {
    condition     = var.mysql_entra_app_database_user == null ? true : length(var.mysql_entra_app_database_user) >= 1 && length(var.mysql_entra_app_database_user) <= 32
    error_message = "mysql_entra_app_database_user is a MySQL user name and must be 1 to 32 characters."
  }
}

variable "mysql_entra_stage_identity_enabled" {
  description = "Stage 1 of the passwordless database path, off by default. Attaches mysql_entra_server_identity to the MySQL server, sets mysql_entra_admin as its Microsoft Entra administrator, and attaches mysql_entra_app_identity to the production app (SystemAssigned, UserAssigned). No app setting changes, so the app keeps using its password. Requires the three inputs. None of it replaces the server or the app, and turning it off removes the identity and the administrator again."
  type        = bool
  default     = false
  nullable    = false
}

variable "mysql_entra_admin_wait_seconds" {
  description = "Seconds to wait between attaching the server identity and creating the Entra administrator at stage 1, because a freshly attached identity can still be propagating and the API then fails transiently. Applies only while mysql_entra_stage_identity_enabled is true, and once, when the administrator is first created. 0 skips the wait. The default is 30."
  type        = number
  default     = 30
  nullable    = false

  validation {
    condition     = var.mysql_entra_admin_wait_seconds >= 0 && var.mysql_entra_admin_wait_seconds <= 300 && floor(var.mysql_entra_admin_wait_seconds) == var.mysql_entra_admin_wait_seconds
    error_message = "mysql_entra_admin_wait_seconds must be a whole number from 0 to 300."
  }
}

variable "mysql_entra_stage_app_switch_enabled" {
  description = "Stage 2, off by default; requires mysql_entra_stage_identity_enabled and mysql_entra_app_database_user. Sets ENABLE_MYSQL_MANAGED_IDENTITY=true, ENTRA_CLIENT_ID and DATABASE_USERNAME on the production app, so the image logs in with a token. The container restarts; on the Microsoft image that was measured with no failed request. With a staging slot, those names, and DATABASE_PASSWORD, become sticky and the slot keeps its password settings. Rejects app_service.extra_app_settings and extra_secret_app_settings that set CACHE_MYSQL_ACCESS_TOKEN=true (the token cache starts a PHP session on every request and writes the token to a file) or DB_SSL_CONNECTION=false (TLS off), and any that name ENABLE_MYSQL_MANAGED_IDENTITY, ENTRA_CLIENT_ID or DATABASE_USERNAME, which would override the staged value. Before turning it on, check that the site's wp-config.php carries the image's managed-identity block (see the README). To go back, switch stages 4 and 3 off first, then this one: the app needs its password setting back before the username does."
  type        = bool
  default     = false
  nullable    = false
}

variable "mysql_entra_stage_drop_password_enabled" {
  description = "Stage 3, off by default; requires mysql_entra_stage_app_switch_enabled. Removes DATABASE_PASSWORD from the production app, and rejects extra settings that name DATABASE_PASSWORD, which would put it back. The db-password Key Vault secret is still written, because the way back needs it, and the staging slot keeps its DATABASE_PASSWORD. Turn it off again, and apply, before turning stage 2 off."
  type        = bool
  default     = false
  nullable    = false
}

variable "mysql_entra_stage_aad_only_enabled" {
  description = "Stage 4, off by default; requires mysql_entra_stage_drop_password_enabled. Sets the aad_auth_only server parameter to ON, so only Microsoft Entra logins work and the password administrator can no longer connect. It is applied after the app update, so enabling stages 2 to 4 in one apply switches the app first. Fails at plan while a staging slot exists, because the slot still logs in with a password: set app_service.staging_slot_enabled = false first (the slot is then destroyed). Turn it off first when rolling back; that deletes the parameter's configuration resource, which resets it to OFF."
  type        = bool
  default     = false
  nullable    = false
}

variable "mysql_require_secure_transport" {
  description = "Set the MySQL require_secure_transport server parameter to ON, so the server refuses connections made without TLS, token logins included. The default, false, keeps the OFF every earlier release set. PHP connects with TLS by default (DB_SSL_CONNECTION defaults to true) but the image does not verify the server certificate, so this closes the plain-text path without adding verification. Not one of the four stages; it applies at once and refuses any client that does not use TLS, so check the app and any other client first."
  type        = bool
  default     = false
  nullable    = false
}

# Storage configuration
variable "storage" {
  description = "Storage account configuration"
  type = object({
    additional_containers           = optional(map(object({ access_type = optional(string, "private") })), {})
    versioning_enabled              = optional(bool, true)
    blob_delete_retention_days      = optional(number, 30)
    container_delete_retention_days = optional(number, 30)
    lifecycle_policy_enabled        = optional(bool, true)
    lifecycle_cool_tier_days        = optional(number, 30)
    lifecycle_version_delete_days   = optional(number, 90)
    lifecycle_snapshot_delete_days  = optional(number, 90)
    lifecycle_prefix_match          = optional(list(string), ["uploads/"])
  })
  default = {}
}

# Data-plane network rules for Key Vault and Storage.
#
# These are deliberately top-level variables rather than attributes on the
# `key_vault`/`storage` objects: static analysers (Checkov CKV_AZURE_35, and
# Trivy) resolve a plain variable's default but cannot see through an
# `optional()` object attribute, so the secure default would be reported as a
# misconfiguration. `key_vault_name_suffix` already establishes this flat
# convention in this module.

variable "key_vault_public_network_access_enabled" {
  description = "Allow unrestricted public access to the Key Vault data plane. Defaults to false (deny). Terraform is not a trusted Azure service, so its calls to create secrets need either an entry in key_vault_network_acls_ip_rules or this set to true."
  type        = bool
  default     = false
}

variable "key_vault_network_acls_ip_rules" {
  description = "Public IPv4 addresses or CIDRs permitted to reach the Key Vault data plane. Add the deploying principal's egress IP (e.g. the CI runner)."
  type        = list(string)
  default     = []
}

variable "key_vault_network_acls_virtual_network_subnet_ids" {
  description = "Extra subnet IDs permitted to reach the Key Vault data plane. The site's App Service subnet is always included."
  type        = list(string)
  default     = []
}

# Key Vault lifecycle. Both default to null so the environment-aware branch in
# main.tf's kv_config local can fire - a non-null default here would be substituted
# before coalesce ever saw it, making that branch dead code (the bug fixed in #21).
variable "key_vault_purge_protection_enabled" {
  description = "Enable Key Vault purge protection. Defaults by environment when unset: true in production, false in nonprod. WARNING: Azure permits enabling this but never disabling it, so changing it on an existing vault forces a destroy and recreate."
  type        = bool
  default     = null
}

variable "key_vault_soft_delete_retention_days" {
  description = "Days a soft-deleted vault is retained (7-90). Defaults by environment when unset: 90 in production, 7 in nonprod. Azure fixes this at creation, so changing it on an existing vault forces a destroy and recreate."
  type        = number
  default     = null

  validation {
    condition = var.key_vault_soft_delete_retention_days == null ? true : (
      var.key_vault_soft_delete_retention_days >= 7 && var.key_vault_soft_delete_retention_days <= 90 &&
      floor(var.key_vault_soft_delete_retention_days) == var.key_vault_soft_delete_retention_days
    )
    error_message = "key_vault_soft_delete_retention_days must be null or a whole number between 7 and 90."
  }
}

# Media stays on /home by default and the scheduled backup uses the app subnet, so "Deny" is
# viable when no browser reads the blob endpoint. WARNING: if you install a Blob offload plugin
# that points media URLs at the blob endpoint, browsers fetch media from Azure directly and meet
# this firewall: set "Allow" then, unless a CDN custom domain fronts it. See modules/storage/README.md.
variable "storage_network_rules_default_action" {
  description = "Default action for the storage account's network rules. Defaults to Deny, which suits the default setup: media stays on the app's /home storage and the scheduled backup reaches the account over the app subnet. Set to 'Allow' only if browsers read the blob endpoint directly, for example media from a Blob offload plugin you install, rather than through a CDN custom domain."
  type        = string
  default     = "Deny"

  validation {
    condition     = contains(["Allow", "Deny"], var.storage_network_rules_default_action)
    error_message = "Storage network rules default action must be 'Allow' or 'Deny'."
  }
}

variable "storage_network_rules_bypass" {
  description = "Traffic permitted to bypass the storage network rules. Valid values: AzureServices, Logging, Metrics, None."
  type        = set(string)
  default     = ["AzureServices"]
}

variable "storage_network_rules_ip_rules" {
  description = "Extra public IPv4 addresses or CIDRs permitted to reach the storage data plane. Cloudflare's live IPv4 egress ranges are added automatically when cdn_provider = 'cloudflare'. Azure Storage rejects IPv6 CIDRs and /31-/32 prefixes."
  type        = list(string)
  default     = []
}

variable "storage_network_rules_virtual_network_subnet_ids" {
  description = "Extra subnet IDs permitted to reach the storage data plane. The site's App Service subnet is always included."
  type        = list(string)
  default     = []
}

# SCM/Kudu network posture and publishing credentials for the App Service.
#
# Flat top-level variables rather than app_service object attributes, for the same
# reason as the key_vault_/storage_ block above: static analysers resolve a plain
# variable's default but cannot see through an optional() object attribute.
#
# All four default to the azurerm provider's own defaults, so upgrading from
# v3.0.0 without setting them produces no plan diff. None is environment-aware:
# making SCM 'Deny' in production only would lock an operator out of prod, the
# exact site where Kudu access matters most.
#
# WARNING: the SCM endpoint is a separate gate from the main site's IP rules AND
# a separate gate from authentication - both must pass. Setting the default action
# to 'Deny' without a matching allow-list entry costs you the Kudu SSH console,
# which is the only route to a manual `wp core update --major`. See
# modules/app-service/README.md.

variable "app_service_scm_ip_restrictions" {
  description = "Allow-list for the App Service SCM/Kudu endpoint, applied to both the site and its staging slot. Exactly one of ip_address, service_tag or virtual_network_subnet_id must be set per entry. Empty (the default) preserves current provider behaviour."
  type = list(object({
    ip_address                = optional(string)
    service_tag               = optional(string)
    virtual_network_subnet_id = optional(string)
    name                      = optional(string)
    priority                  = optional(number)
    action                    = optional(string, "Allow")
    description               = optional(string)
  }))
  default = []

  validation {
    condition = alltrue([
      for r in var.app_service_scm_ip_restrictions :
      length([for v in [r.ip_address, r.service_tag, r.virtual_network_subnet_id] : v if v != null && v != ""]) == 1
    ])
    error_message = "Each app_service_scm_ip_restrictions entry must set exactly one of ip_address, service_tag, or virtual_network_subnet_id."
  }

  validation {
    condition     = alltrue([for r in var.app_service_scm_ip_restrictions : contains(["Allow", "Deny"], r.action)])
    error_message = "SCM IP restriction action must be 'Allow' or 'Deny'."
  }
}

variable "app_service_scm_ip_restriction_default_action" {
  description = "Default action for SCM/Kudu traffic matching no app_service_scm_ip_restrictions entry. Defaults to 'Allow', matching the azurerm provider default. Set to 'Deny' to close Kudu to everything not allow-listed."
  type        = string
  default     = "Allow"

  validation {
    condition     = contains(["Allow", "Deny"], var.app_service_scm_ip_restriction_default_action)
    error_message = "SCM IP restriction default action must be 'Allow' or 'Deny'."
  }
}

variable "app_service_ftp_publish_basic_authentication_enabled" {
  description = "Enable basic authentication for FTP publishing on the site and its staging slot. Defaults to true, matching the azurerm provider default. FTP is already closed at the transport layer (ftps_state is Disabled)."
  type        = bool
  default     = true
}

variable "app_service_webdeploy_publish_basic_authentication_enabled" {
  description = "Enable basic authentication for WebDeploy/SCM publishing on the site and its staging slot. Defaults to true, matching the azurerm provider default. Disabling this stops FTP/S deployment from working, but does not change the FTP policy itself - ARM models the two as independent resources, so set app_service_ftp_publish_basic_authentication_enabled = false too."
  type        = bool
  default     = true
}

variable "app_service_storage_plugin_app_settings_enabled" {
  description = "Set the MICROSOFT_AZURE_ACCOUNT_NAME, MICROSOFT_AZURE_CONTAINER and MICROSOFT_AZURE_ACCOUNT_KEY app settings on the site and its staging slot. They exist so an operator can install and configure a Blob offload plugin (the Microsoft Azure Storage for WordPress plugin reads them as wp-config.php constants); they are optional. Defaults to true, which keeps the behaviour of every earlier release. The module installs no plugin and the container image does not read them, so without one they are inert and media stays on /home. False removes them, including the storage account key from the app's environment. The storage-key Key Vault secret is unaffected; set storage_key_secret_enabled = false as well to stop writing it."
  type        = bool
  default     = true
  nullable    = false
}

# A flat, top-level switch like the other security-relevant ones. The secret is read only by
# the MICROSOFT_AZURE_ACCOUNT_KEY app setting, which is why turning it off needs
# app_service_storage_plugin_app_settings_enabled = false (checked by a precondition on the
# resource group in main.tf: this module supports Terraform >= 1.6, and a validation that
# reads another variable needs 1.9). Shared-key access on the storage account is not
# changed, and the scheduled backup's SAS comes from the account's connection string, not
# from this secret.
variable "storage_key_secret_enabled" {
  description = "Write the storage account's primary access key to the site's Key Vault as the storage-key secret. Defaults to true, which keeps the behaviour of every earlier release. The only reader in this module is the MICROSOFT_AZURE_ACCOUNT_KEY app setting, so false requires app_service_storage_plugin_app_settings_enabled = false and fails at plan otherwise. On an existing site, false deletes the secret from the vault (a data-plane delete, which a CanNotDelete lock does not block, so no lock change is needed; whether it stays recoverable depends on the vault's purge protection); nothing else changes. The scheduled App Service backup does not use this secret, and the account's shared-key access setting is unchanged."
  type        = bool
  default     = true
  nullable    = false
}

variable "cdn_origin_header_values" {
  description = "Values accepted in the optional CDN origin header. Supply 1 to 8 values when app_service.cdn_origin_header_name is set. Treat them as bearer secrets."
  type        = list(string)
  default     = []
  sensitive   = true
}

variable "app_service_ip_security_audit_logs_enabled" {
  description = "Send AppServiceIPSecAuditLogs to the site's Log Analytics workspace. Off by default."
  type        = bool
  default     = false
  nullable    = false
}

# App Service configuration
variable "app_service" {
  description = "App Service configuration. staging_slot_enabled (default true) creates the staging slot on S* and P* SKUs; false creates none, and on an existing deployment destroys the slot, its Key Vault access policy and any staging_slot_diagnostic_settings entry."
  type = object({
    plan_id                        = optional(string, null)
    use_shared_plan                = optional(bool, false)
    sku_name                       = optional(string, "P1v3")
    always_on                      = optional(bool, true)
    health_check_path              = optional(string)
    worker_count                   = optional(number, 1)
    extra_app_settings             = optional(map(string), {})
    extra_sticky_app_setting_names = optional(list(string), [])
    sticky_connection_string_names = optional(list(string), [])
    staging_app_settings_override  = optional(map(string), {})
    staging_always_on              = optional(bool, false)
    staging_slot_enabled           = optional(bool, true)
    cdn_origin_header_name         = optional(string)
  })
  default = {}

  validation {
    condition     = var.app_service.cdn_origin_header_name == null ? true : contains(["x_azure_fdid", "x_forwarded_host"], var.app_service.cdn_origin_header_name)
    error_message = "app_service.cdn_origin_header_name must be null, \"x_azure_fdid\" or \"x_forwarded_host\"."
  }
}

# Scheduled App Service backup, added in 4.3.0. Off by default. The switch is a flat
# top-level variable, like the other security-relevant switches above. The schedule and
# the SAS lifetimes carry constant optional() defaults in one object, like database and
# monitoring.alerts: none is environment-aware and no static-analysis check reads them.
variable "app_service_backup_enabled" {
  description = "Schedule a custom App Service backup of the production app, never the staging slot, to a private container in the site's storage account. Off by default. The module generates the container SAS itself and rotates it on the cadence app_service_backup sets; the SAS is never an output. Also sets virtual_network_backup_restore_enabled on the app, so the backup travels over the VNet integration and the account can keep storage_network_rules_default_action = \"Deny\". The target container must be declared in storage.additional_containers with access_type \"private\". See the README's Backup & Recovery section: the 10 GB limit, restores, and that the database is not included."
  type        = bool
  default     = false
  nullable    = false
}

variable "app_service_backup" {
  description = "Settings of the scheduled App Service backup that app_service_backup_enabled turns on. container_name (default wp-backups) is the target, which must be a private entry of storage.additional_containers; while retention_period_days is finite, the account's lifecycle policy also expires that container's previous versions and snapshots after the same number of days. frequency_interval and frequency_unit (Day, or Hour with an interval of at least 2: App Service allows one custom backup every 2 hours at most), retention_period_days (0 to 30; 0 keeps backups indefinitely, and App Service accepts nothing above 30), keep_at_least_one_backup and start_time (RFC 3339; null starts the schedule when it is configured) map to the web app's backup block. sas_validity_days and sas_rotation_days shape the container SAS the module generates: it starts 15 minutes before the rotation timestamp, is valid for sas_validity_days from that timestamp, and is re-issued by the first plan after sas_rotation_days, so validity must be at least twice the rotation interval (the defaults are a year and six months)."
  type = object({
    container_name           = optional(string, "wp-backups")
    frequency_interval       = optional(number, 1)
    frequency_unit           = optional(string, "Day")
    retention_period_days    = optional(number, 30)
    keep_at_least_one_backup = optional(bool, true)
    start_time               = optional(string)
    sas_validity_days        = optional(number, 365)
    sas_rotation_days        = optional(number, 180)
  })
  default  = {}
  nullable = false

  # Azure's container naming rules, the same rule the storage module applies to
  # additional_containers keys.
  validation {
    condition     = length(var.app_service_backup.container_name) >= 3 && length(var.app_service_backup.container_name) <= 63 && can(regex("^[a-z0-9]([a-z0-9]|-[a-z0-9])*$", var.app_service_backup.container_name))
    error_message = "app_service_backup.container_name must be a valid container name: 3-63 lowercase letters, digits and hyphens, starting and ending with a letter or digit, with no consecutive hyphens."
  }

  validation {
    condition     = var.app_service_backup.frequency_interval >= 1 && var.app_service_backup.frequency_interval <= 1000 && floor(var.app_service_backup.frequency_interval) == var.app_service_backup.frequency_interval
    error_message = "app_service_backup.frequency_interval must be a whole number from 1 to 1000."
  }

  validation {
    condition     = contains(["Day", "Hour"], var.app_service_backup.frequency_unit)
    error_message = "app_service_backup.frequency_unit must be \"Day\" or \"Hour\"."
  }

  # App Service allows one custom backup every 2 hours at most (12 a day).
  validation {
    condition     = var.app_service_backup.frequency_unit == "Hour" ? var.app_service_backup.frequency_interval >= 2 : true
    error_message = "app_service_backup.frequency_interval must be at least 2 when frequency_unit is \"Hour\": App Service allows one custom backup every 2 hours at most."
  }

  validation {
    condition     = var.app_service_backup.retention_period_days >= 0 && var.app_service_backup.retention_period_days <= 30 && floor(var.app_service_backup.retention_period_days) == var.app_service_backup.retention_period_days
    error_message = "app_service_backup.retention_period_days must be a whole number from 0 to 30 (0 keeps backups indefinitely): App Service custom backups allow no longer retention."
  }

  validation {
    condition     = var.app_service_backup.start_time == null ? true : can(formatdate("YYYY", var.app_service_backup.start_time))
    error_message = "app_service_backup.start_time must be null or an RFC 3339 timestamp such as 2026-11-01T02:00:00Z."
  }

  # The SAS a rotation replaces must stay valid for at least one more interval, so a
  # plan-only run that notices the rotation leaves time for the apply.
  validation {
    condition = (
      var.app_service_backup.sas_rotation_days >= 1 &&
      floor(var.app_service_backup.sas_rotation_days) == var.app_service_backup.sas_rotation_days &&
      floor(var.app_service_backup.sas_validity_days) == var.app_service_backup.sas_validity_days &&
      var.app_service_backup.sas_validity_days >= 2 * var.app_service_backup.sas_rotation_days
    )
    error_message = "app_service_backup: sas_rotation_days must be a whole number of at least 1, and sas_validity_days a whole number at least twice it, so the SAS is replaced long before it expires."
  }
}

# Shared resource group for App Service (required when use_shared_plan = true)
# Azure requires App Service and its Plan to be in the same resource group
variable "shared_resource_group_name" {
  description = "Name of the shared resource group where the shared App Service Plan is located. Required when app_service.use_shared_plan = true."
  type        = string
  default     = null
}

# Shared App Service Plan SKU (required when use_shared_plan = true)
# Used to determine feature availability (e.g., B1 doesn't support deployment slots)
variable "shared_plan_sku" {
  description = "SKU of the shared App Service Plan. Required when app_service.use_shared_plan = true to determine feature availability."
  type        = string
  default     = null
}

# Front Door configuration
variable "front_door" {
  description = "Front Door configuration"
  type = object({
    enabled               = optional(bool, true)
    sku_name              = optional(string, "Premium_AzureFrontDoor")
    waf_mode              = optional(string)
    cache_uploads_minutes = optional(number, 180)
    cache_static_minutes  = optional(number, 180)
  })
  default = {}
}

# CDN Provider configuration
variable "cdn_provider" {
  description = "CDN provider: 'cloudflare' (uses Cloudflare CDN/WAF), 'azure_front_door' (uses Azure Front Door), 'direct' (no CDN)"
  type        = string
  default     = "direct"

  validation {
    condition     = contains(["cloudflare", "azure_front_door", "direct"], var.cdn_provider)
    error_message = "CDN provider must be 'cloudflare', 'azure_front_door', or 'direct'."
  }
}

# Cloudflare configuration (required when cdn_provider = cloudflare)
variable "cloudflare" {
  description = "Cloudflare configuration"
  type = object({
    enabled                        = optional(bool, false)
    domain                         = optional(string, "")
    subdomain                      = optional(string, "")
    proxied                        = optional(bool, true)
    enable_waf                     = optional(bool, false) # Needs Business or higher: the login rate-limit rule matches the request method
    enable_page_rules              = optional(bool, true)  # Free plan: 3 rules (wp-admin bypass, wp-login bypass, wp-content cache)
    enable_cache_rules             = optional(bool, false) # Works on Free: 5 of the 10 cache rules it allows
    enable_zone_setting_overrides  = optional(bool, false) # Some settings can't be modified on Free plan
    enable_wordpress_optimizations = optional(bool, true)
  })
  default = {}
}

# Monitoring configuration
#
# The alert families under monitoring.alerts (mysql, http_5xx_rate, health_check,
# resource_health) were added in v4.1.0 and are all off by default. They are nested
# here, not flat, because none is a security control and none is environment-aware:
# constant optional() defaults are fine. An environment-aware default would need no
# optional() default and a selection in a *_config local instead (see database).
variable "monitoring" {
  description = "Monitoring configuration. alerts.mysql, alerts.http_5xx_rate, alerts.health_check and alerts.resource_health are opt-in alert families (enabled = false by default); enabling any of them needs alert_recipients or extra_action_group_ids. db_failure_threshold is the aborted-connections threshold of the MySQL family. log_analytics_workspace_location is the region of an external log_analytics_workspace_id: set it when that workspace is in another region and http_5xx_rate is enabled, because a log search alert rule must be in its workspace's region. See the README's Alerting section."
  type = object({
    log_analytics_workspace_id       = optional(string, null)
    log_analytics_workspace_location = optional(string) # the external workspace's region; see http_5xx_rate
    retention_days                   = optional(number)
    alerts = optional(object({
      http_5xx_threshold   = optional(number, 10)
      high_cpu_threshold   = optional(number, 80)
      db_failure_threshold = optional(number, 5)
      alert_window_minutes = optional(number, 5)
      mysql = optional(object({
        enabled                         = optional(bool, false)
        severity                        = optional(number, 2)
        cpu_percent_threshold           = optional(number, 80)
        memory_percent_threshold        = optional(number, 90)
        storage_percent_threshold       = optional(number, 85)
        active_connections_threshold    = optional(number)     # null => no active_connections alert (max_connections varies by SKU)
        cpu_credits_remaining_threshold = optional(number, 30) # Burstable (B_) SKUs only
      }), {})
      http_5xx_rate = optional(object({
        enabled              = optional(bool, false)
        severity             = optional(number, 2)
        threshold_percent    = optional(number, 5)
        minimum_requests     = optional(number, 20)
        window_duration      = optional(string, "PT15M")
        evaluation_frequency = optional(string, "PT5M") # PT1M is not offered
      }), {})
      health_check = optional(object({
        enabled     = optional(bool, false)
        severity    = optional(number, 1)
        threshold   = optional(number, 100)
        window_size = optional(string, "PT15M")
      }), {})
      resource_health = optional(object({
        enabled  = optional(bool, false)
        current  = optional(list(string), ["Degraded", "Unavailable"])
        previous = optional(list(string), ["Available", "Unknown"])
        reasons  = optional(list(string), ["PlatformInitiated", "Unknown"])
      }), {})
    }), {})
  })
  default = {}

  validation {
    condition     = var.monitoring.log_analytics_workspace_location == null || var.monitoring.log_analytics_workspace_id != null
    error_message = "monitoring.log_analytics_workspace_location applies only to an external workspace: set log_analytics_workspace_id too, or leave it null."
  }

  # Unused before 4.1.0; it now drives the aborted-connections alert, where a
  # negative threshold would always fire.
  validation {
    condition     = var.monitoring.alerts.db_failure_threshold >= 0
    error_message = "monitoring.alerts.db_failure_threshold must not be negative: it is the aborted-connections count of the MySQL alert family."
  }

  validation {
    condition = alltrue([
      for s in [var.monitoring.alerts.mysql.severity, var.monitoring.alerts.http_5xx_rate.severity, var.monitoring.alerts.health_check.severity] :
      contains([0, 1, 2, 3, 4], s)
    ])
    error_message = "monitoring.alerts: mysql.severity, http_5xx_rate.severity and health_check.severity must be 0-4 (0 is critical)."
  }

  validation {
    condition = alltrue([
      for t in [var.monitoring.alerts.mysql.cpu_percent_threshold, var.monitoring.alerts.mysql.memory_percent_threshold, var.monitoring.alerts.mysql.storage_percent_threshold] :
      t >= 0 && t <= 100
    ]) && var.monitoring.alerts.mysql.cpu_credits_remaining_threshold >= 0
    error_message = "monitoring.alerts.mysql: the percent thresholds must be 0-100, and cpu_credits_remaining_threshold must not be negative."
  }

  validation {
    condition     = var.monitoring.alerts.mysql.active_connections_threshold == null ? true : var.monitoring.alerts.mysql.active_connections_threshold >= 1
    error_message = "monitoring.alerts.mysql.active_connections_threshold must be at least 1, or null for no active-connections alert."
  }

  validation {
    condition     = var.monitoring.alerts.http_5xx_rate.threshold_percent >= 0 && var.monitoring.alerts.http_5xx_rate.threshold_percent < 100 && var.monitoring.alerts.http_5xx_rate.minimum_requests >= 1
    error_message = "monitoring.alerts.http_5xx_rate: threshold_percent must be at least 0 and below 100, and minimum_requests at least 1."
  }

  # The provider's own enums, minus PT1M evaluation: the rule always skips query
  # validation, which conflicts with a one-minute frequency. The window must hold at
  # least one evaluation interval, since the query counts the whole window once.
  validation {
    condition = (
      contains(["PT5M", "PT10M", "PT15M", "PT30M", "PT45M", "PT1H", "PT2H", "PT3H", "PT4H", "PT5H", "PT6H", "P1D"], var.monitoring.alerts.http_5xx_rate.evaluation_frequency) &&
      contains(["PT5M", "PT10M", "PT15M", "PT30M", "PT45M", "PT1H", "PT2H", "PT3H", "PT4H", "PT5H", "PT6H", "P1D", "P2D"], var.monitoring.alerts.http_5xx_rate.window_duration) &&
      lookup({ PT5M = 5, PT10M = 10, PT15M = 15, PT30M = 30, PT45M = 45, PT1H = 60, PT2H = 120, PT3H = 180, PT4H = 240, PT5H = 300, PT6H = 360, P1D = 1440, P2D = 2880 }, var.monitoring.alerts.http_5xx_rate.window_duration, 0) >=
      lookup({ PT5M = 5, PT10M = 10, PT15M = 15, PT30M = 30, PT45M = 45, PT1H = 60, PT2H = 120, PT3H = 180, PT4H = 240, PT5H = 300, PT6H = 360, P1D = 1440 }, var.monitoring.alerts.http_5xx_rate.evaluation_frequency, 100000)
    )
    error_message = "monitoring.alerts.http_5xx_rate: evaluation_frequency must be one of PT5M, PT10M, PT15M, PT30M, PT45M, PT1H-PT6H or P1D; window_duration one of PT5M, PT10M, PT15M, PT30M, PT45M, PT1H-PT6H, P1D or P2D, and at least as long as evaluation_frequency."
  }

  # HealthCheckStatus has no grain below five minutes; the alert evaluates every PT5M.
  validation {
    condition     = contains(["PT5M", "PT15M", "PT30M", "PT1H"], var.monitoring.alerts.health_check.window_size) && var.monitoring.alerts.health_check.threshold >= 0 && var.monitoring.alerts.health_check.threshold <= 100
    error_message = "monitoring.alerts.health_check: window_size must be PT5M, PT15M, PT30M or PT1H, and threshold 0-100."
  }

  validation {
    condition = (
      length(var.monitoring.alerts.resource_health.current) > 0 &&
      length(var.monitoring.alerts.resource_health.previous) > 0 &&
      length(var.monitoring.alerts.resource_health.reasons) > 0 &&
      alltrue([for v in concat(var.monitoring.alerts.resource_health.current, var.monitoring.alerts.resource_health.previous) : contains(["Available", "Degraded", "Unavailable", "Unknown"], v)]) &&
      alltrue([for v in var.monitoring.alerts.resource_health.reasons : contains(["PlatformInitiated", "UserInitiated", "Unknown"], v)])
    )
    error_message = "monitoring.alerts.resource_health: current and previous must be non-empty lists of Available, Degraded, Unavailable or Unknown; reasons a non-empty list of PlatformInitiated, UserInitiated or Unknown."
  }
}

variable "alert_recipients" {
  description = "Email addresses for alert notifications"
  type        = list(string)
  default     = []
}

# Extra alert routing, added in v4.1.0. A list, not a set, so its length stays known
# at plan time even when an entry is not.
variable "extra_action_group_ids" {
  description = "Additional action group resource IDs that every alert in this module notifies, alongside the site action group (which exists only when alert_recipients is non-empty). Use it to attach a platform-level group. Empty (the default) changes nothing. With no alert_recipients, setting it still creates the three baseline alerts (HTTP 5xx, CPU, response time), routed to these groups only."
  type        = list(string)
  default     = []
  nullable    = false

  validation {
    condition     = alltrue([for id in var.extra_action_group_ids : can(regex("(?i)^/subscriptions/[^/]+/resourceGroups/[^/]+/providers/Microsoft\\.Insights/actionGroups/[^/]+$", id))])
    error_message = "Each extra_action_group_ids entry must be an action group resource ID (/subscriptions/.../resourceGroups/.../providers/Microsoft.Insights/actionGroups/...)."
  }

  validation {
    condition     = length(distinct(var.extra_action_group_ids)) == length(var.extra_action_group_ids)
    error_message = "extra_action_group_ids must not contain duplicates."
  }
}

# Diagnostic settings for the Key Vault, the blob service and the staging slot, added
# in v4.1.0. All three are off when empty. They are flat top-level variables, not
# object attributes, because audit logging is security-relevant and static analysers
# cannot see through optional() object attributes. The type follows the Azure Verified
# Modules diagnostic_settings interface (v2), reduced to what azurerm 5.x can express:
# see the README's Diagnostic settings section for the mapping and its deviations.
variable "key_vault_diagnostic_settings" {
  description = "Diagnostic settings for the site's Key Vault, AVM diagnostic_settings shape, one setting per map entry. Empty (the default) creates none. logs = null sends AuditEvent; metrics = null sends AllMetrics. With no destination set, it sends to the site workspace."
  type = map(object({
    name = optional(string, null) # null => diag-<target>-<site_name>-<map key>
    logs = optional(set(object({  # null => the target's default categories
      category       = optional(string, null)
      category_group = optional(string, null)
      enabled        = optional(bool, true) # false entries are dropped
    })))
    metrics = optional(set(object({ # null => the target's default metrics
      category = optional(string, "AllMetrics")
      enabled  = optional(bool, true)
    })))
    log_analytics_destination_type           = optional(string, null) # AVM defaults to "Dedicated"; null leaves Azure's default
    workspace_resource_id                    = optional(string, null) # null, with no other destination => the site workspace
    storage_account_resource_id              = optional(string, null)
    event_hub_authorization_rule_resource_id = optional(string, null)
    event_hub_name                           = optional(string, null)
    marketplace_partner_resource_id          = optional(string, null)
  }))
  default  = {}
  nullable = false

  validation {
    condition = alltrue([for ds in values(var.key_vault_diagnostic_settings) : ds.logs == null ? true : alltrue([
      for l in ds.logs : (l.category == null) != (l.category_group == null)
    ])])
    error_message = "key_vault_diagnostic_settings: each logs entry sets exactly one of category or category_group."
  }

  validation {
    condition     = alltrue([for ds in values(var.key_vault_diagnostic_settings) : ds.log_analytics_destination_type == null ? true : contains(["Dedicated", "AzureDiagnostics"], ds.log_analytics_destination_type)])
    error_message = "key_vault_diagnostic_settings: log_analytics_destination_type must be null, Dedicated or AzureDiagnostics."
  }

  validation {
    condition     = length(var.key_vault_diagnostic_settings) <= 5
    error_message = "key_vault_diagnostic_settings: Azure allows at most 5 diagnostic settings per resource."
  }

  validation {
    condition     = alltrue([for ds in values(var.key_vault_diagnostic_settings) : ds.event_hub_name == null ? true : ds.event_hub_authorization_rule_resource_id != null])
    error_message = "key_vault_diagnostic_settings: event_hub_name needs event_hub_authorization_rule_resource_id; without it the provider drops the name at apply and plans a change on every run."
  }

  validation {
    condition     = length([for ds in values(var.key_vault_diagnostic_settings) : ds if ds.workspace_resource_id == null && ds.storage_account_resource_id == null && ds.event_hub_authorization_rule_resource_id == null && ds.marketplace_partner_resource_id == null]) <= 1
    error_message = "key_vault_diagnostic_settings: at most one entry may fall back to the site workspace; two would send the same categories to the same destination, which Azure rejects at apply."
  }

  validation {
    condition     = alltrue([for ds in values(var.key_vault_diagnostic_settings) : ds.log_analytics_destination_type == null ? true : (ds.workspace_resource_id != null || (ds.storage_account_resource_id == null && ds.event_hub_authorization_rule_resource_id == null && ds.marketplace_partner_resource_id == null))])
    error_message = "key_vault_diagnostic_settings: log_analytics_destination_type needs a Log Analytics destination: set workspace_resource_id, or leave every other destination unset so the site workspace applies."
  }
}

variable "storage_blob_diagnostic_settings" {
  description = "Diagnostic settings for the storage account's blob service, AVM diagnostic_settings shape, one setting per map entry. Empty (the default) creates none. logs = null sends StorageRead, StorageWrite and StorageDelete; metrics = null sends Transaction. AllMetrics is rejected: the API expands it into Capacity and Transaction, which plans a change on every run. With no destination set, it sends to the site workspace."
  type = map(object({
    name = optional(string, null) # null => diag-<target>-<site_name>-<map key>
    logs = optional(set(object({  # null => the target's default categories
      category       = optional(string, null)
      category_group = optional(string, null)
      enabled        = optional(bool, true) # false entries are dropped
    })))
    metrics = optional(set(object({ # null => the target's default metrics
      category = optional(string, "AllMetrics")
      enabled  = optional(bool, true)
    })))
    log_analytics_destination_type           = optional(string, null) # AVM defaults to "Dedicated"; null leaves Azure's default
    workspace_resource_id                    = optional(string, null) # null, with no other destination => the site workspace
    storage_account_resource_id              = optional(string, null)
    event_hub_authorization_rule_resource_id = optional(string, null)
    event_hub_name                           = optional(string, null)
    marketplace_partner_resource_id          = optional(string, null)
  }))
  default  = {}
  nullable = false

  validation {
    condition = alltrue([for ds in values(var.storage_blob_diagnostic_settings) : ds.logs == null ? true : alltrue([
      for l in ds.logs : (l.category == null) != (l.category_group == null)
    ])])
    error_message = "storage_blob_diagnostic_settings: each logs entry sets exactly one of category or category_group."
  }

  validation {
    condition     = alltrue([for ds in values(var.storage_blob_diagnostic_settings) : ds.log_analytics_destination_type == null ? true : contains(["Dedicated", "AzureDiagnostics"], ds.log_analytics_destination_type)])
    error_message = "storage_blob_diagnostic_settings: log_analytics_destination_type must be null, Dedicated or AzureDiagnostics."
  }

  validation {
    condition     = alltrue([for ds in values(var.storage_blob_diagnostic_settings) : ds.metrics == null ? true : !contains([for m in ds.metrics : m.category], "AllMetrics")])
    error_message = "storage_blob_diagnostic_settings: list blob metric categories explicitly (Transaction, Capacity). AllMetrics is expanded by the API and plans a change on every run."
  }

  validation {
    condition     = length(var.storage_blob_diagnostic_settings) <= 5
    error_message = "storage_blob_diagnostic_settings: Azure allows at most 5 diagnostic settings per resource."
  }

  validation {
    condition     = alltrue([for ds in values(var.storage_blob_diagnostic_settings) : ds.event_hub_name == null ? true : ds.event_hub_authorization_rule_resource_id != null])
    error_message = "storage_blob_diagnostic_settings: event_hub_name needs event_hub_authorization_rule_resource_id; without it the provider drops the name at apply and plans a change on every run."
  }

  validation {
    condition     = length([for ds in values(var.storage_blob_diagnostic_settings) : ds if ds.workspace_resource_id == null && ds.storage_account_resource_id == null && ds.event_hub_authorization_rule_resource_id == null && ds.marketplace_partner_resource_id == null]) <= 1
    error_message = "storage_blob_diagnostic_settings: at most one entry may fall back to the site workspace; two would send the same categories to the same destination, which Azure rejects at apply."
  }

  validation {
    condition     = alltrue([for ds in values(var.storage_blob_diagnostic_settings) : ds.log_analytics_destination_type == null ? true : (ds.workspace_resource_id != null || (ds.storage_account_resource_id == null && ds.event_hub_authorization_rule_resource_id == null && ds.marketplace_partner_resource_id == null))])
    error_message = "storage_blob_diagnostic_settings: log_analytics_destination_type needs a Log Analytics destination: set workspace_resource_id, or leave every other destination unset so the site workspace applies."
  }
}

variable "staging_slot_diagnostic_settings" {
  description = "Diagnostic settings for the staging slot, AVM diagnostic_settings shape, one setting per map entry. Empty (the default) creates none. Only S* and P* SKUs have a slot; on any other SKU, or when app_service.staging_slot_enabled is false, this input is ignored, with a warning. logs = null sends the four App Service categories the production app sends, plus AppServiceAuditLogs when app_service_audit_logs_enabled is true; metrics = null sends AllMetrics. With no destination set, it sends to the site workspace."
  type = map(object({
    name = optional(string, null) # null => diag-<target>-<site_name>-<map key>
    logs = optional(set(object({  # null => the target's default categories
      category       = optional(string, null)
      category_group = optional(string, null)
      enabled        = optional(bool, true) # false entries are dropped
    })))
    metrics = optional(set(object({ # null => the target's default metrics
      category = optional(string, "AllMetrics")
      enabled  = optional(bool, true)
    })))
    log_analytics_destination_type           = optional(string, null) # AVM defaults to "Dedicated"; null leaves Azure's default
    workspace_resource_id                    = optional(string, null) # null, with no other destination => the site workspace
    storage_account_resource_id              = optional(string, null)
    event_hub_authorization_rule_resource_id = optional(string, null)
    event_hub_name                           = optional(string, null)
    marketplace_partner_resource_id          = optional(string, null)
  }))
  default  = {}
  nullable = false

  validation {
    condition = alltrue([for ds in values(var.staging_slot_diagnostic_settings) : ds.logs == null ? true : alltrue([
      for l in ds.logs : (l.category == null) != (l.category_group == null)
    ])])
    error_message = "staging_slot_diagnostic_settings: each logs entry sets exactly one of category or category_group."
  }

  validation {
    condition     = alltrue([for ds in values(var.staging_slot_diagnostic_settings) : ds.log_analytics_destination_type == null ? true : contains(["Dedicated", "AzureDiagnostics"], ds.log_analytics_destination_type)])
    error_message = "staging_slot_diagnostic_settings: log_analytics_destination_type must be null, Dedicated or AzureDiagnostics."
  }

  validation {
    condition     = length(var.staging_slot_diagnostic_settings) <= 5
    error_message = "staging_slot_diagnostic_settings: Azure allows at most 5 diagnostic settings per resource."
  }

  validation {
    condition     = alltrue([for ds in values(var.staging_slot_diagnostic_settings) : ds.event_hub_name == null ? true : ds.event_hub_authorization_rule_resource_id != null])
    error_message = "staging_slot_diagnostic_settings: event_hub_name needs event_hub_authorization_rule_resource_id; without it the provider drops the name at apply and plans a change on every run."
  }

  validation {
    condition     = length([for ds in values(var.staging_slot_diagnostic_settings) : ds if ds.workspace_resource_id == null && ds.storage_account_resource_id == null && ds.event_hub_authorization_rule_resource_id == null && ds.marketplace_partner_resource_id == null]) <= 1
    error_message = "staging_slot_diagnostic_settings: at most one entry may fall back to the site workspace; two would send the same categories to the same destination, which Azure rejects at apply."
  }

  validation {
    condition     = alltrue([for ds in values(var.staging_slot_diagnostic_settings) : ds.log_analytics_destination_type == null ? true : (ds.workspace_resource_id != null || (ds.storage_account_resource_id == null && ds.event_hub_authorization_rule_resource_id == null && ds.marketplace_partner_resource_id == null))])
    error_message = "staging_slot_diagnostic_settings: log_analytics_destination_type needs a Log Analytics destination: set workspace_resource_id, or leave every other destination unset so the site workspace applies."
  }
}

# Standard availability tests, added in v4.1.0. Off when empty.
# Every null guard below is a conditional, not ||: Terraform before 1.12 evaluates
# both sides of || and &&, so `x == null || f(x)` still errors on a null x.
variable "availability_tests" {
  description = "Standard availability tests against the site's Application Insights component, one per map entry; each gets one metric alert that fires when failed_location_count or more locations fail. Empty (the default) creates nothing. url defaults to https://<custom_domain><path>, so tests probe the public site through the CDN. Requires alert_recipients or extra_action_group_ids. Each test is billed per execution; see the README before adding locations or raising the frequency."
  type = map(object({
    url                              = optional(string)      # null => "https://<custom_domain><path>"
    path                             = optional(string, "/") # used only when url is null
    http_verb                        = optional(string, "GET")
    headers                          = optional(map(string), {}) # Host and User-Agent are reserved by the service
    expected_status_code             = optional(number, 200)
    content_match                    = optional(string) # the test passes only if this text is found
    content_match_ignore_case        = optional(bool, false)
    ssl_check_enabled                = optional(bool)        # null => true when the URL is https
    ssl_cert_remaining_lifetime      = optional(number)      # days, 1-365; needs an https URL and the SSL check
    frequency                        = optional(number, 300) # seconds: 300, 600 or 900
    timeout                          = optional(number, 30)  # seconds: 30, 60, 90 or 120
    geo_locations                    = optional(list(string), ["emea-ru-msa-edge", "emea-se-sto-edge", "emea-nl-ams-azr", "emea-gb-db3-azr", "emea-fr-pra-edge"])
    failed_location_count            = optional(number) # null => max(1, locations - 2)
    follow_redirects_enabled         = optional(bool, true)
    parse_dependent_requests_enabled = optional(bool, false) # true also fetches media, which a deny-by-default blob endpoint refuses
    retry_enabled                    = optional(bool, true)
    enabled                          = optional(bool, true)
    alert_severity                   = optional(number, 1)
    description                      = optional(string)
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for key in keys(var.availability_tests) : can(regex("^[a-z0-9][a-z0-9-]{0,19}$", key))])
    error_message = "availability_tests keys are used in resource names: 1-20 characters of lowercase letters, digits and hyphens, starting with a letter or digit."
  }

  validation {
    # Bracketed IPv6 hosts have at least two colons, including the unspecified address [::].
    # Require a host after any user information. A port, query or fragment cannot stand in for it.
    condition = alltrue([for t in values(var.availability_tests) : t.url == null ? true : can(regex(
      "(?i)^https?://([^/?#@\\s]*@)?(\\[[0-9a-f]*:[0-9a-f]*:[0-9a-f:.]*(%[a-z0-9._~-]+)?\\]|[^:/?#@\\s\\[\\]]+)(:[^/?#@]*)?([/?#]|$)",
      t.url
    ))])
    error_message = "availability_tests.url must be an absolute http:// or https:// URL."
  }

  validation {
    condition     = alltrue([for t in values(var.availability_tests) : startswith(t.path, "/")])
    error_message = "availability_tests.path must start with /."
  }

  validation {
    condition     = alltrue([for t in values(var.availability_tests) : contains(["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS"], t.http_verb)])
    error_message = "availability_tests.http_verb must be one of GET, POST, PUT, PATCH, DELETE, HEAD or OPTIONS."
  }

  validation {
    condition     = alltrue([for t in values(var.availability_tests) : alltrue([for h in keys(t.headers) : !contains(["host", "user-agent"], lower(h))])])
    error_message = "availability_tests.headers cannot set Host or User-Agent: the service reserves both."
  }

  validation {
    condition     = alltrue([for t in values(var.availability_tests) : t.expected_status_code >= 100 && t.expected_status_code <= 599 && floor(t.expected_status_code) == t.expected_status_code])
    error_message = "availability_tests.expected_status_code must be an HTTP status code between 100 and 599."
  }

  validation {
    condition     = alltrue([for t in values(var.availability_tests) : t.content_match == null ? true : length(t.content_match) > 0])
    error_message = "availability_tests.content_match must be non-empty when set."
  }

  validation {
    condition     = alltrue([for t in values(var.availability_tests) : contains([300, 600, 900], t.frequency)])
    error_message = "availability_tests.frequency must be 300, 600 or 900 seconds."
  }

  validation {
    condition     = alltrue([for t in values(var.availability_tests) : contains([30, 60, 90, 120], t.timeout)])
    error_message = "availability_tests.timeout must be 30, 60, 90 or 120 seconds."
  }

  validation {
    condition = alltrue([for t in values(var.availability_tests) : length(t.geo_locations) >= 1 && length(t.geo_locations) <= 16 && length(distinct(t.geo_locations)) == length(t.geo_locations) && alltrue([for l in t.geo_locations : contains([
      "us-va-ash-azr", "us-il-ch1-azr", "us-tx-sn1-azr", "us-ca-sjc-azr", "us-fl-mia-edge",
      "emea-ru-msa-edge", "emea-se-sto-edge", "emea-nl-ams-azr", "emea-gb-db3-azr", "emea-fr-pra-edge", "emea-ch-zrh-edge",
      "apac-hk-hkn-azr", "apac-sg-sin-azr", "apac-jp-kaw-edge", "emea-au-syd-edge", "latam-br-gru-edge",
    ], l)])])
    error_message = "availability_tests.geo_locations must hold 1-16 distinct location IDs from Microsoft's public list (for example emea-nl-ams-azr or us-va-ash-azr); see the README."
  }

  validation {
    condition = alltrue([for t in values(var.availability_tests) : t.failed_location_count == null ? true : (
      t.failed_location_count >= 1 && t.failed_location_count <= length(t.geo_locations) &&
      floor(t.failed_location_count) == t.failed_location_count
    )])
    error_message = "availability_tests.failed_location_count must be a whole number between 1 and the number of geo_locations."
  }

  # Mirrors the provider's https check, and stops a lifetime from being silently dropped
  # (the provider sends it only with the SSL check on), which would diff on every plan.
  validation {
    condition = alltrue([for t in values(var.availability_tests) : t.ssl_cert_remaining_lifetime == null ? true : (
      t.ssl_cert_remaining_lifetime >= 1 && t.ssl_cert_remaining_lifetime <= 365 &&
      floor(t.ssl_cert_remaining_lifetime) == t.ssl_cert_remaining_lifetime &&
      (t.ssl_check_enabled == null ? true : t.ssl_check_enabled) &&
      (t.url == null ? true : startswith(lower(t.url), "https://"))
    )])
    error_message = "availability_tests.ssl_cert_remaining_lifetime must be a whole number of days between 1 and 365. It requires an HTTPS URL with ssl_check_enabled set to null or true."
  }

  validation {
    condition     = alltrue([for t in values(var.availability_tests) : t.ssl_check_enabled == true ? (t.url == null ? true : startswith(lower(t.url), "https://")) : true])
    error_message = "availability_tests.ssl_check_enabled = true needs an https URL."
  }

  validation {
    condition     = alltrue([for t in values(var.availability_tests) : contains([0, 1, 2, 3, 4], t.alert_severity)])
    error_message = "availability_tests.alert_severity must be 0-4 (0 is critical)."
  }
}

# Networking configuration
variable "networking" {
  description = "Networking configuration"
  type = object({
    vnet_address_space           = optional(string, "10.0.0.0/16")
    app_subnet_cidr              = optional(string, "10.0.0.0/24")
    db_subnet_cidr               = optional(string, "10.0.1.0/24")
    private_endpoint_subnet_cidr = optional(string, "10.0.2.0/24")
  })
  default = {}
}

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}

# Additional Key Vault secrets supplied by the consumer
# Additive pass-through: the module's own secrets are merged last, so a consumer can
# never clobber db-password, appinsights-connection or, unless storage_key_secret_enabled is false, storage-key.
variable "extra_secrets" {
  description = "Additional secrets to store in the site's Key Vault, as secret name => value. Module-owned names (db-password, appinsights-connection, and storage-key unless storage_key_secret_enabled is false) take precedence and cannot be overridden. Keys must be known at plan time."
  type        = map(string)
  sensitive   = true
  default     = {}
}

# App settings rendered as Key Vault references to secrets in this site's vault
# Resolved inside the module because feeding the module's own key_vault output back
# into its input would be a self-referential cycle.
variable "extra_secret_app_settings" {
  description = "Map of App Service app setting name => secret name in the site's Key Vault. Each entry is rendered as @Microsoft.KeyVault(SecretUri=...) and applied to both the production app and the staging slot. Takes precedence over app_service.extra_app_settings on key collision."
  type        = map(string)
  default     = {}
}

# Key Vault name suffix to avoid conflicts with soft-deleted vaults
variable "key_vault_name_suffix" {
  description = "Suffix appended to Key Vault name. Bump this to avoid conflicts with soft-deleted vaults that have purge protection enabled."
  type        = string
  default     = "9"
}

# Resource lock to prevent accidental deletion. Superseded by lock (below) and kept:
# true renders exactly the lock lock = { kind = "CanNotDelete" } renders. Creating a lock
# needs Microsoft.Authorization/locks/* (Owner or User Access Administrator have it;
# Contributor does not).
variable "enable_resource_lock" {
  description = "Put a CanNotDelete lock (site-protection-lock) on the site resource group. Superseded by lock, and kept: true is equivalent to lock = { kind = \"CanNotDelete\" }, so switching plans no change. Do not set both. Needs Microsoft.Authorization/locks/* (Owner or User Access Administrator; Contributor lacks it). See the README's Resource locks section before enabling."
  type        = bool
  default     = false
}

# Resource lock in the Azure Verified Modules lock shape, added in v4.1.0. Flat, not an
# object attribute: it is a security control (see the static-analysis note above).
variable "lock" {
  description = "Resource lock on the site resource group, in the Azure Verified Modules lock shape. null (the default) means no lock unless enable_resource_lock is true; do not set both. Only kind = \"CanNotDelete\" is accepted. name defaults to site-protection-lock and notes to the enable_resource_lock wording, so lock = { kind = \"CanNotDelete\" } plans no change against enable_resource_lock = true. Needs Microsoft.Authorization/locks/* (Owner or User Access Administrator; Contributor lacks it). While it exists, every removal or replacement in the group fails at apply: see the README's Resource locks section."
  type = object({
    kind  = string
    name  = optional(string, null)
    notes = optional(string, null) # in the current AVM lock spec; older AVM modules take only kind and name
  })
  default = null

  # The AVM lock interface also allows ReadOnly. It is not offered: a ReadOnly lock blocks
  # the POST list operations (storage keys, app settings, publishing credentials) that
  # every refresh makes, so the module could no longer plan, or remove the lock.
  validation {
    condition     = var.lock == null ? true : var.lock.kind == "CanNotDelete"
    error_message = "lock.kind must be \"CanNotDelete\". ReadOnly is not offered: it blocks the list operations every refresh needs, after which Terraform can no longer plan or remove the lock."
  }

  validation {
    condition     = var.lock == null ? true : (var.lock.name == null ? true : can(regex("^[A-Za-z0-9_().-]{0,89}[A-Za-z0-9_()-]$", var.lock.name)))
    error_message = "lock.name must be 1-90 characters of letters, digits, periods, underscores, hyphens and parentheses, and cannot end in a period."
  }

  validation {
    condition     = var.lock == null ? true : (var.lock.notes == null ? true : length(var.lock.notes) <= 512)
    error_message = "lock.notes must be at most 512 characters."
  }
}

# Two optional inputs for running a second copy of a site next to the first one. See the
# README's "Running a second copy of a site" section. The length of the names built with the
# discriminator is checked by preconditions in the child modules, not here: a validation that
# reads another variable needs Terraform 1.9, and this module supports >= 1.6.
variable "name_discriminator" {
  description = "Optional 1 to 4 lowercase letters or digits placed directly before the environment suffix in the names of the web app, the MySQL server and the storage account (app-example-shop-b-prod, mysql-example-shop-b-prod, sttrshopbprod), so that a second copy of a site does not collide with the first. Null (the default) keeps the names every earlier release built. No other name changes: the copy needs its own subscription, because the resource group name stays the same, and its own key_vault_name_suffix. For new copies only: setting or changing it on an existing site REPLACES the web app, the MySQL server and the storage account, and their data is lost."
  type        = string
  default     = null

  validation {
    condition     = var.name_discriminator == null || can(regex("^[a-z0-9]{1,4}$", var.name_discriminator))
    error_message = "name_discriminator must be 1 to 4 lowercase letters or digits, with no hyphen, or null for none."
  }
}

variable "custom_hostname_binding_enabled" {
  description = "Bind custom_domain to the web app. Defaults to true, the behaviour of every earlier release. Set false to create the site before its DNS records exist: publish the asuid TXT record with the value of the custom_domain_verification_id output, then set it back to true. While it is false, App Service does not serve requests for custom_domain. No effect when custom_domain ends in .azurewebsites.net, which is never bound."
  type        = bool
  default     = true
  nullable    = false
}

# Audit logs, and the Application Insights local authentication switch. Flat top-level
# variables, like the other security-relevant switches (docs/adr/0004). Every default keeps
# the behaviour of every earlier release.
variable "app_service_audit_logs_enabled" {
  description = "Send AppServiceAuditLogs to the site's Log Analytics workspace. It records logins to the publishing endpoints (FTP and Kudu), not WordPress logins. Also added to every staging_slot_diagnostic_settings entry that leaves logs null; without an entry the slot sends nothing. Off by default."
  type        = bool
  default     = false
  nullable    = false
}

variable "mysql_audit_log_enabled" {
  description = "Set the MySQL audit_log_enabled server parameter to ON, and audit_log_events to mysql_audit_log_events, so the MySqlAuditLogs category of the MySQL diagnostic setting carries rows. Off (the default) leaves both parameters unmanaged; turning it off again resets both to their server defaults. Read the warning on mysql_audit_log_events first: most events record the statement text."
  type        = bool
  default     = false
  nullable    = false
}

variable "mysql_audit_log_events" {
  description = "The events the MySQL server writes to its audit log (the audit_log_events server parameter), applied only while mysql_audit_log_enabled is true. Allowed values: CONNECTION, CONNECTION_V2, DML_SELECT, DML_NONSELECT, DML, DDL, DCL, ADMIN, GENERAL and TABLE_ACCESS. WARNING: every event except CONNECTION and CONNECTION_V2 records the statement text, up to 2,048 characters. DML, DML_SELECT, DML_NONSELECT, GENERAL and TABLE_ACCESS therefore copy password hashes and personal data from the site's queries to the log destination, and a password typed in a CREATE USER or ALTER USER statement may appear under the default events too. Every row written to a Log Analytics workspace is billed. The order is kept as given."
  type        = list(string)
  default     = ["CONNECTION", "DCL", "DDL", "ADMIN"]
  nullable    = false

  validation {
    condition     = length(var.mysql_audit_log_events) > 0 && alltrue([for e in var.mysql_audit_log_events : contains(["CONNECTION", "CONNECTION_V2", "DML_SELECT", "DML_NONSELECT", "DML", "DDL", "DCL", "ADMIN", "GENERAL", "TABLE_ACCESS"], e)])
    error_message = "mysql_audit_log_events must name at least one event, and only CONNECTION, CONNECTION_V2, DML_SELECT, DML_NONSELECT, DML, DDL, DCL, ADMIN, GENERAL or TABLE_ACCESS, in capitals. To log nothing, set mysql_audit_log_enabled = false."
  }

  validation {
    condition     = length(distinct(var.mysql_audit_log_events)) == length(var.mysql_audit_log_events)
    error_message = "mysql_audit_log_events must not contain duplicates."
  }
}

variable "application_insights_local_authentication_enabled" {
  description = "Let the Application Insights component accept telemetry that carries only its instrumentation key or connection string, and data access with API keys. Defaults to true, matching the azurerm provider default. False turns local authentication off, so that only Microsoft Entra authenticated telemetry is accepted: each sender then needs an identity with the Monitoring Metrics Publisher role on the component, which this module does not assign, and an SDK that supports Entra authentication, which the browser JavaScript SDK does not."
  type        = bool
  default     = true
  nullable    = false
}
