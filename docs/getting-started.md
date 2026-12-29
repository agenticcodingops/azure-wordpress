# Deploy a first test site

When you finish this guide, you have one WordPress site on Azure, at an address such as
`https://app-example-examplewp01-np.azurewebsites.net`. GitHub created it from a configuration that you wrote and a plan
that you read. You need no CDN account and no domain of your own.

> [!WARNING]
> **Use this site for testing only.** It has no CDN, so the web app accepts traffic from every address. For a real site, go on
> to [Prepare for production](deployment-guide.md) later.

Azure charges for this site from the moment it exists. See [Understand the Azure cost](cost.md).

<img src="assets/from-empty-folder-to-site.svg" width="520" alt="From an empty folder to a running site, in eight steps. On your computer: 1, check the configuration. This needs no Azure account. Once, by an administrator: 2, create the state store. 3, create the sign-in for GitHub. 4, add the workflow. For each site: 5, open a pull request. 6, read the plan. 7, merge, and GitHub creates the site. 8, sign in and change the password.">

This guide covers the part "For each site" in the picture. Its own steps have other numbers.

## Before you start

You need:

- **One Azure subscription** for this test site, its state and the deploy identity.
- **A finished pipeline.** Complete [Set up the pipeline](set-up-the-pipeline.md) first. It creates the state store, the
  sign-in for GitHub and the workflow that this guide uses.
