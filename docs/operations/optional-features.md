# Turn on optional features

Release 4.3.0 added features that are off until you turn them on. This guide covers five:

- [a scheduled backup of the files](#schedule-a-backup-of-the-files);
- [removal of the storage key from the vault](#remove-the-storage-key-from-the-vault);
- [database access without a password](#use-the-database-without-a-password);
- [no staging slot](#remove-the-staging-slot);
- [TLS for every database connection](#require-tls-for-the-database).

## Before you start

You need a site that runs on release 4.3.0 or later, and a working [pipeline](../set-up-the-pipeline.md). The new release alone changes
nothing ([upgrade note](../upgrading/v4.1.1-to-v4.3.0.md)).

Turn on one feature in each pull request. Do nonprod first, read each plan, and check the site before you do production. **Every
feature here changes Azure**, and some of them delete something. The section says so.

## Schedule a backup of the files

Azure then copies the files of the production app, under `/home`, to a private container on your schedule. The database is not
included, and a backup larger than 10 GB fails. For the database, see [Back up and restore](backup-and-restore.md).

1. Declare the container as a private entry in `storage.additional_containers`. The default name is `wp-backups`. Without it, the plan
   fails. **If you remove the entry later, Terraform deletes the container with every backup in it.**
2. Set `app_service_backup_enabled = true`. The settings are in `app_service_backup`. [Scheduling a custom
   backup](../../modules/wordpress-site/README.md#scheduling-a-custom-backup) shows them all.
3. Add two outputs to your configuration, `app_service_backup_sas_rotation_rfc3339` and `app_service_backup_sas_expiry_rfc3339`.
   They show when Azure's access to the container must be renewed.
4. Read the plan. It changes the web app in place, adds its `backup` block, and creates three `time` resources. This first time,
   `storage_account_url` is known only after the apply. Nothing is replaced.
5. Merge, and check that the first backup succeeded.

`storage_network_rules_default_action` can stay `"Deny"`. The backup uses the virtual network.

### Renew the access in time

The access is a signed address, called a SAS. By default it is valid for 365 days (`sas_validity_days`), and the first plan after 180 days
(`sas_rotation_days`) renews it, but only if somebody applies that plan. If nobody does before the expiry date, **the backup stops.**

Add the two outputs to the [weekly check](../deployment-guide.md#add-a-weekly-check), before its plan. A plan that finds changes fails the
job, and later commands do not run:

```bash
terraform output app_service_backup_sas_rotation_rfc3339
terraform output app_service_backup_sas_expiry_rfc3339
```

After the renewal date, the weekly plan replaces the three `time` resources and updates the web app in place, so the job fails with exit
code 2. Apply that change before the expiry date. [The SAS](../../modules/wordpress-site/README.md#the-sas-source-rotation-and-trade-off)
explains the details.

## Remove the storage key from the vault

Do this only if you use no plugin that keeps uploads in Blob Storage. The backup does not need this secret. Change these in order. The
plan fails otherwise:

1. Set `app_service_storage_plugin_app_settings_enabled = false`.
2. Remove every entry of `extra_secret_app_settings` that points at `"storage-key"`, and every use of
   `key_vault_secret_versionless_uris["storage-key"]`.
3. Set `storage_key_secret_enabled = false`. You can do this in the same pull request.

**The apply deletes the secret.** A `CanNotDelete` lock does not stop that. In a vault without purge protection, the nonprod default, the
secret is gone for good. See [Retiring the `storage-key` secret](../reference/secrets.md#retiring-the-storage-key-secret).

## Use the database without a password

The production app then signs in to MySQL with an identity in place of a password. You do this in four stages, with one apply for each. A
stage fails in the plan if the one before it is not on.

Before the first stage, create the identities yourself. The module creates no identity, no permission in Microsoft Graph and no MySQL
user. The deploying identity needs the role Managed Identity Operator on both identities. Read
[the module reference](../../modules/wordpress-site/README.md#passwordless-database-access-managed-identity) for the two possible layouts.

| Stage | Setting | Before you turn it on |
| --- | --- | --- |
| 1. Attach the identities | `mysql_entra_stage_identity_enabled` | The identities exist |
| 2. Let the app use its identity | `mysql_entra_stage_app_switch_enabled` | The check below passes |
| 3. Remove the password from the app | `mysql_entra_stage_drop_password_enabled` | The site works after stage 2 |
| 4. Refuse all passwords | `mysql_entra_stage_aad_only_enabled` | The site has no staging slot. [Remove it](#remove-the-staging-slot) first |

Before stage 2, open an SSH session in the web app and run:

```bash
grep -c ENABLE_MYSQL_MANAGED_IDENTITY /home/site/wwwroot/wp-config.php
```

It must not print `0`. If it does, the site was installed by an older image, and it **would lose its database** in stage 2. The module
reference says what to do.

To go back, turn the stages off in the opposite order, with one apply for each.

## Remove the staging slot

[Choose the size of the plan](../deployment-guide.md#step-1-choose-the-size-of-the-plan) lists what is lost.

1. If the resource group of the web app has a lock, turn the lock off and apply. A `CanNotDelete` lock refuses the deletion of the slot, and
   the apply in point 2 would fail. For a site with a plan of its own, it is the lock of the site. For a site on a shared plan, it is the
   lock of the shared resource group. While that one is off, the web apps of the other sites on the plan have no protection.
   [Add the locks](../deployment-guide.md#step-10-add-the-locks) shows both settings.
2. In a new pull request, set `app_service.staging_slot_enabled = false`. The plan must delete only the slot and what belongs to it: its
   access to the vault and its diagnostic settings. **The apply deletes the slot and everything deployed to it.**
3. Turn the lock on again in a third pull request.

## Require TLS for the database

Set `mysql_require_secure_transport = true`. This works at once: MySQL then refuses every client that does not use TLS. First check the
site and every other client that uses the database. See [TLS](../../modules/wordpress-site/README.md#tls).

## Next step

[Back up and restore](backup-and-restore.md) shows how to test that a backup works.
