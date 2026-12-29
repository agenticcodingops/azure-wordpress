# Version 2 to 3

You must act if you have a **nonprod** site and never set the two inputs below. Release 3.0.0 then replaces its Key Vault, and the apply fails. Production
sites that do not set them see no change.

## What changes

| Setting | Old, everywhere | New, nonprod | New, production |
| --- | --- | --- | --- |
| `key_vault_purge_protection_enabled` | `true` | `false` | `true` |
| `key_vault_soft_delete_retention_days` | `90` | `7` | `90` |

Azure lets you turn purge protection on, but never off. It also fixes the retention period when it creates the vault. So Terraform can reach the new nonprod
values only with a new vault.

**If you do nothing, the apply fails.** Terraform deletes the old vault first. Azure keeps a deleted vault for its retention period, and it keeps the name too.
The provider then finds the deleted vault under that name and recovers it, with purge protection still on. The new configuration tries to turn that off, and
Azure refuses.

| Purge protection on the old vault | Your change | Result |
| --- | --- | --- |
| Off | Turn it on | The same vault, changed in place |
| On | Change either value, keep the name | The apply fails |
| On | Change either value and the name suffix | A new vault with a new name |
| Off | Change the retention period | A new vault with the same name |

## Step 1: Choose one of two ways

**A. Keep the old vault.** The plan then shows no change:

```hcl
key_vault_purge_protection_enabled   = true
key_vault_soft_delete_retention_days = 90
```

**B. Take the new defaults.** Give the new vault another name in the same apply:

```hcl
key_vault_name_suffix = "12" # any value that no deleted vault uses
```

If the site has a lock (`enable_resource_lock = true`), turn it off in an apply of its own first, and on again afterwards. The lock refuses the deletion of the
old vault.

The name of a vault has at most 24 characters: `kv-`, up to 14 characters of the site name, `-np` or `-prod`, and the suffix.

With B you lose no secret. The database password stays the same, and Terraform writes it into the new vault. It reads the storage key and the Application
Insights connection again from Azure, and it writes your `extra_secrets` again. The web app reads from the new vault. The old password also stays valid in the
deleted vault until that vault is purged.

## Step 2: Read the plan, then apply

- With A, and in production: no changes.
- With B: the plan replaces the vault and its contents. It must not replace the MySQL server, the storage account or the web app, and it must not change
  `random_password.db`.

## Why the default changed

While a vault with purge protection is deleted but still kept, nobody can use its name, not even the owner of the subscription.
`az keyvault purge` answers `MethodNotAllowed`. If you often delete and create a nonprod environment, you would need a new name every time. Without purge
protection, the provider purges the vault when it deletes it, and you can use the name again at once.

Production keeps purge protection on, so that nobody can delete the vault for good by mistake.

You can turn purge protection on later in nonprod, without a new vault. You cannot turn it off again.

## Sources

[Changelog of 3.0.0](../../CHANGELOG.md) and [release notes](https://github.com/agenticcodingops/azure-wordpress/releases/tag/v3.0.0).

## Next step

[Version 3 to 4](v3-to-v4.md).
