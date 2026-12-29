# Look after your sites

Find the guide for your task. Each one says what you need, gives the steps with the exact commands, and shows how to check the
result and how to go back. Every name, ID and host name is a placeholder such as `<resource-group>`. The guides describe release
**v5.1.0**.

| You want to | Guide |
| --- | --- |
| Add a site to a configuration that you have | [Add another site](deploy-a-new-site.md) |
| Run several sites on one App Service plan | [Share one plan between sites](share-a-plan.md) |
| Move to a newer release of the modules | [Upgrade the modules](upgrade-the-module.md) |
| Choose the image that runs WordPress, and prove which one runs | [Choose the container image](image-tag-policy.md) |
| Get a PHP security fix | [Take a PHP security release](../upgrading/php-security-release.md) |
| Move a database server from MySQL 8.0 to 8.4 | [Upgrade MySQL to 8.4](mysql-major-version-upgrade.md) |
| Replace the database password, the storage key or an API token | [Replace passwords and keys](rotate-secrets.md) |
| Schedule a file backup, or use the database without a password | [Turn on optional features](optional-features.md) |
| Take a backup and restore it | [Back up and restore](backup-and-restore.md) |
| Turn alerts on and prove that they work | [Set up alerts](alerting.md) |
| Delete a site with its data | [Remove a site](remove-a-site.md) |
| Repair the state after a bad write or a deletion | [Recover the Terraform state](recover-the-state.md) |
| Find out why a site or a deployment fails | [Fix a hosting problem](troubleshooting.md) |

## Conventions

- **Environments.** `nonprod` is `np` in resource names and `production` is `prod`. Do a change in nonprod first and
  read its plan before you repeat it in production.
- **Names.** `<resource-group>` is the site's group, `rg-<project_name>-<site_name>-<np|prod>`: it holds the MySQL
  server, Key Vault, storage account, monitoring and alerts, and is the module's `resource_group_name` output.
  `<app-resource-group>` is the group that holds the web app and its staging slot. It is the same group as
  `<resource-group>` on a dedicated plan, but on a shared plan it is the shared group, `rg-<project_name>-shared-<np|prod>`
  (`shared_resource_group_name`), so every `az webapp` command uses it. `<app-name>` is
  `app-<project_name>-<site_name>-<np|prod>` and `<server-name>` is `mysql-<project_name>-<site_name>-<np|prod>`. The
  outputs `resource_group_name`, `app_service_name` and `database_server_name` give the real values; expose them from
  your root configuration if you want `terraform output` to print them.
- **Plans.** Read every plan before you apply it. Where a guide names what a plan must show, stop if it shows
  more.
- **Secrets.** Never paste a secret into a command line you keep in shell history or a log. Load values from a
  secret store or an environment variable, and treat read access to Terraform state as read access to every secret
  the module generated ([Security model](../security-model.md#terraform-state-holds-generated-secrets)).
- **Locks.** A `CanNotDelete` lock turns any replacement or removal into a failed apply. The guides say where
  that matters; see [Troubleshooting](troubleshooting.md#a-resource-lock-blocks-a-change).

## Related guides

- [Set up the pipeline](../set-up-the-pipeline.md), [Deploy a first test site](../getting-started.md) and
  [Prepare for production](../deployment-guide.md): the first deployment and the production pipeline.
- [Which notes to read](../upgrading/README.md): what changed in each release.
- [Architecture](../architecture.md) and the [security model](../security-model.md): how the parts fit and what is
  enforced.
