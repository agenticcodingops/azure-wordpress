# Defaults and versions

This page lists the settings whose default depends on the environment, the versions that the modules need, and what each
kind of release can change.

## Environment-aware defaults

Set any of these explicitly and your value is used; leave it unset and the value below applies.

| Setting | Production | Nonprod | Changing it later |
|---|---|---|---|
| `database.sku_name` | `GP_Standard_D2ds_v4` | `B_Standard_B2s` | in-place resize, 60-120s restart |
| `database.backup_retention_days` | 30 | 7 | online |
| `database.geo_redundant_backup` | `true` | `false` | **replaces the server** |
| `front_door.waf_mode` | `Prevention` | `Detection` | in-place |
| `monitoring.retention_days` | 90 | 30 | in-place |
| `app_service.health_check_path` | `/wp-includes/images/blank.gif` | same | in-place |
| `key_vault_purge_protection_enabled` | `true` | `false` | in-place to enable; **replaces the vault** to disable |
| `key_vault_soft_delete_retention_days` | 90 | 7 | **replaces the vault** |

> **`geo_redundant_backup` is create-time only.** Azure can only choose geo-redundancy when
> the MySQL Flexible Server is created, so azurerm marks it `ForceNew`. Changing it on an
> existing server produces a plan that **destroys and recreates it, losing all data**, and
> `modules/database` sets `prevent_destroy = false`.
>
> This matters when **upgrading an existing v1.x deployment that never set the attribute**:
> it was effectively `false` before and becomes `true` in production here. Set it explicitly
> to `false` before upgrading, or take a backup and accept the replacement. New deployments
> on v2.0.0+ are unaffected, because the server is created with geo-redundancy on.
>
> **The two Key Vault settings are fixed at creation, in one direction.** Purge
> protection can be turned *on* in place, but never off; the retention window cannot be
> updated at all. So the new nonprod values (`false`/`7`) are unreachable on an existing
> vault and plan a **destroy and recreate**, while *hardening* a nonprod vault later is an
> in-place update. Upgrading an existing **nonprod** deployment that leaves both inputs
> unset therefore replaces its vault, and the apply fails unless
> `key_vault_name_suffix` is changed at the same time. The soft-deleted vault still holds
> the name, and the provider would recover it rather than create a new one. Set both to
> `true`/`90` to keep the old behaviour. See
> [Version 2 to 3](../upgrading/v2-to-v3.md).

Production copies database backups to another Azure region. If backups must stay in one region, set
`database.geo_redundant_backup = false` before the first apply.

Backups of the web app's files are separate and off by default: see
[Backup & Recovery](../../modules/wordpress-site/README.md#backup--recovery). The `storage` input holds the settings for
blob versioning, soft delete and lifecycle rules; its defaults are in the
[`wordpress-site` inputs](../../modules/wordpress-site/README.md#inputs).

## Requirements

The modules accept these versions of Terraform and of the providers:

| Name | Version |
|------|---------|
| terraform | >= 1.6.0 |
| azurerm | ~> 5.6 |
| azapi | >= 1.13.0, < 3.0 |
| cloudflare | ~> 5.0 |
| random | >= 3.5.0, < 4.0 |
| time | >= 0.9.0, < 1.0 |
| null | >= 3.2.0, < 4.0 |

## Versioning

This project uses [Semantic Versioning](https://semver.org/) with automated releases. All modules are versioned together as a single unit.

### Pinning to a version

Always pin module references to a specific version tag to prevent unexpected changes:

```hcl
module "wordpress" {
  source = "github.com/agenticcodingops/azure-wordpress//modules/wordpress-site?ref=v5.1.0"
  # ...
}
```

Available versions are listed on the [Releases](https://github.com/agenticcodingops/azure-wordpress/releases) page.

### Upgrading

See [Which notes to read](../upgrading/README.md).

### Version guarantees

| Version Change | Guarantee |
|---|---|
| **PATCH** (v1.0.0 → v1.0.1) | Bug fixes only. No input/output changes. Safe to upgrade. |
| **MINOR** (v1.0.0 → v1.1.0) | New features with backward compatibility. Existing configs work unchanged. |
| **MAJOR** (v1.0.0 → v2.0.0) | Breaking changes. Review CHANGELOG and update your configuration. |

The v4.1.0 image-default exception is in [Version 4.0 to 4.1](../upgrading/v4.0-to-v4.1.md).

## Next step

[Upgrade the modules](../operations/upgrade-the-module.md) has the steps for a move to a newer release.
