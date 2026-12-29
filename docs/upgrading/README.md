# Which notes to read

Read the note for every step between your release and the one that you want. Then follow
[Upgrade the modules](../operations/upgrade-the-module.md), which has the steps for any release.

New adopters keep state and deploy identities in each environment’s subscription. Existing users of the [shared management subscription](../set-up-the-pipeline.md#option-a-shared-management-subscription) need no changes.

The latest release is **v5.1.0**. The [releases page](https://github.com/agenticcodingops/azure-wordpress/releases) lists them all.

| From | To | What you do | Note |
| --- | --- | --- | --- |
| 1.x | 2.0 | **Act before you apply.** Several defaults change, and one can replace the production database | [Version 1 to 2](v1-to-v2.md) |
| 2.0 | 3.0 | **Act before you apply** if you have a nonprod site | [Version 2 to 3](v2-to-v3.md) |
| 3.0 | 4.0 | Allow azurerm 5 in your configuration. Covers 3.1.0 too | [Version 3 to 4](v3-to-v4.md) |
| 4.0 | 4.1.0 | Check whether you set the container image. Go directly to 4.1.1 | [Version 4.0 to 4.1](v4.0-to-v4.1.md) |
| 4.1.0 | 4.1.1 | Read the note | [Version 4.1.0 to 4.1.1](v4.1.0-to-v4.1.1.md) |
| 4.1.1 | 4.3.0 | Change the version. New features are off. Covers 4.2.0 too | [Version 4.1.1 to 4.3.0](v4.1.1-to-v4.3.0.md) |
| 4.3.0 | 4.3.1 | Change the version. No module changes | [Changelog](../../CHANGELOG.md#431-2026-10-25) |
| 4.3.1 | 4.3.2 | Read the plan if you use Front Door | [Below](#front-door-from-431-to-432) |
| 4.3.2 | 4.3.3 | Change the version. No module changes | [Changelog](../../CHANGELOG.md#433-2026-11-10) |
| 4.3.3 | 4.3.4 | **Read the note before you apply** if you ever set `enable_waf = true` for Cloudflare | [Removal of a Cloudflare ruleset](../../modules/cloudflare/README.md#upgrading-managed-phase-ruleset-removal), [changelog](../../CHANGELOG.md#434-2026-11-12) |
| 4.3.4 | 4.3.5 | Read the note if you use Front Door. You change nothing in the state by hand | [Front Door access restrictions](front-door-origin-restrictions.md), [caching rules](../../modules/front-door/README.md#caching-rules), [changelog](../../CHANGELOG.md#435-2026-11-12) |
| 4.3 | 5.0 | Delete two inputs that nothing read, if you set them. No resource changes | [Version 4.3 to 5.0](v4.3-to-v5.0.md) |
| 5.0 | 5.1 | Change the version. New inputs are off. **If you copy an example again, read the note first**, because the examples now set MySQL 8.4 | [Version 5.0 to 5.1](v5.0-to-v5.1.md) |

Two pages are about other versions than those of the modules:

- [Which MySQL version a new site gets](mysql-8.0-to-8.4.md)
- [Take a PHP security release](php-security-release.md)

[Version guarantees](../reference/defaults-and-versions.md#version-guarantees) says what a patch, a minor and a major release can change.

## Front Door, from 4.3.1 to 4.3.2

With `cdn_provider = "azure_front_door"`, the plan updates the route and the order of its three caching rules in place, and nothing else. After the
apply, Front Door no longer caches `wp-admin/` and `wp-login.php`. It caches `wp-content/uploads/` and static files for the minutes that you
set. Other sites see no change ([pull request 140](https://github.com/agenticcodingops/azure-wordpress/pull/140)).

## Next step

[Upgrade the modules](../operations/upgrade-the-module.md).