- **The Azure CLI**, signed in, with the Reader role on the nonprod subscription.
- **Somebody who can stop the site at once.** If step 7 finds an open installer, two commands must run immediately, and Reader does not
  allow them. Either you also have the role
  [Website Contributor](https://learn.microsoft.com/en-us/azure/role-based-access-control/built-in-roles/web-and-mobile#website-contributor)
  on the nonprod subscription, or an Azure administrator is ready while you do steps 6 and 7. Website Contributor can also read and change
  the settings of every web app in the subscription, so give it to few people.
- **The role Storage Blob Data Reader** on the container `tfstate-nonprod`, for the first password in step 7. An Azure administrator
  assigns it. It can take up to 10 minutes to work.
- **Terraform 1.6.0 or later** on your computer. This configuration was tested on 1.9.8. The checks of the modules run on
  1.17.2, 1.9.8 and 1.6.6. They also run `init` and `validate` with OpenTofu, but not the test suites, because most of them
  do not pass there yet. No deployment with OpenTofu is recorded.
- **A Bash shell** for the commands. On Windows, use WSL or Git Bash.

GitHub's own runners can reach every address that the pipeline needs. If you run your own runner behind a firewall, allow:

- `github.com` and `release-assets.githubusercontent.com`, for the modules and for the `azapi` and `cloudflare` providers;
- `registry.terraform.io` and `releases.hashicorp.com`, for the other providers;
- `login.microsoftonline.com`, `management.azure.com`, `<state account>.blob.core.windows.net` and
  `<vault name>.vault.azure.net`, for Azure.

## Step 1: Choose the names

Choose a `project_name` of 2 to 24 characters and a `site_name` of 2 to 22 characters. The modules build all other names
from these two.

### Names that must be unique

Four names must be unique in all of Azure, not only in your subscription. With project `example` and site `examplewp01`
they are:

| Resource | Example | How it is built |
| --- | --- | --- |
| Web app | `app-example-examplewp01-np` | `app-<project_name>-<site_name>-np` |
| MySQL server | `mysql-example-examplewp01-np` | `mysql-<project_name>-<site_name>-np` |
| Key Vault | `kv-examplewp01-np9` | `kv-`, then `site_name` without hyphens and cut to 14 characters, then `-np`, then `key_vault_name_suffix`, which is `9` unless you change it |
| Storage account | `sttrexamplewp01np` | `sttr`, then `site_name` without hyphens and cut to 12 characters, then `np` |

The names of the vault and the storage account do not contain the project name. A short, common site name such as `blog`
is probably taken, so choose a distinctive one.

Check both names. Do not continue until each command prints `true`:

```bash
az storage account check-name --subscription <nonprod-subscription-id> --name sttrexamplewp01np --query nameAvailable
az keyvault check-name --subscription <nonprod-subscription-id> --name kv-examplewp01-np9 --query nameAvailable
```

If one of the other two names is taken, the deployment stops in step 6 with "name already in use".
[If a name is already in use](#if-a-name-is-already-in-use) says what to do then.

Leave the setting `name_discriminator` out. It is only for
[a second copy of a site](../modules/wordpress-site/README.md#running-a-second-copy-of-a-site) that already runs.
**Never set or change it on an existing site:** Terraform then replaces the web app, the MySQL server and the storage
account, and their data is lost.

## Step 2: Write the configuration

Start a new branch. Replace everything in `infra/nonprod/main.tf`, the placeholder from the pipeline guide, with this:

```hcl
terraform {
  required_version = ">= 1.6.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.6"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.5"
    }
  }

  # Remote state. The values come from backend.hcl at `terraform init`.
  backend "azurerm" {}
}

# The subscription, tenant and identity come from the ARM_* environment variables.
provider "azurerm" {
  resource_provider_registrations = "none"

  features {}
}

data "azurerm_client_config" "current" {}

locals {
  project_name = "example"     # change me
  site_name    = "examplewp01" # change me: see step 1
}

# The bootstrap password for the WordPress administrator. The container passes it to wp-cli
# unquoted, so it must be one shell word: no special characters.
resource "random_password" "wp_admin" {
  length  = 40
  special = false
}

module "wordpress" {
  source = "github.com/agenticcodingops/azure-wordpress//modules/wordpress-site?ref=v5.1.0"

  project_name = local.project_name
  site_name    = local.site_name
  environment  = "nonprod"
  location     = "eastus"
  tenant_id    = data.azurerm_client_config.current.tenant_id

  # No CDN and no DNS: serve the site on the app's own *.azurewebsites.net name.
  cdn_provider  = "direct"
  custom_domain = "app-${local.project_name}-${local.site_name}-np.azurewebsites.net"

  # The first setting is what a first deployment from a GitHub-hosted runner needs. The second
  # keeps its default. See "The two network inputs" below.
  key_vault_public_network_access_enabled = true
  storage_network_rules_default_action    = "Deny"

  # MySQL 8.4 for a new server: 8.0 leaves standard support on 2027-01-31. On an existing
  # 8.0 server this plans an in-place upgrade that cannot be undone:
  # docs/operations/mysql-major-version-upgrade.md
  database = {
    mysql_version = "8.4"
  }

  app_service = {
    sku_name = "S1"

    # Makes the container install WordPress itself on first start: see "The administrator account".
    # Change the user (one word) and the email.
    extra_app_settings = {
      WORDPRESS_ADMIN_USER     = "wpadmin"
      WORDPRESS_ADMIN_EMAIL    = "admin@example.com"
      WORDPRESS_ADMIN_PASSWORD = random_password.wp_admin.result
    }
  }
}

output "wordpress_url" {
  value = module.wordpress.wordpress_url
}

output "app_service_default_hostname" {
  value = module.wordpress.app_service_default_hostname
}

output "wordpress_admin_password" {
  value     = random_password.wp_admin.result
  sensitive = true
}
```

Before the first plan, have the administrator [prepare the site group](set-up-the-pipeline.md#prepare-the-workload-groups).
Add the import block from that section to this root. Use the ID for the names you chose. Omit the
import only when the [separate subscription option](set-up-the-pipeline.md#option-a-shared-management-subscription)
gives CI Contributor on the workload subscription.

Change `project_name`, `site_name`, `WORDPRESS_ADMIN_USER` (one word) and `WORDPRESS_ADMIN_EMAIL`. Keep the three
`WORDPRESS_ADMIN_*` settings: without them, WordPress shows its installer to the public, and whoever completes it first
becomes the administrator.

Keep `infra/nonprod/backend.hcl` as it is.

> [!WARNING]
> **`mysql_version = "8.4"` is for a new server only.** On an existing 8.0 server it starts an upgrade that you cannot
> undo. Read [Upgrade MySQL to 8.4](operations/mysql-major-version-upgrade.md) first.

This is what the configuration creates:

<img src="assets/how-it-works.svg" width="520" alt="You write one module call in main.tf. Terraform then creates these in Azure: a web app that runs WordPress in a Linux container, on its own App Service plan; a staging slot, a second app for testing that shares the database; a MySQL database on a private subnet with no public address; a Key Vault that holds the database password and other secrets; a storage account with one container, closed to public access; monitoring with Application Insights and Log Analytics; and a virtual network, through which the web app reaches the database. By default visitors reach the web app directly, with no CDN, and it is open to every address. You can add Cloudflare or Azure Front Door. The module's alerts and availability tests are off by default.">

[Why the configuration looks like this](#why-the-configuration-looks-like-this) explains each choice.

## Step 3: Lock the provider versions

Providers are the plugins that Terraform uses to talk to Azure and other services. The lock file makes GitHub install
exactly the versions that you chose here. In `infra/nonprod`, run:

```bash
terraform init -backend=false
terraform providers lock -platform=linux_amd64 -platform=darwin_arm64 -platform=darwin_amd64 -platform=windows_amd64
git add .terraform.lock.hcl
```

Commit `main.tf` and `.terraform.lock.hcl` together. Do not commit the folder `.terraform`, which `terraform init` creates. Add
`.terraform/` to the `.gitignore` file of your repository.

## Step 4: Open a pull request

Push the branch and open a pull request. The `plan-nonprod` job starts. It runs these two commands:

```bash
terraform init -input=false -backend-config=backend.hcl
terraform plan -input=false -lock-timeout=10m
```

## Step 5: Read the plan

Open the log of the job. **Do not merge until all four points are true:**

1. The plan imports the existing site group and adds the site's resources. Expect 1 import and 33 additions
   for the original 34-resource configuration. An update to apply the module's tags to that group is expected.
   Stop on any replacement or deletion. Without the import, the plan creates the group too.
2. `module.wordpress.module.key_vault.azurerm_key_vault.main` shows `default_action = "Allow"` under `network_acls`.
3. `module.wordpress.module.storage.azurerm_storage_account.main` shows `default_action = "Deny"` under `network_rules`.
4. The names of the resources are the names that you chose in step 1.

Release 4.1.1 created 34 resources before the group import was introduced. Compare the addresses as well as the count.

## Step 6: Merge, and let GitHub create the site

**This step changes Azure.** Merge the pull request. The `apply-nonprod` job makes a new plan and applies it at once, with
no pause:

```bash
terraform plan -input=false -lock-timeout=10m -out=tfplan
terraform apply -input=false -lock-timeout=10m tfplan
```

When the job is finished, compare its plan summary with the one from step 5. If they differ, something changed in between.
Merge nothing else until you know what it was.

At the end of the log, under `Outputs:`, you find `wordpress_url`, the address of your site.

### If a name is already in use

Have the administrator prepare the new group and grant access to it. Keep access to the old group
until it is gone. If the old group is in state, remove the failed site first using the
[removal guide](operations/remove-a-site.md). Then change `site_name` and import the new group. Removal can stop on
`the Resource Group still contains Resources`. The new name replaces the first resource group, and Azure has already put
two resources of its own in it. An Azure administrator deletes the two resources that the error lists, as
[Remove a site](operations/remove-a-site.md#if-the-removal-stops-at-the-resource-group) shows. Then run the job again.

## Step 7: Check the installer, then sign in

First check that nobody else can complete the installation. The site has two addresses, one for the web app and one for its
staging slot, which is a second copy for testing. Use your own names:

```bash
for h in app-example-examplewp01-np app-example-examplewp01-np-staging; do
  body=$(curl -sSL --fail "https://$h.azurewebsites.net/") || { echo "$h: UNREACHABLE, check proves nothing"; continue; }
  printf '%s' "$body" | grep -q 'id="setup"' && echo "$h: INSTALLER OPEN"
done
```

Expect no output. `UNREACHABLE` means that the site did not answer. The first start can take some minutes, so wait and try
again.

> [!CAUTION]
> **If you see `INSTALLER OPEN`, stop both apps now.** Anyone who reaches the installer can become the administrator, run
> code in the web app, and read its database password, storage key and Key Vault secrets. Without `--slot`, only the first
> app stops:
>
> ```bash
> az webapp stop --subscription <nonprod-subscription-id> -g rg-<project_name>-<site_name>-np -n app-<project_name>-<site_name>-np
> az webapp stop --subscription <nonprod-subscription-id> -g rg-<project_name>-<site_name>-np -n app-<project_name>-<site_name>-np --slot staging
> ```
>
> If Azure answers `AuthorizationFailed`, your account cannot stop them. Ask the administrator to run both commands now.
>
> Correct the `WORDPRESS_ADMIN_*` settings and merge. Then run the same two commands with `start` in place of `stop`.

Then read the first password. It is in the Terraform state, so you need the role Storage Blob Data Reader from
[Before you start](#before-you-start). The state also holds the database password, the storage key and the Application Insights
connection string. Give this role only to people who may read those secrets. In `infra/nonprod`, run:

```bash
terraform init -input=false -backend-config=backend.hcl
terraform output -raw wordpress_admin_password
```

Open `<wordpress_url>/wp-admin`. Sign in with the user name that you chose and this password. **Change the password at
once.** The first one stays in the state and in the settings of the web app.

## Step 8: Check the rest

1. In `/wp-admin`, open **Users**. Expect one administrator, you. If you see another one, somebody else completed the
   installation. Treat the site as compromised: [remove it](operations/remove-a-site.md#remove-the-first-test-site) and deploy
   it again.
2. The health check file answers. Azure uses it to decide whether the site works:

   ```bash
   curl -sS -o /dev/null -w '%{http_code}\n' "https://app-example-examplewp01-np.azurewebsites.net/wp-includes/images/blank.gif"
   ```

   Expect `200`. This file also answers on a site with no administrator, so it does not replace the check of step 7.
3. The address in the configuration is the address that Azure gave the web app:

   ```bash
   az webapp show --subscription <nonprod-subscription-id> --resource-group rg-example-examplewp01-np --name app-example-examplewp01-np --query defaultHostName -o tsv
   ```

   Expect your `custom_domain` value, `app-example-examplewp01-np.azurewebsites.net`. If the command fails or prints
   nothing, correct the sign-in or the subscription first. If it prints another name, set `custom_domain` to that name and
   merge again.
4. The two firewalls are as you configured them:

   ```bash
   az keyvault show --subscription <nonprod-subscription-id> --name kv-examplewp01-np9 --query properties.networkAcls.defaultAction -o tsv
   az storage account show --subscription <nonprod-subscription-id> --name sttrexamplewp01np --query networkRuleSet.defaultAction -o tsv
   ```

   Expect `Allow` for the vault and `Deny` for the storage account.

When you no longer need the site, [remove it](operations/remove-a-site.md#remove-the-first-test-site). Azure charges for it
until then.

## Why the configuration looks like this

You do not need this part to finish. Read it before you change a setting.

### The two network inputs

By default, Key Vault and Storage refuse traffic from the public internet. The default of Key Vault stops a first
deployment. The default of Storage does not, and this guide keeps it.

| Setting | Default | What happens with the default | Tighter option |
| --- | --- | --- | --- |
| `key_vault_public_network_access_enabled = true` | `false` | The deployment fails with a 403. Terraform writes three secrets into the vault, and the vault refuses the runner. GitHub's runners have no fixed address that you could allow | If your runner has a fixed address, leave this `false` and set `key_vault_network_acls_ip_rules = ["<runner IP>"]` |
| `storage_network_rules_default_action = "Deny"` | `"Deny"` | Nothing fails. WordPress keeps uploads on the web app's own `/home` storage, and the optional scheduled backup reaches the account through the virtual network | This is already the tighter option |

The site itself is not affected. The web app's subnet is always allowed through both firewalls.

You need `"Allow"` for Storage only if you install a plugin that makes browsers load media directly from the storage
account. Visitors' addresses cannot be put on a list, so with `"Deny"` each image returns 403.

`"Allow"` is then only half of the solution. The account also refuses anonymous reads, and its container is private. No
setting of the modules changes that. The plugin Microsoft Azure Storage for WordPress (version 4.5.2) writes addresses
without a signature, so its media does not load. It is not known whether another plugin writes signed addresses. Do not rely
on a CDN domain and `storage_network_rules_ip_rules` in place of `"Allow"`. See [Media](architecture.md#media) and the
[security model](security-model.md#key-vault-and-storage-deny-public-access-by-default).

### The administrator account

The site is public from the moment it exists. A new WordPress shows its installer to whoever arrives first, and that person
becomes the administrator. An administrator can run code in the web app, which holds the database password and the storage
key and can read the secrets in the vault.

The three `WORDPRESS_ADMIN_*` settings close that gap. On its first start, the container installs WordPress with these
values. Until it is finished, visitors see a holding page. `/wp-admin/install.php` is never public.

The staging slot gets the same settings and uses the same database. The container reads no setting for the title, so the
title of the site starts as "WordPress on Azure".

### The other choices

- `cdn_provider = "direct"` creates no Cloudflare or Front Door resources. Terraform still downloads the Cloudflare and
  `azapi` providers, because the module declares them. They need no configuration here.
- `custom_domain` ends in `.azurewebsites.net`, so you need no DNS record. WordPress uses this address for its own links,
  and it must match the name of the web app. Step 8 checks that.
- `sku_name = "S1"` is the size of the App Service plan. With a plan of its own, the module always creates an autoscale
  setting. Microsoft documents
  [autoscale](https://learn.microsoft.com/en-us/azure/app-service/manage-automatic-scaling) for Standard and higher. It has not
  been tested whether Azure accepts the setting on Basic. To use a Basic plan, [share one plan between
  sites](operations/share-a-plan.md), which creates no autoscale setting by default.
- S1 also gives the site a staging slot. Set `app_service.staging_slot_enabled = false` if you do not want one. The plan then has
  fewer than 34 resources, and step 7 has only one address to check.
- `environment = "nonprod"` chooses smaller defaults: a `B_Standard_B2s` MySQL server, 7 days of database backups that stay
  in one region, and `WP_DEBUG` on. Purge protection of the vault is off and its deleted data is kept for 7 days, so you can
  use the name of a removed vault again at once.
- `mysql_version = "8.4"` is set by this guide. The default of the module is `8.0.21`, which leaves standard support on
  31 January 2027.
- `resource_provider_registrations = "none"` leaves [provider registration](set-up-the-pipeline.md#if-you-turn-off-automatic-registration)
  to the administrator.

## How this configuration was tested

It was planned on Terraform 1.9.8 with `terraform test`, a stand-in for the `azurerm` provider and the modules of release
4.1.1. The plan had 34 resources to add, with the staging slot, its access to the vault and the administrator password among
them. The vault was planned as `Allow` and the storage account as `Deny`.

A plan with a stand-in proves that the configuration is valid, and shows what it creates. **It never contacts Azure, so it
does not prove that Azure accepts it.** The test was not run again at 4.3.0, 5.0.0 or 5.1.0. The
[upgrade notes](upgrading/README.md) say what those releases changed.

## Sources

- `modules/wordpress-site/variables.tf` and `modules/wordpress-site/main.tf`: names, defaults and network rules
- `modules/app-service/main.tf`, `modules/database/main.tf`, `modules/key-vault/main.tf`, `modules/storage/main.tf`
- [Terraform `azurerm` backend](https://developer.hashicorp.com/terraform/language/v1.9.x/backend/azurerm) and
  [dependency lock file](https://developer.hashicorp.com/terraform/language/v1.9.x/files/dependency-lock)
- [`terraform test` and mock providers](https://developer.hashicorp.com/terraform/language/tests/mocking)
- [AzureRM provider: registration of resource providers](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs#resource_provider_registrations)
- [Azure App Service: staging slots](https://learn.microsoft.com/en-us/azure/app-service/deploy-staging-slots)

## Next step

[Check the security settings](security-model.md) of a site before you plan a real one.
