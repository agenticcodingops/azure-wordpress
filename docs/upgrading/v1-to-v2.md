# Version 1 to 2

You must act before you apply release 2.0.0. It changes several defaults, and two of them can stop your pipeline or replace your
production database. You keep the old behaviour with settings. You do not have to change any other code.

## What changes

| Setting | Old | New | If you do nothing |
| --- | --- | --- | --- |
| `key_vault_public_network_access_enabled` | Public access allowed | Public access refused | Your pipeline gets a 403 when it writes secrets |
| `storage_network_rules_default_action` | `"Allow"` | `"Deny"` | Nothing changes for most sites. If a plugin makes browsers load media from Blob Storage, those images fail |
| `database.geo_redundant_backup`, production | `false` | `true` | **Terraform plans to destroy the MySQL server and create an empty one**, or the apply fails |
| `database.sku_name`, nonprod | `GP_Standard_D2ds_v4` | `B_Standard_B2s` | The server gets a smaller size, with a restart |
| `backup_retention_days`, production | 7 | 30 | Changes in place |
| `monitoring.retention_days`, production | 30 | 90 | Changes in place |
| `app_service.health_check_path` | `/` | `/wp-includes/images/blank.gif` | Changes in place |

## Step 1: Let your pipeline reach the vault

Terraform writes secrets into the vault, and Azure does not count it as a trusted service. If your pipeline runs on hosted runners, whose
addresses change, set:

```hcl
key_vault_public_network_access_enabled = true
```

If your runner has a fixed address or a subnet of its own, allow only that:

```hcl
key_vault_network_acls_ip_rules                   = ["203.0.113.10"]
key_vault_network_acls_virtual_network_subnet_ids = [azurerm_subnet.runner.id]
```

The web app itself is not affected. The module always allows its subnet.

## Step 2: Check how your site serves media

The module installs no storage plugin, and WordPress keeps uploads on the web app. If you did not install such a plugin yourself, keep
`"Deny"` and go to step 3.

If you use a plugin that points media at the blob address, browsers load it from the storage account, and `"Deny"` gives a 403. This setting
removes the firewall:

```hcl
storage_network_rules_default_action = "Allow"
```

**That is only half of the solution.** The account also refuses anonymous reads, and no setting of the module changes that. A browser can then
read a file only through a signed address, and the plugin Microsoft Azure Storage for WordPress does not write signed addresses. A CDN with a domain
of its own helps only if the CDN itself signs in to the account. In that case keep `"Deny"` and allow the CDN's addresses in
`storage_network_rules_ip_rules`. With `cdn_provider = "cloudflare"`, the module adds Cloudflare's IPv4 addresses for you. See
[Media](../architecture.md#media) and the
[security model](../security-model.md#key-vault-and-storage-deny-public-access-by-default).

## Step 3: Protect the production database

Azure decides about geo-redundant backup when it creates a server. To change it later, Terraform must destroy the server. Keep the old value on
every existing production server that never set it:

```hcl
database = {
  geo_redundant_backup = false
}
```

A new server can fail with `true` too. Some regions have no place for the second copy, for example Sweden Central, and the Burstable sizes (`B_...`)
do not support it. Check your region:

```bash
az mysql flexible-server list-skus -l <region> --query "[].supportedGeoBackupRegions"
```

## Step 4: Keep the size of the nonprod server, if you need it

Skip this if the smaller size is enough. Otherwise set it:

```hcl
database = {
  sku_name = "GP_Standard_D2ds_v4"
}
```

## Step 5: Read the plan, then apply

The plan must not destroy or replace the MySQL server, the storage account, the web app or the vault. If it does, go back to step 3.

## Why the defaults changed

Before this release, the vault and the storage account accepted requests from the whole internet, and production and nonprod got the same values. Now both
refuse public traffic, and production gets longer backups than nonprod.

## Sources

[Changelog of 2.0.0](../../CHANGELOG.md) and [release notes](https://github.com/agenticcodingops/azure-wordpress/releases/tag/v2.0.0). That the change of
`sku_name` is an update in place comes from the
[azurerm documentation](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/mysql_flexible_server). The changelog calls it a
replacement, which is not correct.

## Next step

[Version 2 to 3](v2-to-v3.md).
