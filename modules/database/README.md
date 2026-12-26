# Database Module

Layer 2 Application module for MySQL Flexible Server with VNet integration.

## Overview

This module creates:
- MySQL Flexible Server with delegated subnet (no public access)
- WordPress database with UTF8MB4 charset
- The `require_secure_transport` server parameter, `OFF` by default (set `require_secure_transport = true` to refuse connections without TLS)
- Optional high availability (Zone Redundant)
- Geo-redundant backup support
- Optional slow query log (`slow_query_log_enabled`)
- Optional audit log (`audit_log_enabled`)

## CRITICAL: Production SKU Requirements

**Burstable SKUs (B_Standard_B*) are NOT recommended for production.**

Burstable SKUs use CPU credits that deplete under sustained WordPress load:
- Initial burst capability degrades over time
- Once credits exhaust, performance drops significantly
- Marketing site traffic during campaigns will exhaust credits

**Always use D-series SKUs (GP_Standard_D*) for production:**
- Consistent performance under sustained load
- No credit system limitations
- Recommended minimum: `GP_Standard_D2ds_v4`

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|----------|
| site_name | Site name for resource naming | string | - | yes |
| environment | Environment (nonprod/production) | string | - | yes |
| location | Azure region | string | - | yes |
| resource_group_name | Resource group name | string | - | yes |
| db_subnet_id | Database subnet ID | string | - | yes |
| private_dns_zone_id | MySQL private DNS zone ID | string | - | yes |
| sku_name | MySQL SKU | string | "GP_Standard_D2ds_v4" | no |
| storage_size_gb | Storage size (20-16384) | number | 100 | no |
| backup_retention_days | Backup retention (1-35) | number | 7 | no |
| geo_redundant_backup | Enable geo-redundant backup | bool | false | no |
| high_availability_mode | HA mode (Disabled/SameZone/ZoneRedundant) | string | "Disabled" | no |
| admin_username | MySQL admin username | string | "wpadmin" | no |
| admin_password | MySQL admin password | string | - | yes |
| tags | Resource tags | map(string) | {} | no |
| slow_query_log_enabled | Set slow_query_log = ON and long_query_time | bool | false | no |
| long_query_time | Slow-query threshold in seconds (0-31536000) | number | 2 | no |
| audit_log_enabled | Set audit_log_enabled = ON and audit_log_events | bool | false | no |
| audit_log_events | Events in the audit log; see [Audit log](#audit-log) | list(string) | ["CONNECTION", "DCL", "DDL", "ADMIN"] | no |

## Outputs

| Name | Description |
|------|-------------|
| server_id | MySQL server ID |
| server_name | MySQL server name |
| server_fqdn | MySQL server FQDN |
| database_name | WordPress database name |
| audit_log_events | Events the audit log records; null while it is off |

## Usage

```hcl
module "database" {
  source = "github.com/agenticcodingops/azure-wordpress//modules/database?ref=v5.0.0"

  project_name        = "example"
  site_name           = "examplewp01"
  environment         = "production"
  location            = "East US"
  resource_group_name = azurerm_resource_group.main.name

  db_subnet_id        = module.networking.db_subnet_id
  private_dns_zone_id = module.dns_zones.mysql_dns_zone_id

  sku_name               = "GP_Standard_D2ds_v4"  # D-series for production!
  storage_size_gb        = 100
  backup_retention_days  = 30
  geo_redundant_backup   = true
  high_availability_mode = "ZoneRedundant"

  admin_username = "wpadmin"
  admin_password = random_password.db.result

  # MySQL 8.4 for a new server: 8.0 leaves standard support on 2027-01-31. On an existing 8.0
  # server this plans an in-place upgrade that cannot be undone.
  mysql_version = "8.4"

  tags = local.tags
}
```

> **MySQL version:** `mysql_version = "8.4"` is for a **new** server. On an existing 8.0 server it plans an
> in-place upgrade that cannot be undone. Read the [MySQL major-version upgrade runbook](../../docs/operations/mysql-major-version-upgrade.md) first.

## Validation Rules

The module enforces these validations at plan time:

| Variable | Rule | Error Message |
|----------|------|---------------|
| `site_name` | `^[a-z0-9-]+$` | Site name must contain only lowercase letters, numbers, and hyphens |
| `name_discriminator` | null, or `^[a-z0-9]{1,4}$` | name_discriminator must be 1 to 4 lowercase letters or digits, with no hyphen, or null for none |
| server name, when `name_discriminator` is set | at most 63 characters (precondition on the server) | The MySQL server name has N characters, M over Azure's limit of 63 |
| `environment` | `nonprod` or `production` | Environment must be 'nonprod' or 'production' |
| `sku_name` | `^(B_Standard_B\|GP_Standard_D\|MO_Standard_E)` | SKU must be Burstable, General Purpose, or Memory Optimized |
| `storage_size_gb` | 20-16384 | Storage size must be between 20 and 16384 GB |
| `storage_iops` | 360-20000 | Storage IOPS must be between 360 and 20000 |
| `backup_retention_days` | 1-35 | Backup retention must be between 1 and 35 days |
| `high_availability_mode` | `Disabled`, `SameZone`, `ZoneRedundant` | HA mode must be one of the valid values |
| `audit_log_events` | at least one, no duplicates, only the events in [Audit log](#audit-log), in capitals | audit_log_events must name at least one event / must not contain duplicates |
| `admin_username` | Not reserved name | Admin username cannot be admin, administrator, root, sa, guest |
| `admin_password` | Length >= 8 | Admin password must be at least 8 characters |

**Production D-series Enforcement**: When `enforce_production_sku = true` (default), production environments reject Burstable SKUs.

## Slow query log

Off by default. `slow_query_log_enabled = true` manages two server parameters: `slow_query_log = ON` and
`long_query_time` (default 2 seconds; the server's own default is 10). Both are dynamic, so the server does
not restart, but a new `long_query_time` applies to new connections only.

- The rows go to whatever diagnostic setting ships the `MySqlSlowLogs` category. The `wordpress-site`
  composition has always enabled that category, so they land in its workspace, in `AzureDiagnostics` with
  `Category == "MySqlSlowLogs"`. Ingestion is billed.
- Setting it back to `false` deletes both configuration resources, which resets each parameter to its server
  default (`OFF`, 10 seconds). A value set outside Terraform before you opted in is not restored.
- The accepted `long_query_time` range is MySQL's (0-31536000). Azure's own `allowedValues` for the
  parameter, and whether it reads back `"2"` unchanged, are not yet confirmed; check a nonprod plan after the
  first apply.

## Audit log

Off by default. `audit_log_enabled = true` manages two server parameters: `audit_log_events` (from the input of the
same name) and `audit_log_enabled = ON`. The events are set before the log is turned on. The input needs a module
release after v5.0.0.

| Event | What it records ([Microsoft](https://learn.microsoft.com/azure/mysql/flexible-server/concepts-audit-logs)) | Statement text |
|---|---|---|
| `CONNECTION` (default) | Connection initiation and termination: user, client IP address, database | No |
| `CONNECTION_V2` | The same, with the error code of a successful or unsuccessful attempt | No |
| `DCL` (default) | Queries like `GRANT PERMISSION` | Yes |
| `DDL` (default) | Queries like `DROP DATABASE` | Yes |
| `ADMIN` (default) | Queries like `SHOW STATUS` | Yes |
| `DML_SELECT`, `DML_NONSELECT`, `DML` | `SELECT` queries; `INSERT`, `DELETE` and `UPDATE` queries; both | Yes |
| `GENERAL` | Everything in `DML`, `DDL`, `DCL` and `ADMIN` | Yes |
| `TABLE_ACCESS` | Each table read, insert, update and delete | Yes |

**Before you turn it on:**

- **The log can hold secrets and personal data.** Every event except the two connection events writes the full
  statement, cut at 2,048 characters. `DML`, `DML_SELECT`, `DML_NONSELECT`, `GENERAL` and `TABLE_ACCESS` therefore copy
  what WordPress reads and writes, password hashes and personal data included. The default events leave the site's own
  queries out, but they do record account statements. Microsoft warns that a plaintext password in a query might appear
  in the audit log, and does not say that `CREATE USER` or `ALTER USER` is redacted, so treat a password typed there as
  exposed to everyone who can read the workspace.
- **Every row is billed** on ingestion, and Microsoft recommends logging only the events you need, to protect the
  server's performance. The `DML` events and `TABLE_ACCESS` log a row or more for every query of every page view.
- **A failed login needs `CONNECTION_V2`.** Microsoft documents the error code of an attempt for that event only.

**How it behaves:**

- The rows go to whatever diagnostic setting ships the `MySqlAuditLogs` category. The `wordpress-site` composition has
  always enabled that category, so they land in its workspace, in `AzureDiagnostics` with
  `Category == "MySqlAuditLogs"`. Microsoft says that it can take up to 10 minutes for them to appear.
- **No restart.** Both parameters are dynamic: Microsoft's [REST API example](https://github.com/Azure/azure-rest-api-specs/blob/main/specification/mysql/resource-manager/Microsoft.DBforMySQL/FlexibleServers/stable/2023-12-30/examples/ConfigurationsListByServer.json) lists both with
  `isDynamicConfig` true.
- Setting `audit_log_enabled` back to `false` deletes both configuration resources, which resets each parameter to its
  server default (`OFF`, and `CONNECTION` in the same API example). A value set outside Terraform before you opted in is
  not restored.
- The module does not manage `audit_log_include_users` or `audit_log_exclude_users`, so a value you set yourself stays.

**Not verified:**

- Whether auditing works on the Burstable tier. Microsoft's audit log and
  [service tier](https://learn.microsoft.com/azure/mysql/flexible-server/concepts-service-tiers-storage) pages name no
  tier restriction, and do not say that it is supported either.
- Whether Azure returns `audit_log_events` in the order it was given. The module keeps your order. If a plan after the
  first apply shows a change, list the events in the order that Azure returns.

## Security

- VNet integration (no public access)
- Connections without TLS are accepted by default. Set `require_secure_transport = true` to refuse them
  (`mysql_require_secure_transport` in the `wordpress-site` composition)
- The module does not set the server's `tls_version` parameter
- Private DNS zone for name resolution

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.6.0 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | ~> 5.6 |
| <a name="requirement_null"></a> [null](#requirement\_null) | >= 3.2.0, < 4.0 |
| <a name="requirement_time"></a> [time](#requirement\_time) | >= 0.9.0, < 1.0 |

## Providers

| Name | Version |
|------|---------|
| <a name="provider_azurerm"></a> [azurerm](#provider\_azurerm) | ~> 5.6 |
| <a name="provider_null"></a> [null](#provider\_null) | >= 3.2.0, < 4.0 |
| <a name="provider_time"></a> [time](#provider\_time) | >= 0.9.0, < 1.0 |

## Modules

No modules.

## Resources

| Name | Type |
|------|------|
| [azurerm_mysql_flexible_database.wordpress](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/mysql_flexible_database) | resource |
| [azurerm_mysql_flexible_server.main](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/mysql_flexible_server) | resource |
| [azurerm_mysql_flexible_server_active_directory_administrator.main](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/mysql_flexible_server_active_directory_administrator) | resource |
| [azurerm_mysql_flexible_server_configuration.audit_log_enabled](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/mysql_flexible_server_configuration) | resource |
| [azurerm_mysql_flexible_server_configuration.audit_log_events](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/mysql_flexible_server_configuration) | resource |
| [azurerm_mysql_flexible_server_configuration.long_query_time](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/mysql_flexible_server_configuration) | resource |
| [azurerm_mysql_flexible_server_configuration.require_secure_transport](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/mysql_flexible_server_configuration) | resource |
| [azurerm_mysql_flexible_server_configuration.slow_query_log](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/mysql_flexible_server_configuration) | resource |
| [null_resource.validate_production_sku](https://registry.terraform.io/providers/hashicorp/null/latest/docs/resources/resource) | resource |
| [time_sleep.entra_admin_identity](https://registry.terraform.io/providers/hashicorp/time/latest/docs/resources/sleep) | resource |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_admin_password"></a> [admin\_password](#input\_admin\_password) | MySQL admin password (store in Key Vault) | `string` | n/a | yes |
| <a name="input_admin_username"></a> [admin\_username](#input\_admin\_username) | MySQL admin username | `string` | `"wpadmin"` | no |
| <a name="input_audit_log_enabled"></a> [audit\_log\_enabled](#input\_audit\_log\_enabled) | Set the audit\_log\_enabled server parameter to ON, and audit\_log\_events with it, so the MySqlAuditLogs diagnostic category carries rows. Off (the default) leaves both parameters unmanaged. Turning it off again deletes the two configuration resources, which resets both parameters to their server defaults. | `bool` | `false` | no |
| <a name="input_audit_log_events"></a> [audit\_log\_events](#input\_audit\_log\_events) | The events the MySQL server writes to its audit log (the audit\_log\_events server parameter), applied only while audit\_log\_enabled is true. Allowed values: CONNECTION, CONNECTION\_V2, DML\_SELECT, DML\_NONSELECT, DML, DDL, DCL, ADMIN, GENERAL and TABLE\_ACCESS. WARNING: every event except CONNECTION and CONNECTION\_V2 records the statement text, up to 2,048 characters. DML, DML\_SELECT, DML\_NONSELECT, GENERAL and TABLE\_ACCESS therefore copy password hashes and personal data from the site's queries to the log destination, and a password typed in a CREATE USER or ALTER USER statement may appear under the default events too. Every row written to a Log Analytics workspace is billed. The order is kept as given. | `list(string)` | <pre>[<br/>  "CONNECTION",<br/>  "DCL",<br/>  "DDL",<br/>  "ADMIN"<br/>]</pre> | no |
| <a name="input_backup_retention_days"></a> [backup\_retention\_days](#input\_backup\_retention\_days) | Backup retention in days (1-35) | `number` | `7` | no |
| <a name="input_db_subnet_id"></a> [db\_subnet\_id](#input\_db\_subnet\_id) | ID of the database subnet (from networking module) | `string` | n/a | yes |
| <a name="input_enforce_production_sku"></a> [enforce\_production\_sku](#input\_enforce\_production\_sku) | Enforce D-series SKU for production (fails if Burstable in prod) | `bool` | `true` | no |
| <a name="input_entra_admin"></a> [entra\_admin](#input\_entra\_admin) | The server's Microsoft Entra administrator: login (the MySQL user name, at most 32 characters), object\_id and tenant\_id. Used only while entra\_admin\_enabled is true. object\_id is passed to the provider exactly as given; the module does not translate it. The azurerm documentation names the identity's client ID for a managed identity, while the design rehearsal on a real server set the administrator by the identity's principal (object) ID and it worked, so confirm on the first apply on a non-production server and use the value that proves out for you. | <pre>object({<br/>    login     = string<br/>    object_id = string<br/>    tenant_id = string<br/>  })</pre> | `null` | no |
| <a name="input_entra_admin_enabled"></a> [entra\_admin\_enabled](#input\_entra\_admin\_enabled) | Attach entra\_server\_identity to the server and set entra\_admin as its Microsoft Entra administrator. Off by default. Both are in-place changes in azurerm 5.x; neither replaces the server. Requires entra\_server\_identity and entra\_admin. | `bool` | `false` | no |
| <a name="input_entra_admin_wait_seconds"></a> [entra\_admin\_wait\_seconds](#input\_entra\_admin\_wait\_seconds) | Seconds to wait after the server and its identity exist and before the Entra administrator is created, because a freshly attached identity can still be propagating and the API then fails transiently. Used only while entra\_admin\_enabled is true; 0 skips the wait. The pause happens when the sleep is first created and again whenever entra\_server\_identity.id changes. | `number` | `30` | no |
| <a name="input_entra_server_identity"></a> [entra\_server\_identity](#input\_entra\_server\_identity) | The user-assigned identity the server uses to validate Microsoft Entra tokens: its resource ID, client ID and principal ID. Used only while entra\_admin\_enabled is true, and only its id is read. With Layout A it needs the Microsoft Graph permissions User.Read.All, GroupMember.Read.All and Application.Read.All, granted by the caller; with Layout B (the administrator is the app's own identity) it needs none. | <pre>object({<br/>    id           = string<br/>    client_id    = string<br/>    principal_id = string<br/>  })</pre> | `null` | no |
| <a name="input_environment"></a> [environment](#input\_environment) | Environment name (nonprod or production) | `string` | n/a | yes |
| <a name="input_geo_redundant_backup"></a> [geo\_redundant\_backup](#input\_geo\_redundant\_backup) | Enable geo-redundant backup (recommended for production). FORCES REPLACEMENT: azurerm can only set this at creation, so changing it on an existing server destroys and recreates it. Choose at creation time. | `bool` | `false` | no |
| <a name="input_high_availability_mode"></a> [high\_availability\_mode](#input\_high\_availability\_mode) | High availability mode: Disabled, SameZone, or ZoneRedundant | `string` | `"Disabled"` | no |
| <a name="input_location"></a> [location](#input\_location) | Azure region for resources | `string` | n/a | yes |
| <a name="input_long_query_time"></a> [long\_query\_time](#input\_long\_query\_time) | Seconds a statement must run to be logged as slow (the long\_query\_time server parameter). Applied only when slow\_query\_log\_enabled is true. Defaults to 2, a WordPress-oriented value; the server's own default is 10. Fractions are allowed; 0 logs every statement. A change applies to new connections only. | `number` | `2` | no |
| <a name="input_mysql_version"></a> [mysql\_version](#input\_mysql\_version) | MySQL Flexible Server version. The default, 8.0.21, is the version every existing server was created with, so leaving it unset changes nothing. Changing it on an existing server is an in-place, irreversible major-version upgrade with every azurerm version this module accepts. Rehearse it on a restored copy and take an on-demand backup first, following Microsoft's major version upgrade guide (https://learn.microsoft.com/azure/mysql/flexible-server/how-to-upgrade). On a Burstable SKU, move the server to a General Purpose SKU first (measured once with azurerm 5.14.0: one apply can change the SKU and the version together): see docs/operations/mysql-major-version-upgrade.md. This input only enables the change. | `string` | `"8.0.21"` | no |
| <a name="input_name_discriminator"></a> [name\_discriminator](#input\_name\_discriminator) | Optional 1 to 4 lowercase letters or digits placed directly before the environment suffix in the MySQL server name, so that a second copy of a site gets its own globally unique name. Null (the default) keeps the name every earlier release built. For new copies only: setting or changing it on an existing server replaces the server, and its data is lost. | `string` | `null` | no |
| <a name="input_private_dns_zone_id"></a> [private\_dns\_zone\_id](#input\_private\_dns\_zone\_id) | ID of the MySQL private DNS zone (from dns-zones module) | `string` | n/a | yes |
| <a name="input_project_name"></a> [project\_name](#input\_project\_name) | Project name used in resource naming (lowercase, 2-24 chars) | `string` | n/a | yes |
| <a name="input_require_secure_transport"></a> [require\_secure\_transport](#input\_require\_secure\_transport) | Set the require\_secure\_transport server parameter to ON, so the server refuses connections made without TLS, token logins included. The default, false, keeps the OFF every earlier release set. Changing it applies at once and refuses any client that does not use TLS. | `bool` | `false` | no |
| <a name="input_resource_group_name"></a> [resource\_group\_name](#input\_resource\_group\_name) | Name of the resource group | `string` | n/a | yes |
| <a name="input_site_name"></a> [site\_name](#input\_site\_name) | Site name used for resource naming (lowercase, hyphens only) | `string` | n/a | yes |
| <a name="input_sku_name"></a> [sku\_name](#input\_sku\_name) | MySQL SKU name. Use GP\_Standard\_D2ds\_v4 or higher for production (D-series REQUIRED). | `string` | `"GP_Standard_D2ds_v4"` | no |
| <a name="input_slow_query_log_enabled"></a> [slow\_query\_log\_enabled](#input\_slow\_query\_log\_enabled) | Set the slow\_query\_log server parameter to ON, and long\_query\_time with it, so the MySqlSlowLogs diagnostic category carries rows. Off (the default) leaves both parameters unmanaged. Turning it off again deletes the two configuration resources, which resets both parameters to their server defaults (OFF and 10 seconds). | `bool` | `false` | no |
| <a name="input_storage_auto_grow_enabled"></a> [storage\_auto\_grow\_enabled](#input\_storage\_auto\_grow\_enabled) | Enable auto-grow for MySQL storage when capacity is low | `bool` | `true` | no |
| <a name="input_storage_iops"></a> [storage\_iops](#input\_storage\_iops) | Storage IOPS (360-20000) | `number` | `700` | no |
| <a name="input_storage_size_gb"></a> [storage\_size\_gb](#input\_storage\_size\_gb) | Storage size in GB (20-16384) | `number` | `100` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags to apply to all resources | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_admin_username"></a> [admin\_username](#output\_admin\_username) | MySQL admin username |
| <a name="output_audit_log_events"></a> [audit\_log\_events](#output\_audit\_log\_events) | The events the server's audit log records, as a comma-separated string. Null while audit\_log\_enabled is false. |
| <a name="output_database_name"></a> [database\_name](#output\_database\_name) | Name of the WordPress database |
| <a name="output_server_fqdn"></a> [server\_fqdn](#output\_server\_fqdn) | FQDN of the MySQL Flexible Server |
| <a name="output_server_id"></a> [server\_id](#output\_server\_id) | ID of the MySQL Flexible Server |
| <a name="output_server_name"></a> [server\_name](#output\_server\_name) | Name of the MySQL Flexible Server |
<!-- END_TF_DOCS -->
