# Storage Module

Layer 2 Application module for the site's Storage Account: a private uploads container, the
target of the optional scheduled App Service backup, and any additional private containers. Media stays on the
app's `/home` storage by default; this module installs no WordPress plugin.

## Overview

This module creates:
- Storage Account with blob versioning
- Container for WordPress uploads (wp-uploads)
- CORS rules for media access

## IMPORTANT: No Azure Files Mount

This module creates the storage account the site's backups and any optional Blob offload plugin use.
**DO NOT use Azure Files mounts** for `/var/www/html` - this causes:
- 2-3 second page load latency
- Poor IOPS for PHP file operations
- Timeout issues with WordPress admin

Instead, we use:
- Immutable container (WordPress baked into image)
- Media on the app's persistent `/home` storage. The composition module can back it up on a schedule to a
  private container in this account (`app_service_backup_enabled`, off by default)
- Optionally, a Blob offload plugin that you install and configure yourself

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|----------|
| site_name | Site name for resource naming | string | - | yes |
| environment | Environment (nonprod/production) | string | - | yes |
| location | Azure region | string | - | yes |
| resource_group_name | Resource group name | string | - | yes |
| account_tier | Storage tier (Standard/Premium) | string | "Standard" | no |
| account_replication_type | Replication type | string | "LRS" | no |
| container_name | Blob container name | string | "wp-uploads" | no |
| tags | Resource tags | map(string) | {} | no |

## Outputs

| Name | Description |
|------|-------------|
| account_id | Storage Account ID |
| account_name | Storage Account name |
| primary_blob_endpoint | Blob endpoint URL |
| container_name | Container name |
| primary_access_key | Access key (sensitive) |

## Usage

```hcl
module "storage" {
  source = "github.com/agenticcodingops/azure-wordpress//modules/storage?ref=v5.0.0"

  project_name        = "example"
  site_name           = "examplewp01"
  environment         = "nonprod"
  location            = "East US"
  resource_group_name = azurerm_resource_group.main.name

  tags = local.tags
}
```

## WordPress Configuration

Nothing here is required for the default setup: media stays on `/home`. If you install a Blob offload
plugin yourself, for example Microsoft Azure Storage for WordPress, configure it with:
- Account Name: `module.storage.account_name`
- Container: `module.storage.container_name`
- Access Key: Store in Key Vault (the composition module writes it as the `storage-key` secret unless
  `storage_key_secret_enabled = false`)

## Network Rules

The account **denies data-plane access by default** (`network_rules.default_action = "Deny"`,
satisfying AZU-0012 / CKV_AZURE_36). `bypass = ["AzureServices"]` is retained.

Container management is unaffected — `azurerm_storage_container` uses the ARM control
plane, which network rules do not gate — so Terraform applies cleanly either way.

**What Deny breaks: browsers that read the blob endpoint.** By default no browser does: media stays
on the app's `/home` storage and the optional scheduled App Service backup reaches the account over the app
subnet, so `Deny` is viable. If you install a Blob offload plugin that rewrites media URLs to the
account's own endpoint (`https://<account>.blob.core.windows.net/...`), browsers fetch media **directly
from Azure, not through your CDN**, from arbitrary end-user IPs that cannot be allow-listed, and meet the
firewall.

