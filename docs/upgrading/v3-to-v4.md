# Version 3 to 4

You must act for release 4.0.0: your configuration must allow azurerm 5. Release 3.1.0, which comes before it, restarts each site once and needs nothing from
you. This page covers both.

## What changes

| Release | What changes | What you do |
| --- | --- | --- |
| 3.1.0 | Two PHP settings get their correct names. The site and its staging slot restart once | Nothing |
| 3.1.0 | New inputs close the SCM site, the deployment address of the web app. They are off by default | Turn them on, as [below](#close-the-scm-site) |
| 4.0.0 | Every module needs azurerm `~> 5.6` | Change your version constraint |
| 4.0.0 | azurerm 5 no longer registers resource providers by itself, and no longer checks locations and providers in the plan | Set three options in the provider block |

No input of the modules changes in 4.0.0. The release does not change purge protection, the retention period or geo-redundant backup.

## Step 1: Allow azurerm 5

Set the same constraint as the modules, in every configuration that calls them. Otherwise `terraform init` finds no version that fits:

```hcl
terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.6"
    }
  }
}
```

## Step 2: Keep the behaviour of azurerm 4

```hcl
provider "azurerm" {
  resource_provider_registrations = "legacy"

  features {
    enhanced_validation {
      locations          = true
      resource_providers = true
    }
  }
}
```

- `resource_provider_registrations = "legacy"` registers the resource providers for you, as before. The new default is `none`. If you have
  `skip_provider_registration`, delete it. It no longer exists.
- The two `enhanced_validation` options find a wrong location or a missing resource provider in the plan. Both are off by default in azurerm 5.

## Step 3: Read the plan, then apply

Run `terraform init -upgrade`, update the lock file, and run `terraform plan` before the first apply. From 3.0.0, expect an update of `app_settings` on the web
app and its slot, with a restart. The release notes do not describe any other change. Stop if the plan destroys or replaces the MySQL server, the storage
account, the web app or the vault.

**After this apply you cannot go back to version 3.** azurerm 5 changes the state in a way that azurerm 4 cannot read. See
[Undo a module upgrade](../deployment-guide.md#undo-a-module-upgrade).

## The two PHP settings

`PHP_MAX_EXECUTION_TIME` becomes `MAX_EXECUTION_TIME`, with the value `120`. `PHP_MAX_INPUT_VARS` becomes `MAX_INPUT_VARS`, with the value `10000`. The container
never read the old names. The new names take effect with the values that the container already used, so PHP behaves as before.

`PHP_MEMORY_LIMIT` was correct and stays at `256M`. The container's own default is 512M. One small plan (1.75 GB) can carry several sites, and with 512M for each PHP
process it runs out of memory sooner. On a bigger plan, raise it in `app_service.extra_app_settings`.

## Close the SCM site

Each web app has a second address, `<app>.scm.azurewebsites.net`, and the staging slot has one too. It is called the SCM site or Kudu. It gives a shell and access to
all files under `/home`. The rules of your CDN do not cover it, and it accepts every address by default.

Allow your own address first, then refuse all others:

```hcl
module "wordpress" {
  source = "github.com/agenticcodingops/azure-wordpress//modules/wordpress-site?ref=v4.1.1"

  # ... existing configuration ...

  app_service_scm_ip_restrictions = [
    { ip_address = "203.0.113.10/32", name = "OperatorHome" },
  ]
  app_service_scm_ip_restriction_default_action = "Deny"

  app_service_ftp_publish_basic_authentication_enabled       = false
  app_service_webdeploy_publish_basic_authentication_enabled = false
}
```

> [!WARNING]
> **`"Deny"` without your own address locks you out of SSH.** You need SSH for `wp` commands and for a manual update of WordPress to a new major version. Terraform still
> works, because it does not use the SCM site.

The last two lines turn off sign-in with a password:

- Set both. With only the second one, FTP stops working, but Azure still reports it as allowed.
- FTP, local Git and deployments from a build service stop working.
- `az webapp ssh` still works, with Azure CLI 2.48.1 or later. The SCM site in a browser works too, if your role includes `Microsoft.Web/sites/publish/Action`. Reader does
  not include it.

[The module reference](../../modules/app-service/README.md#scmkudu-network-posture) explains the two gates in detail.

## Sources

[Changelog](../../CHANGELOG.md), and the release notes of [3.1.0](https://github.com/agenticcodingops/azure-wordpress/releases/tag/v3.1.0) and
[4.0.0](https://github.com/agenticcodingops/azure-wordpress/releases/tag/v4.0.0).

## Next step

[Version 4.0 to 4.1](v4.0-to-v4.1.md).
