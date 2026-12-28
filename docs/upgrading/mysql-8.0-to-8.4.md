# Which MySQL version a new site gets

You choose the MySQL version with `database = { mysql_version = "..." }`. The input exists from release 4.1.0.

| Your site | What to do |
| --- | --- |
| New, no server yet | Set `mysql_version = "8.4"`. MySQL 8.0 leaves standard support on 31 January 2027 |
| Runs on 8.0, and you do not set the input | Nothing. The default is `8.0.21`, the version that every earlier server was created with, so no plan changes |
| Runs on 8.0, and you want 8.4 | Follow [Upgrade MySQL to 8.4](../operations/mysql-major-version-upgrade.md). Do not only change the input |

> [!WARNING]
> **You cannot undo the upgrade.** If you set `mysql_version = "8.4"` for a server that runs 8.0, the next apply upgrades it.

If you change only the version, the plan for an existing server reads `0 to add, 1 to change, 0 to destroy`. Terraform changes the server in
place and keeps the database. This was seen with azurerm 5.7.0, and every current release of the modules needs `~> 5.6`
([issue 70](https://github.com/agenticcodingops/azure-wordpress/issues/70)).

A server of the Burstable size, which is the nonprod default, needs extra steps, because its size changes for the upgrade too. If its MySQL alerts are on, that
plan reads `1 to destroy`: it deletes one alert that exists only for Burstable sizes, not the server. A lock on the resource group blocks that. The steps are in
[Upgrade MySQL to 8.4](../operations/mysql-major-version-upgrade.md#steps-burstable), and were measured in one real run on 14 November 2026.

## Sources

`modules/database/variables.tf`, the [changelog](../../CHANGELOG.md) and the notes for [version 4.0 to 4.1](v4.0-to-v4.1.md).

## Next step

[Upgrade MySQL to 8.4](../operations/mysql-major-version-upgrade.md), if you have a server that runs 8.0.
