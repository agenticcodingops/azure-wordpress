# Upgrade MySQL to 8.4

## When to use

An existing site's MySQL Flexible Server runs 8.0 (`database.mysql_version = "8.0.21"`, the default and the version every
earlier server was created with) and you want it on 8.4. A new server created with `"8.4"` needs none of this.

**This is an in-place, irreversible major-version upgrade.** The findings below come from issue #70, which cites the
provider source and a real plan. The `mysql_version` description and the site module README now state them, while the
changelog and release notes do not (see [MySQL 8.0 to 8.4](../upgrading/mysql-8.0-to-8.4.md)). The General Purpose and
Memory Optimized path below rests on those sources. The Burstable path was measured in one real run on 2026-11-14
(Terraform 1.17.1, azurerm 5.14.0), on an empty server with no load: see [Steps (Burstable)](#steps-burstable).

What the sources say:

- **In place with every azurerm this repository accepts.** `version` on `azurerm_mysql_flexible_server` forced replacement
  through azurerm 4.33.0 and became updatable in 4.34.0, and every module here requires azurerm `~> 5.6`. At 5.7.0 a
  plan with the server at `8.0.21` prints `~ version = "8.0.21" -> "8.4"` and `0 to add, 1 to change, 0 to destroy`.
  The provider sends the version in a PATCH of its own, after any other changed property.
- **Irreversible.** Microsoft asks for an on-demand backup first. Going back means restoring a pre-upgrade backup to a
  new server ([Microsoft Learn, major version upgrade](https://learn.microsoft.com/en-us/azure/mysql/flexible-server/how-to-upgrade)).
- **Burstable needs a General Purpose step.** Microsoft documents the Burstable upgrade only as a portal workflow that
  first moves the server to General Purpose. The Azure CLI refuses a major upgrade on the Burstable tier, per
  issue #70's reading of the CLI source. The provider has no such check. One Terraform apply that changes both the
  SKU and the version works: on 2026-11-14 the provider sent two separate requests, the SKU change first and the
  version change second, and the server ended on General Purpose, `8.4`, `Ready`.
- **A plan validation cannot protect you.** A variable cannot tell an upgrade from a new server, and rejecting `"8.4"`
  on a Burstable SKU would also reject creating a supported 8.4 Burstable server.

## Prerequisites

- A rehearsal on a restored copy. Microsoft recommends upgrading a restored copy first. Restore one with
  [the point-in-time restore steps](backup-and-restore.md#2-mysql-point-in-time-restore) and upgrade **that server** with
  Azure's own workflow, not with Terraform: the module's `mysql_version` input only ever targets the site's existing
  server, so changing it would upgrade the original. Run the schema check (step 3 below) against the copy **while it is
  still on 8.0**, and fix what it reports. For a General Purpose or Memory Optimized copy, then upgrade it:

  ```bash
  az mysql flexible-server upgrade --resource-group <resource-group> --name <restored-server-name> --version 8.4
  ```

  Then run your own SQL against the upgraded copy from a client that can reach it. **This rehearsal covers the upgrade, the
  schema and SQL, not WordPress itself:** the composition wires `DATABASE_HOST` to the site's own server
  (`modules/wordpress-site/main.tf`), so the site's app and slot are not configured to connect to the copy. To exercise the image and plugins
  on 8.4 you would need a throwaway app, outside Terraform and in the same network, with `DATABASE_HOST` set to the copy's
  host name. That setup is not covered here and has not been tried. A Burstable copy needs the portal workflow (see the
  Burstable section). Delete the copy afterwards. Finish the rehearsal before you touch the site's configuration.
- The server's SKU tier. `database.sku_name` defaults by environment: nonprod is `B_Standard_B2s` (Burstable) and
  production is `GP_Standard_D2ds_v4` (General Purpose) when you set nothing
  ([Environment-aware defaults](../reference/defaults-and-versions.md#environment-aware-defaults)).
- A way to run client tools inside the VNet. The server has no public endpoint and admits port 3306 only from the app
  subnet, so the checks below run from the app's SSH console. Whether MySQL Shell can be installed in the app's
  container was not verified here. If it cannot, plan another host, and plan its access too: the database subnet's network security
  group denies every other source, including other subnets of the same VNet (`modules/networking/main.tf`).
- A quiet period. Microsoft gives no fixed duration for the upgrade (it "depends on the size and activity" of the
  database), and the site's database is unavailable while it runs. Put the site in a maintenance window.
- No read replicas, or you upgrade them first (the module creates none).

## Steps (General Purpose and Memory Optimized)

1. **Remove unsupported `sql_mode` values.** Microsoft names `NO_AUTO_CREATE_USER`, `NO_FIELD_OPTIONS`,
   `NO_KEY_OPTIONS` and `NO_TABLE_OPTIONS` as no longer supported, and says leftover deprecated values make the
   upgrade fail. This module sets no `sql_mode`; check the server parameter if someone changed it outside Terraform.
2. **Check for XA transactions** in the `prepared` state; ongoing ones can fail the upgrade. From a client connected to
   the server run `XA RECOVER CONVERT XID;`. Roll back each listed transaction with its complete identifier: the `data`
   column is the transaction's `gtrid` followed by its `bqual`. `gtrid_length` and `bqual_length` count **bytes**, and each
   byte of the converted `data` is two hex characters. Ignoring any `0x` prefix, the `gtrid` is the first
   `2 * gtrid_length` characters and the `bqual` the next `2 * bqual_length`. Write each part as `X'<hex>'`, which also
   covers an empty part as `X''` (a bare `0x` with no digits is not a valid literal), and run
   `XA ROLLBACK X'<gtrid-hex>', X'<bqual-hex>', <formatID>;` (Microsoft's shorter `XA ROLLBACK '{xid}';` fits only
   a transaction with no branch qualifier and the default format ID). The syntax is in the
   [MySQL XA reference](https://dev.mysql.com/doc/refman/8.4/en/xa-statements.html). Run `XA RECOVER;` again: it must list
   nothing.
3. **Run the schema compatibility check** against the 8.0 server before it is upgraded (the same check you ran on the
   rehearsal copy). Online validation is not supported for 8.0 to 8.4, so Microsoft points to
   Oracle's MySQL Shell upgrade checker:

   ```text
   mysqlsh> util.checkForServerUpgrade('<user>@<server-fqdn>:3306', {"targetVersion": "8.4.0"})
   ```

   The function and its `targetVersion` option are from MySQL's documentation. Use **MySQL Shell 8.4 or newer**: the
   checker can target only releases up to the version of the shell itself, so an 8.0 shell cannot check target `8.4.0`.
   Fix what it reports. Pass the password
   through the prompt, not the options dictionary.
4. **Take an on-demand backup** and note its name ([Backup and restore](backup-and-restore.md)):

   ```bash
   az mysql flexible-server backup create --resource-group <resource-group> --name <server-name> --backup-name pre-8-4-upgrade
   az mysql flexible-server backup list --resource-group <resource-group> --name <server-name>
   ```

5. **Set the version.** Keep the other keys of the `database` object you already use: a key you leave out takes its
   default again (for `sku_name`, the environment default), so dropping one can plan an unrelated change:

   ```hcl
   database = {
     # ... your existing keys (sku_name, storage_size_gb, ...) ...
     mysql_version = "8.4"
   }
   ```

6. **Plan and read it.** It must show exactly one in-place change, `version = "8.0.21" -> "8.4"` on
   `module.<site>.module.database.azurerm_mysql_flexible_server.main`, with `0 to destroy` and no `forces replacement`.
   Stop if it shows a replacement: that is an older provider, and replacing destroys the data.
7. **Apply in the maintenance window**, nonprod first. Watch the server's state:

   ```bash
   az mysql flexible-server show --resource-group <resource-group> --name <server-name> --query "{state:state, version:version}" -o json
   ```

   Wait for `Ready` and a version of `8.4`.
8. **Keep `mysql_version = "8.4"` from now on.** Removing it or setting it back plans a downgrade, which Azure does not
   support; the input's default is `8.0.21`.

## Steps (Burstable)

Measured once, on 2026-11-14, with Terraform 1.17.1 and azurerm 5.14.0. The server was new, held an empty database and
had no client load, so the durations below are a floor: a server with data and traffic can take longer. Rehearse on a
restored copy first, using Microsoft's portal workflow below, because the Azure CLI refuses a major upgrade on
Burstable and the module cannot target the copy.

1. Do steps 1 to 4 above.
2. **Upgrade and resize in one apply.** In the configuration set `database.sku_name` to a General Purpose SKU (for
   example `GP_Standard_D2ds_v4`) **and** `mysql_version = "8.4"`. Keep your other `database` keys.
3. **Plan and read it.** It must show one in-place update of
   `module.<site>.module.database.azurerm_mysql_flexible_server.main` with two changed attributes, the SKU
   (`~ sku_name = "B_Standard_B2s" -> "GP_Standard_D2ds_v4"`) and the version (`~ version = "8.0.21" -> "8.4"`), and
   `0 to add, 1 to change, 0 to destroy`. Stop if it shows `forces replacement`.
   With `monitoring.alerts.mysql.enabled = true`, expect `1 to destroy` instead: the CPU-credits alert
   (`alert-mysql-cpucreditsremaining-*`) exists only on Burstable SKUs, so leaving the tier deletes it. A
   `CanNotDelete` lock on the site's resource group refuses that delete, so take the lock off first
   ([Troubleshooting](troubleshooting.md#a-resource-lock-blocks-a-change)).
4. **Apply in the maintenance window.** The provider resizes first and then sends the version in a request of its own.
   Expect two restarts and about 7 minutes in all for a small server (about 4 for the resize, about 3 for the
   upgrade). Between the two, the server reports `Ready` on General Purpose and `8.0.21` for a short time; that is not
   the end of the apply, so wait for Terraform to finish.
   If the apply fails after the resize (this did not happen in the measured run), the server can be left on
   General Purpose at `8.0.21`. Check it with the command in step 5. A new plan then shows only
   `~ version = "8.0.21" -> "8.4"`: apply it to retry the upgrade. To return to Burstable without upgrading,
   set `database.sku_name` back to the Burstable SKU **and** `mysql_version = "8.0.21"`, so the plan changes
   `sku_name` only.
5. **Check the server:** tier `GeneralPurpose`, version `8.4`, state `Ready`
   (the `az mysql flexible-server show` command in step 7 above; add `sku:sku.name, tier:sku.tier` to its query).
6. **Return to Burstable in a later apply:** set `database.sku_name` back to the Burstable SKU, or remove the override
   so the nonprod default applies. Keep `mysql_version = "8.4"`.
   The plan shows one in-place change, `sku_name` only, and `0 to destroy`. With the MySQL alerts on, it also adds the
   CPU-credits alert back (`1 to add`). The resize restarts the server once; it took about 4 minutes.
7. **Check the server again:** tier `Burstable`, version `8.4`, state `Ready`. A re-plan reports no changes.

The server is billed at the General Purpose rate from step 4 until step 6 finishes, so do step 6 soon after step 5.

Microsoft's own portal workflow for Burstable moves the server to General Purpose, upgrades it, and (by choice) returns it
to Burstable, defaulting to `B2S`. That is a different path from the one above and is not what this module does.

## Verify

- `az mysql flexible-server show` reports `version` `8.4` and `state` `Ready`.
- The site's pages that read the database work, and the administration screen opens. From the app's SSH console:

  ```bash
  wp db query "SELECT VERSION();" --path=/home/site/wwwroot --allow-root
  ```

  WP-CLI is used the same way in [Remove a site](remove-a-site.md#step-1-back-up-and-check-each-copy); expect a version
  that starts with `8.4`.
- A re-plan reports no changes. The tables the schema check flagged behave as expected in the application.
- The slow query log and the MySQL alert rules still exist (`alert-mysql-*`) if you use them.

## Rollback

There is no in-module rollback. The upgrade cannot be undone on the same server, and the module cannot downgrade it.

- **Before the apply:** revert the pull request; nothing changed.
- **After the apply:** restore the pre-upgrade backup to a **new** server (Microsoft's documented route). The CLI's
  `az mysql flexible-server restore` takes a `--restore-time`; whether it can target a named on-demand backup, and the
  network placement it picks for a server created by this module, were not verified here, so use the portal's restore
  for the backup you took, and read its Networking tab. The result is a server this module does not manage. Recover the
  site's data from it as in [Backup and restore](backup-and-restore.md#2-mysql-point-in-time-restore) (dump and import into
  the module's server), or plan a rebuild. Moving the module onto a restored server by importing it into state is not
  covered here and has not been tried.
- Do not try to lower `mysql_version` as a rollback.

## Sources

Issue #70 (provider behaviour, plan result, Burstable limits), `modules/database/variables.tf` (`mysql_version`,
validated to `8.0.21` or `8.4`), `modules/database/main.tf`, `modules/wordpress-site/variables.tf` (`database`),
[Microsoft Learn](https://learn.microsoft.com/en-us/azure/mysql/flexible-server/how-to-upgrade),
[MySQL Shell upgrade checker](https://dev.mysql.com/doc/mysql-shell/8.4/en/mysql-shell-utilities-upgrade.html).
