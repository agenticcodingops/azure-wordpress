# Overview

## Status

Release 5.1.0 is the version in [`.release-please-manifest.json`](../../.release-please-manifest.json). A consumer calls `modules/wordpress-site` once per site. With the variable defaults, that call creates a Linux WordPress web app on a P1v3 plan, a staging slot, a MySQL Flexible Server on a delegated subnet, a storage account, Key Vault, a virtual network and private DNS zone, Application Insights, a Log Analytics workspace, and diagnostic settings for the web app and MySQL. It does not create a CDN, an alert rule, or an availability test.

## Install

There is no single installer. Getting started documents the module source a newcomer pins, and the first command they run from `infra/nonprod` after writing that configuration ([the configuration](../getting-started.md#step-2-write-the-configuration), [step 3](../getting-started.md#step-3-lock-the-provider-versions)):

```hcl
source = "github.com/agenticcodingops/azure-wordpress//modules/wordpress-site?ref=v5.1.0"
```

```bash
terraform init -backend=false
```

The `5.1.0` pin matches [`.release-please-manifest.json`](../../.release-please-manifest.json).

## Lifecycle coverage

| Stage | What this repository covers |
| --- | --- |
| Research | Nothing. This repository does not gather or rank sources. |
| Plan | Examples and the deployment guide show a root configuration. The repository does not produce a plan for the operator. |
| Build | No application build. The web app runs the Microsoft WordPress container image. |
| Test | CI validates the modules. It does not test a deployed WordPress site. The recorded getting-started plan is a mock and does not call Azure. |
| Deploy | A consumer applies `modules/wordpress-site`. This repository does not run that apply. |
| Platform | One call creates the resources under [What one call deploys](#what-one-call-deploys). A CDN is not part of the default call. |
| Observe | Diagnostic settings for the web app and MySQL are part of the default call. Alert rules and availability tests are not. |

## What one call deploys

One call to `modules/wordpress-site` creates the site resource group (`modules/wordpress-site/main.tf`, `azurerm_resource_group.main`), then calls `networking`, `dns_zones`, `database`, `storage`, `key_vault` and `app_service` with no `count`. The database module sets `delegated_subnet_id` and `private_dns_zone_id` and does not set a public network access argument (`modules/database/main.tf`). The default app SKU is `P1v3`, so the staging slot is created unless `app_service.staging_slot_enabled` is false or the SKU is not S\* or P\* (`modules/wordpress-site/main.tf`, `effective_sku` and `staging_slot_enabled`).

The same call creates Application Insights with no `count`, a Log Analytics workspace unless `monitoring.log_analytics_workspace_id` is set, and diagnostic settings for the web app and the MySQL server (`azurerm_monitor_diagnostic_setting.app_service` and `azurerm_monitor_diagnostic_setting.mysql`).

`cdn_provider` defaults to `direct` (`modules/wordpress-site/variables.tf`). Cloudflare resources are created only when `cdn_provider` is `cloudflare` and `cloudflare.enabled` is true. Front Door resources are created only when `cdn_provider` is `azure_front_door` and `front_door.enabled` is true. The default call creates neither (`modules/wordpress-site/main.tf`, `cf_config` and `fd_config`).

The three baseline metric alerts exist only when `alert_recipients` or `extra_action_group_ids` is non-empty. Both default to empty, so a default call creates no alert rule (`modules/wordpress-site/main.tf`, `count = local.has_alert_route`). `availability_tests` defaults to `{}` and creates nothing until the map has entries (`modules/wordpress-site/variables.tf`). `app_service_backup_enabled` defaults to false.

The diagrams are in [How it works](how-it-works.md).

The repository README lists the parts one call creates (web app, staging slot, database, secrets, storage, networking and monitoring) and, separately, what is off until it is set: a CDN, alerts, availability tests, scheduled web app backups and passwordless database login ([repository README](../../README.md#features)). The code behind that list is under [What one call deploys](#what-one-call-deploys).

This repository is for operators who deploy one or more WordPress sites with Terraform on Azure ([architecture](../architecture.md#at-a-glance)). CI tests Terraform. It also runs `init` and `validate` with OpenTofu, but not the test suites, because most of them do not pass there yet. No deployment with OpenTofu is recorded ([repository README](../../README.md#limits)).
Its smallest documented deployment is for an evaluation or non-production site, while its production guide is for teams using remote state, CI and approval-controlled production deployment ([getting started](../getting-started.md), [deployment guide](../deployment-guide.md)).

The `wordpress-site` composition module creates one site and calls modules for networking, private DNS, MySQL, storage, Key Vault and App Service. A CDN module runs only for the provider switch described above. Monitoring resources that the default call creates are Application Insights, the Log Analytics workspace, and the web app and MySQL diagnostic settings ([architecture](../architecture.md#deployment-order)).
The CDN choice is Cloudflare, Azure Front Door, or direct access, and direct is the default ([architecture](../architecture.md#at-a-glance)).
WordPress runs in a Linux App Service container. The database module places MySQL Flexible Server on a delegated subnet with a private DNS zone and does not set a public network access argument. The resource's Checkov skip comment says public network access is off for that reason. This page did not re-check that comment against a plan or the provider API ([architecture](../architecture.md#at-a-glance)).
The module can also configure a staging slot, scheduled App Service backup, availability tests, and alerts ([repository README](../../README.md#features)), database backup retention and geo-redundancy ([environment-aware defaults](../reference/defaults-and-versions.md#environment-aware-defaults)), and more diagnostic settings ([site module README](../../modules/wordpress-site/README.md#diagnostic-settings)).

The stages this repository actually feeds are Deploy, Platform and Observe, as [Lifecycle coverage](#lifecycle-coverage) sets out. Consumers declare infrastructure, review Terraform plans, apply through their own CI, and then use the runbooks for deployment, upgrades, backup and restore, alerting, secret rotation, image changes and troubleshooting ([deployment guide](../deployment-guide.md#how-the-pipeline-runs), [operations index](../operations/README.md)).
The repository does not manage WordPress content, install a media-offload plugin, create the Terraform backend, or configure every security control for the operator ([architecture](../architecture.md#what-the-composition-does-not-create), [security model](../security-model.md#what-the-module-does-not-cover)).