The firewall is only one of two gates on that read. `Allow` removes the firewall gate, but it does not make
media load. This module sets `allow_nested_items_to_be_public = false` (`main.tf:28`) and creates the uploads
container as `private` (`main.tf:91`); neither is an input. Azure then rejects every anonymous read, so an
anonymous browser cannot read a blob from the endpoint even with the firewall open. Only an authorised request
succeeds: one that carries a SAS token, one signed with the account key, or one authorised through Microsoft Entra
ID. A browser should use a SAS URL; the account key stays on the server. See
[Security model: Key Vault and Storage deny public access by default](../../docs/security-model.md#key-vault-and-storage-deny-public-access-by-default)
and [Architecture: Media](../../docs/architecture.md#media).

Choose the firewall setting for the traffic you actually have:

| Situation | Setting |
|---|---|
| Uploads and server-side reads only (the site's App Service subnet) | Keep `Deny`. The subnet is allow-listed by the composition module |
| Browsers must reach the blob endpoint | `network_rules_default_action = "Allow"` removes the firewall gate only. Browsers still need a SAS-signed URL; unsigned URLs fail on the second gate above |
| A CDN custom domain in front of the blob endpoint | Keep `Deny`; allow-list the CDN's egress ranges via `network_rules_ip_rules`. The CDN must itself authenticate to the account, otherwise its origin requests are anonymous and rejected |
| VNet-only access | Keep `Deny`; add subnets that carry the `Microsoft.Storage` service endpoint via `network_rules_virtual_network_subnet_ids`. This module creates no private endpoint |

The `wordpress-site` composition module always allow-lists the site's App Service subnet
(it carries the `Microsoft.Storage` service endpoint), and when `cdn_provider = "cloudflare"`
it also allow-lists Cloudflare's live IPv4 egress ranges (useful only if you put the blob endpoint behind a
Cloudflare custom domain, which this module does not create), fetched at apply time via
`data.cloudflare_ip_ranges` — the programmatic approach Cloudflare
[recommends](https://developers.cloudflare.com/fundamentals/concepts/cloudflare-ip-addresses/)
over hardcoding, since the ranges change occasionally.

> **IPv4 only.** Azure Storage IP rules reject IPv6 CIDRs, so Cloudflare's IPv6 egress
> ranges cannot be expressed here. Azure also rejects `/31` and `/32` prefixes — pass a
> bare IP address instead.

## Backup container lifecycle

`backup_container_lifecycle = { container_name, retention_days }` (default `null`) adds a second rule,
`backup-version-cleanup`, to the lifecycle management policy, scoped to that one container: previous versions
and snapshots are deleted `retention_days` after they were created, base blobs are untouched. The
`wordpress-site` composition sets it for the App Service backup container while the backup's retention is
finite, because with versioning on, a backup App Service deletes at the end of its retention would otherwise
survive as a previous version for ever. The uploads rule is unchanged, and the policy exists while this rule is
set even with `lifecycle_policy_enabled = false`. Container names, here and in `additional_containers`, must
follow Azure's rules: 3-63 lowercase letters, digits and hyphens, starting and ending with a letter or digit,
with no consecutive hyphens.

## Validation Rules

The module enforces these validations at plan time:

| Variable | Rule | Error Message |
|----------|------|---------------|
| `site_name` | `^[a-z0-9-]+$` | Site name must contain only lowercase letters, numbers, and hyphens |
| `name_discriminator` | null, or `^[a-z0-9]{1,4}$` | name_discriminator must be 1 to 4 lowercase letters or digits, with no hyphen, or null for none |
| `environment` | `nonprod` or `production` | Environment must be 'nonprod' or 'production' |
| `account_tier` | `Standard` or `Premium` | Account tier must be 'Standard' or 'Premium' |
| `account_replication_type` | `LRS`, `GRS`, `RAGRS`, `ZRS`, `GZRS`, `RAGZRS` | Invalid replication type |
| `container_name` | `^[a-z0-9-]+$` | Container name must contain only lowercase letters, numbers, and hyphens |

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.6.0 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | ~> 5.6 |

## Providers

| Name | Version |
|------|---------|
| <a name="provider_azurerm"></a> [azurerm](#provider\_azurerm) | ~> 5.6 |

## Modules

No modules.

## Resources

| Name | Type |
|------|------|
| [azurerm_storage_account.main](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/storage_account) | resource |
| [azurerm_storage_container.additional](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/storage_container) | resource |
| [azurerm_storage_container.uploads](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/storage_container) | resource |
| [azurerm_storage_management_policy.lifecycle](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/storage_management_policy) | resource |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_account_replication_type"></a> [account\_replication\_type](#input\_account\_replication\_type) | Storage account replication type | `string` | `"LRS"` | no |
| <a name="input_account_tier"></a> [account\_tier](#input\_account\_tier) | Storage account tier (Standard or Premium) | `string` | `"Standard"` | no |
| <a name="input_additional_containers"></a> [additional\_containers](#input\_additional\_containers) | Map of additional blob containers to create (e.g., wp-backups for UpdraftPlus) | <pre>map(object({<br/>    access_type = optional(string, "private")<br/>  }))</pre> | `{}` | no |
| <a name="input_backup_container_lifecycle"></a> [backup\_container\_lifecycle](#input\_backup\_container\_lifecycle) | Expire previous versions and snapshots in one container after retention\_days, as a second rule of the lifecycle management policy; null (the default) adds no rule. Meant for the container that receives App Service backups: the policy's uploads rule is unchanged, and the policy exists whenever this is set, even with lifecycle\_policy\_enabled = false. | <pre>object({<br/>    container_name = string<br/>    retention_days = number<br/>  })</pre> | `null` | no |
| <a name="input_blob_delete_retention_days"></a> [blob\_delete\_retention\_days](#input\_blob\_delete\_retention\_days) | Number of days to retain soft-deleted blobs (1-365) | `number` | `30` | no |
| <a name="input_container_delete_retention_days"></a> [container\_delete\_retention\_days](#input\_container\_delete\_retention\_days) | Number of days to retain soft-deleted containers (1-365) | `number` | `30` | no |
| <a name="input_container_name"></a> [container\_name](#input\_container\_name) | Name of the blob container for WordPress uploads | `string` | `"wp-uploads"` | no |
| <a name="input_environment"></a> [environment](#input\_environment) | Environment name (nonprod or production) | `string` | n/a | yes |
| <a name="input_lifecycle_cool_tier_days"></a> [lifecycle\_cool\_tier\_days](#input\_lifecycle\_cool\_tier\_days) | Days since last access before moving base blobs to Cool tier | `number` | `30` | no |
| <a name="input_lifecycle_policy_enabled"></a> [lifecycle\_policy\_enabled](#input\_lifecycle\_policy\_enabled) | Enable lifecycle management policy for blob tiering and version cleanup | `bool` | `true` | no |
| <a name="input_lifecycle_prefix_match"></a> [lifecycle\_prefix\_match](#input\_lifecycle\_prefix\_match) | List of blob prefixes to scope the lifecycle management policy | `list(string)` | <pre>[<br/>  "uploads/"<br/>]</pre> | no |
| <a name="input_lifecycle_snapshot_delete_days"></a> [lifecycle\_snapshot\_delete\_days](#input\_lifecycle\_snapshot\_delete\_days) | Days since creation before deleting old snapshots | `number` | `90` | no |
| <a name="input_lifecycle_version_delete_days"></a> [lifecycle\_version\_delete\_days](#input\_lifecycle\_version\_delete\_days) | Days since creation before deleting old blob versions | `number` | `90` | no |
| <a name="input_location"></a> [location](#input\_location) | Azure region for resources | `string` | n/a | yes |
| <a name="input_name_discriminator"></a> [name\_discriminator](#input\_name\_discriminator) | Optional 1 to 4 lowercase letters or digits placed directly before the environment suffix in the storage account name, so that a second copy of a site gets its own globally unique name. Null (the default) keeps the name every earlier release built. For new copies only: setting or changing it on an existing account replaces the account, and its data is lost. | `string` | `null` | no |
| <a name="input_network_rules_bypass"></a> [network\_rules\_bypass](#input\_network\_rules\_bypass) | Traffic permitted to bypass the network rules. Valid values: AzureServices, Logging, Metrics, None. | `set(string)` | <pre>[<br/>  "AzureServices"<br/>]</pre> | no |
| <a name="input_network_rules_default_action"></a> [network\_rules\_default\_action](#input\_network\_rules\_default\_action) | Default action for storage account network rules. 'Deny' is secure-by-default but blocks direct browser access to the blob endpoint (for example media from a Blob offload plugin, if you install one); see the module README before changing. | `string` | `"Deny"` | no |
| <a name="input_network_rules_ip_rules"></a> [network\_rules\_ip\_rules](#input\_network\_rules\_ip\_rules) | Public IPv4 addresses or CIDRs permitted to reach the storage data plane. Azure Storage does not accept IPv6 CIDRs, nor /31 and /32 prefixes (use a bare IP instead). | `list(string)` | `[]` | no |
| <a name="input_network_rules_virtual_network_subnet_ids"></a> [network\_rules\_virtual\_network\_subnet\_ids](#input\_network\_rules\_virtual\_network\_subnet\_ids) | Subnet IDs permitted to reach the storage data plane. The subnets must carry the Microsoft.Storage service endpoint. | `list(string)` | `[]` | no |
| <a name="input_project_name"></a> [project\_name](#input\_project\_name) | Project name used in resource naming (lowercase, 2-24 chars) | `string` | n/a | yes |
| <a name="input_resource_group_name"></a> [resource\_group\_name](#input\_resource\_group\_name) | Name of the resource group | `string` | n/a | yes |
| <a name="input_site_name"></a> [site\_name](#input\_site\_name) | Site name used for resource naming (lowercase, hyphens only) | `string` | n/a | yes |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags to apply to all resources | `map(string)` | `{}` | no |
| <a name="input_versioning_enabled"></a> [versioning\_enabled](#input\_versioning\_enabled) | Enable blob versioning for point-in-time recovery | `bool` | `true` | no |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_account_id"></a> [account\_id](#output\_account\_id) | ID of the Storage Account |
| <a name="output_account_name"></a> [account\_name](#output\_account\_name) | Name of the Storage Account |
| <a name="output_additional_container_names"></a> [additional\_container\_names](#output\_additional\_container\_names) | Map of additional container names created |
| <a name="output_container_name"></a> [container\_name](#output\_container\_name) | Name of the uploads container |
| <a name="output_primary_access_key"></a> [primary\_access\_key](#output\_primary\_access\_key) | Primary access key for the Storage Account |
| <a name="output_primary_blob_endpoint"></a> [primary\_blob\_endpoint](#output\_primary\_blob\_endpoint) | Primary blob endpoint URL |
| <a name="output_primary_connection_string"></a> [primary\_connection\_string](#output\_primary\_connection\_string) | Primary connection string for the Storage Account |
<!-- END_TF_DOCS -->
