# Terraform Azure WordPress

[![Validate](https://github.com/agenticcodingops/azure-wordpress/actions/workflows/validate.yml/badge.svg?branch=main)](https://github.com/agenticcodingops/azure-wordpress/actions/workflows/validate.yml?query=branch%3Amain)
[![Terraform Security Scan](https://github.com/agenticcodingops/azure-wordpress/actions/workflows/terraform-scan.yml/badge.svg?branch=main)](https://github.com/agenticcodingops/azure-wordpress/actions/workflows/terraform-scan.yml?query=branch%3Amain)
[![Semgrep](https://github.com/agenticcodingops/azure-wordpress/actions/workflows/semgrep.yml/badge.svg?branch=main)](https://github.com/agenticcodingops/azure-wordpress/actions/workflows/semgrep.yml?query=branch%3Amain)
[![Latest release](https://img.shields.io/github/v/release/agenticcodingops/azure-wordpress?sort=semver)](https://github.com/agenticcodingops/azure-wordpress/releases/latest)

Terraform modules (reusable infrastructure code) that run WordPress on Microsoft Azure. You write one block of settings
per site, called a module call, and Terraform creates the web app, a MySQL database with no public address, a vault for
the secrets, storage, networking and monitoring.

<img src="docs/assets/how-it-works.svg" width="520" alt="You write one module call in main.tf. Terraform then creates these in Azure: a web app that runs WordPress in a Linux container, on its own App Service plan; a staging slot, a second app for testing that shares the database; a MySQL database on a private subnet with no public address; a Key Vault that holds the database password and other secrets; a storage account with one container, closed to public access; monitoring with Application Insights and Log Analytics; and a virtual network, through which the web app reaches the database. By default visitors reach the web app directly, with no CDN, and it is open to every address. You can add Cloudflare or Azure Front Door. The module's alerts and availability tests are off by default.">

> [!WARNING]
> **The defaults are not ready for production.** They favour a first deployment that works over a locked-down one. By
> default the web app and its deployment endpoint (called SCM or Kudu) accept traffic from every address, and no CDN (a
> network that sits between visitors and the site) is in front. Work through
> [Before you go live](#before-you-go-live) before you use a site for real.

## Quick Start

Check a complete configuration on your own machine. You need no Azure account for this, and it creates nothing in Azure.

### Prerequisites

- Git
- [Terraform](https://developer.hashicorp.com/terraform/install) >= 1.6.0. If you use OpenTofu instead, read
  [what CI checks with it](#limits) first.

To deploy, you also need Azure subscriptions, remote state (a shared, protected place for Terraform's records) and a
pipeline (an automated job that runs Terraform). [Set up the pipeline](docs/set-up-the-pipeline.md#before-you-start) lists
what you need for them.
You need a Cloudflare account only if you choose Cloudflare.

### 1. Copy this into `main.tf` in an empty folder

Change `site_name` to a name of your own. Keep the three `WORDPRESS_ADMIN_*` settings: without them, WordPress shows its
installer to the public, and whoever completes it first becomes the administrator.

```hcl
provider "azurerm" {
  resource_provider_registrations = "legacy"
  features {}
}

data "azurerm_client_config" "current" {}

locals {
  project_name = "example"
  site_name    = "examplewp01" # change me: Azure needs some names built from it to be unique
}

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

  # No CDN and no domain of your own: the site uses the address that Azure gives the web app.
  # For evaluation only. The address must match the name the module gives the web app, which
  # ends in "np" for nonprod and "prod" for production.
  cdn_provider  = "direct"
  custom_domain = "app-${local.project_name}-${local.site_name}-np.azurewebsites.net"

  # Opens the vault's firewall to every network, so that a pipeline on a hosted runner can
  # write the secrets. See "Before you go live" for the tighter option.
  key_vault_public_network_access_enabled = true

  # For a new server only: see the MySQL note below.
  database = { mysql_version = "8.4" }

  app_service = {
    sku_name = "S1"

    # Keep these three: they stop a stranger from completing the WordPress installer.
    extra_app_settings = {
      WORDPRESS_ADMIN_USER     = "wpadmin"
      WORDPRESS_ADMIN_EMAIL    = "admin@example.com"
      WORDPRESS_ADMIN_PASSWORD = random_password.wp_admin.result
    }
  }
}
```

> **MySQL version:** `mysql_version = "8.4"` is for a **new** server. On an existing 8.0 server it plans an
> in-place upgrade that cannot be undone. Read
> [Upgrade MySQL to 8.4](docs/operations/mysql-major-version-upgrade.md) first.

### 2. Check it

```bash
terraform init
terraform validate
```

Expect `Success! The configuration is valid`. You may also see a warning about a relative DNS record name. It comes from
the Cloudflare module, which this configuration does not use.

### 3. Deploy it

Do not run `terraform apply` in this folder. Terraform would keep its state, a record of everything it created, in a
local file with the site's passwords in plain text. GitHub deploys the site for you instead:

<img src="docs/assets/from-empty-folder-to-site.svg" width="520" alt="From an empty folder to a running site, in eight steps. On your computer: 1, check the configuration. This needs no Azure account. Once, by an administrator: 2, create the state store. 3, create the sign-in for GitHub. 4, add the workflow. For each site: 5, open a pull request. 6, read the plan. 7, merge, and GitHub creates the site. 8, sign in and change the password.">

You have done step 1. For steps 2 to 4, [set up the pipeline](docs/set-up-the-pipeline.md). For steps 5 to 8,
[deploy a first test site](docs/getting-started.md). That guide has a fuller version of the `main.tf` above. Azure charges for
what a deployment creates: see [Understand the Azure cost](docs/cost.md).

## Features

One call creates:

| Part | What you get |
| --- | --- |
| Web app | Azure App Service on Linux, running Microsoft's WordPress container |
| App Service plan | The servers that the web app runs on: size `P1v3` unless you choose another, scaling between 1 and 5 instances |
| Staging slot | A second app with its own address, for testing changes. It shares the site's database. It needs a Standard or Premium plan, as the default is ([details](modules/wordpress-site/README.md#staging-deployment-slots)) |
| Database | Azure Database for MySQL Flexible Server on a private subnet. You can restore its data to an earlier time |
| Secrets | A Key Vault. The web app reads its secrets with a managed identity (a sign-in that Azure manages) |
| Storage | A storage account with a private container. Uploads stay on the web app's own `/home` storage by default |
| Networking | A virtual network and a private DNS zone, so that only the web app's subnet can reach the database |
| Monitoring | Application Insights, a Log Analytics workspace, logs and metrics from the web app, and metrics from MySQL. MySQL's slow-query and audit logs are off by default |

These are off until you set them:

- [Cloudflare or Azure Front Door](#cdn-options) in front of the site
- the module's [alerts](modules/wordpress-site/README.md#alerting) and
  [availability tests](modules/wordpress-site/README.md#availability-tests)
- [scheduled backups of the web app](modules/wordpress-site/README.md#backup--recovery)
- [database login without a password](modules/wordpress-site/README.md#passwordless-database-access-managed-identity)

Several sites can also [share one App Service plan](docs/operations/share-a-plan.md).

## Architecture

This is one site, and the way a request reaches WordPress. Visitors and administrators use the same HTTPS address. They
reach the web app directly, or through the CDN that you choose. The web app then uses the services below it. Dashed lines
lead to or from parts that work only when you set them up.

```mermaid
%%{init: {"themeVariables": {"fontSize": "20px"}, "flowchart": {"nodeSpacing": 16, "rankSpacing": 30, "padding": 10, "wrappingWidth": 300, "subGraphTitleMargin": {"top": 4, "bottom": 10}}}}%%
flowchart TB
    people(["Visitors and administrators"])

    direct["No CDN (default)<br/>cdn_provider = direct<br/>admits any address"]
    cf["Cloudflare (optional)<br/>cdn_provider = cloudflare<br/>admits Cloudflare only"]
    afd["Azure Front Door (optional)<br/>cdn_provider = azure_front_door<br/>admits your profile only"]

    subgraph rg["Site resource group"]
        subgraph web["App Service plan (own or shared)"]
            direction LR
            app["Web app<br/>WordPress container"]
            slot["Staging slot<br/>S and P plans"]
            slot -->|"swap"| app
        end
        subgraph vnet["Virtual network"]
            direction LR
            subgraph snetapp["App subnet"]
                vi["Outbound traffic"]
            end
            subgraph snetdb["Database subnet"]
                mysql[("MySQL")]
            end
            snetapp -->|"TCP 3306"| snetdb
        end
        kv["Key Vault<br/>secrets"]
        st[("Storage<br/>account")]
        appi["Application<br/>Insights"]
        law["Log Analytics<br/>workspace"]
        dns["Private DNS zone"]
    end

    people -->|"HTTPS"| direct --> web
    people -.->|"HTTPS"| cf -.-> web
    people -.->|"HTTPS"| afd -.-> web
    web -->|"VNet integration"| vnet
    web -->|"managed identity"| kv
    web -->|"web app logs"| law
    web -.->|"telemetry<br/>(optional)"| appi
    web -.->|"backups<br/>(optional)"| st
    appi -->|"stored in"| law
    vnet ---|"name lookup"| dns

    classDef person fill:#57606a,stroke:#8c959f,color:#ffffff
    classDef entry fill:#8a4600,stroke:#d4872c,color:#ffffff
    classDef compute fill:#0a5a9c,stroke:#4493f8,color:#ffffff
    classDef data fill:#1a6b3c,stroke:#3fb950,color:#ffffff
    classDef support fill:#6639a6,stroke:#a371f7,color:#ffffff
    classDef optional stroke-dasharray:6 4
    classDef group fill:none,stroke:#8c959f
    class people person
    class direct,cf,afd entry
    class app,slot,vi compute
    class mysql,st,dns data
    class kv,law,appi support
    class cf,afd optional
    class rg,web,vnet,snetapp,snetdb group
```

What each part is for:

- **`cdn_provider`:** you choose one of the three ways in. `direct`, the default, admits every address. `cloudflare`
  admits only Cloudflare's addresses, which every Cloudflare account shares. `azure_front_door` admits only your own
  Front Door profile, which is created in the site resource group although it is drawn outside.
- **App Service plan:** the servers. The web app keeps uploads on its own `/home` storage. The staging slot is a second
  copy with its own address, for testing a change before you swap it into production. It uses the same network, database
  and vault as the web app, and it needs a Standard (S) or Premium (P) plan, as the default is.
- **Shared plan:** several sites can share one plan. The plan, the web apps and their slots are then in a shared resource
  group, and everything else stays in each site's own group.
- **Virtual network:** MySQL has no public address and accepts connections only from the app subnet. A third subnet, for
  private endpoints, is created but empty. The private DNS zone lets the web app find MySQL by name.
- **Key Vault:** holds the database password and the other secrets. The web app and the slot each have their own managed
  identity, which is an Azure login without a password.
- **Monitoring:** Log Analytics keeps the logs and metrics of the web app and the metrics of MySQL. Application Insights
  gets no request data until WordPress runs a plugin or code that sends it.
- **Storage:** a private container. Nothing is written to it until you turn on backups of the web app or set up an upload
  plugin. The slot is not backed up.

Not drawn: the web app and the slot each have a deployment endpoint (SCM or Kudu). It skips the CDN and is
[open to every address by default](docs/security-model.md#scm-is-open-by-default).

The architecture page has the detailed diagrams: [deployment order](docs/architecture.md#deployment-order), request flow
through [Cloudflare](docs/architecture.md#request-flow-cloudflare) and
[Front Door](docs/architecture.md#request-flow-azure-front-door), [secrets](docs/architecture.md#secrets),
[network](docs/architecture.md#network) and [monitoring](docs/architecture.md#monitoring).

## Limits

- **It builds infrastructure, not a finished website.** You bring the remote state, the pipeline, the theme, the plugins
  and the content.
- **It cannot send email as deployed.** Password resets and notifications fail until you set up a
  [mail relay](#outbound-email-smtp-relay).
- **Not proven on live Azure.** This repository has no record of anyone applying the v5.1.0 getting-started
  configuration to Azure. That configuration was planned at an earlier release with a stand-in that never contacts
  Azure ([test record](docs/getting-started.md#how-this-configuration-was-tested)).
- **CI tests Terraform.** CI, the automatic checks on each change, runs the test suites on Terraform and does not deploy
  a site. It also runs `init` and `validate` with OpenTofu. It does not run the test suites on OpenTofu, because most of
  them do not pass there yet, and nobody has recorded a deployment with it.

See [Limits](docs/site/limits.md) for the longer list, and [open questions](docs/site/gaps.md) for what is not known.

## Before you go live

Several defaults favour a working first deployment over a locked-down one. Each is documented, and none is changed for
you. Review at least:

- **WordPress installer.** Set `WORDPRESS_ADMIN_USER`, `WORDPRESS_ADMIN_EMAIL` and `WORDPRESS_ADMIN_PASSWORD` before the
  first apply. Without them, whoever completes the public installer first becomes the administrator
  ([The administrator account](docs/getting-started.md#the-administrator-account)).
- **Origin access.** `cdn_provider` defaults to `"direct"`, which admits every address. Set it to `"cloudflare"` or
  `"azure_front_door"`, and the web app (the origin) admits only that CDN. Cloudflare's address ranges are shared by
  every Cloudflare account, so other accounts can still reach it. To accept only your own Cloudflare zone, add a
  Cloudflare request-header transform rule and set `app_service.cdn_origin_header_name` and `cdn_origin_header_values`
  ([The default `cdn_provider` admits everyone](docs/security-model.md#the-default-cdn_provider-admits-everyone),
  [Binding the origin to one CDN account](docs/security-model.md#binding-the-origin-to-one-cdn-account)).
- **SCM (Kudu).** The app's and the slot's SCM endpoints admit all addresses by default. Add your addresses to
  `app_service_scm_ip_restrictions` and set `app_service_scm_ip_restriction_default_action = "Deny"`
  ([SCM is open by default](docs/security-model.md#scm-is-open-by-default)).
- **Key Vault firewall.** The module closes it by default, but the Quick Start opens it to every network. If your
  pipeline runs from a fixed address, remove that line and set `key_vault_network_acls_ip_rules` instead
  ([The two network inputs](docs/getting-started.md#the-two-network-inputs)).
- **Publishing credentials.** FTP and Web Deploy basic authentication are on by default; turn them off if your
  deployment does not need them ([SCM plane](docs/security-model.md#scm-plane)).
- **MySQL transport.** `require_secure_transport` is `OFF` unless you set `mysql_require_secure_transport = true`
  ([MySQL connections do not require TLS](docs/security-model.md#mysql-connections-do-not-require-tls)).
- **Custom-domain certificate.** With `cdn_provider = "direct"` and a custom domain of your own, the module binds
  the host name without a certificate; bind one yourself
  ([A certificate for the custom domain](docs/security-model.md#a-certificate-for-the-custom-domain)).
- **Terraform state.** State holds the generated secrets in plain text; protect it as you would the secrets
  ([Terraform state holds generated secrets](docs/security-model.md#terraform-state-holds-generated-secrets)).

The [security model](docs/security-model.md#at-a-glance) lists every control, its default and whether you must act.

## Where to go next

| You want to | Read |
| --- | --- |
| Set up the pipeline, once | [Set up the pipeline](docs/set-up-the-pipeline.md) |
| Deploy a first, non-production site | [Deploy a first test site](docs/getting-started.md) |
| Run production, with an approval step | [Prepare for production](docs/deployment-guide.md) |
| Start from a Cloudflare or a multi-site configuration | [Examples](examples/) |
| Estimate the cost | [Understand the Azure cost](docs/cost.md) |
| See how the parts connect | [How it fits together](docs/architecture.md) and the [decision records](docs/adr/README.md) |
| Check what is open and what is closed | [Check the security settings](docs/security-model.md) |
| Back up, restore, rotate secrets or fix a site | [Look after your sites](docs/operations/README.md) |
| Protect the WordPress admin pages | [Build a sign-in check for the administration pages](docs/patterns/wp-admin-protection.md) |
| Move to a newer release | [Which notes to read](docs/upgrading/README.md) |
| Look up a setting | [`wordpress-site` inputs](modules/wordpress-site/README.md#inputs) |
| Compare with Azure Verified Modules (Microsoft's own) | [Assessment, module by module](docs/avm-adoption-assessment.md) |

The [documentation index](docs/README.md) lists every guide. The rest of this page is reference.

## Modules

| Module | Description |
|--------|-------------|
| [wordpress-site](modules/wordpress-site/) | Complete WordPress deployment composition |
| [shared-infrastructure](modules/shared-infrastructure/) | Shared App Service Plan for multi-site |
| [app-service](modules/app-service/) | Azure App Service for WordPress |
| [database](modules/database/) | Azure MySQL Flexible Server |
| [storage](modules/storage/) | Storage account: private uploads container, backup target |
| [key-vault](modules/key-vault/) | Azure Key Vault for secrets |
| [networking](modules/networking/) | VNet and subnets |
| [dns-zones](modules/dns-zones/) | Private DNS zones |
| [cloudflare](modules/cloudflare/) | Cloudflare DNS and CDN |
| [front-door](modules/front-door/) | Azure Front Door CDN + WAF |
| [monitoring](modules/monitoring/) | Standalone Application Insights and alerts. `wordpress-site` does not call it |

### Module Composition

- Your configuration calls `wordpress-site` once per site, and `shared-infrastructure` once if sites share a plan.
- `wordpress-site` calls `networking` and `dns-zones` (Layer 1), then `database`, `storage`, `key-vault` and
  `app-service` (Layer 2). It also calls `front-door` (with `cdn_provider = "azure_front_door"` and
  `front_door.enabled`, default true) or `cloudflare` (with `cdn_provider = "cloudflare"` and
  `cloudflare.enabled = true`; the default is false). Front Door and the Cloudflare DNS records wait for the web app.
- `wordpress-site` creates Log Analytics, Application Insights, diagnostic settings, alerts and the action group
  itself. `monitoring` is a standalone module that it does not call.

The order, and the reason for it, is in [Deployment order](docs/architecture.md#deployment-order).

## CDN Options

A CDN sits between visitors and your site. `cdn_provider` chooses one, and only one is created.

| `cdn_provider` | Web application firewall (WAF) | Certificate for visitors |
| --- | --- | --- |
| `direct` (default) | None | Azure's own, on the `*.azurewebsites.net` name only. For a custom domain, bind your own ([TLS settings](docs/security-model.md#tls-settings)) |
| `cloudflare`, with `cloudflare.enabled = true` | What your Cloudflare plan provides. Do not rely on the module's `enable_waf` rules yet ([details](docs/security-model.md#waf-rules-beyond-what-the-cdn-plan-provides)) | Cloudflare's |
| `azure_front_door` | Included. It runs in blocking mode in production and in detection mode, which only logs, in nonprod, unless you set `front_door.waf_mode`. It needs the Premium tier, which is the default | A managed certificate |

The [cost guide](docs/cost.md) compares what they cost.

## Custom Secrets

The composition module stores three secrets of its own in the site's Key Vault
(`db-password`, `storage-key`, `appinsights-connection`; `storage-key` can be switched off, see
[below](#retiring-the-storage-key-secret)). Consumers can add their own
through `extra_secrets`, and surface them to WordPress as Key Vault references through
`extra_secret_app_settings`:

```hcl
module "wordpress_site" {
  source = "github.com/agenticcodingops/azure-wordpress//modules/wordpress-site?ref=v5.1.0"

  # ... other configuration ...

  extra_secrets = {
    "smtp-password" = var.smtp_relay_password
  }

  extra_secret_app_settings = {
    "SMTP_PASSWORD" = "smtp-password"
  }
}
```

The module resolves `smtp-password` to
`@Microsoft.KeyVault(SecretUri=https://<vault>/secrets/smtp-password)` internally and applies
it to both the production app and the staging slot. Both managed identities already hold
`Get`/`List` on secrets at vault scope, so nothing else is needed.

Build the reference inside the module rather than in your own configuration: doing it
consumer-side needs the module's `key_vault_uri` output fed back into that same module's
input, which Terraform rejects as a self-referential cycle. The
`key_vault_secret_versionless_uris` output is available if you need the URIs elsewhere.

Module-owned secret names always win on collision, so `extra_secrets` cannot clobber the
database password. Keys must be known at plan time.

### Retiring the `storage-key` secret

`storage-key` holds the storage account's primary access key. Its only reader in this module is the
`MICROSOFT_AZURE_ACCOUNT_KEY` app setting, which exists so an operator can install a Blob offload plugin;
the image installs none. If you do not use one, set both switches to stop writing the secret and to take the
key out of the app's environment:

```hcl
  app_service_storage_plugin_app_settings_enabled = false
  storage_key_secret_enabled                      = false
```

`storage_key_secret_enabled` defaults to `true`, so an upgrade plans no change. Setting it to `false` while
`app_service_storage_plugin_app_settings_enabled` is still `true` fails at plan, because that setting is a Key
Vault reference to the secret. On an existing site, `false` deletes the secret from the vault. That is a
data-plane delete, which a `CanNotDelete` lock does not block, so no lock change is needed; whether the secret
stays recoverable depends on the vault's purge protection (see the
[upgrade guide](docs/upgrading/v4.1.1-to-v4.3.0.md)). The account's shared-key access is unchanged, and the scheduled backup SAS is
derived from the account key directly, not from this secret.

## Outbound Email (SMTP relay)

**WordPress on App Service cannot send mail out of the box.** Azure blocks outbound port 25
on all App Service plans, and the Linux WordPress container has no mail server, so `wp_mail()` fails
silently, taking password resets, comment notifications and order confirmations with it.

Use an authenticated relay on port 587 and an SMTP plugin (WP Mail SMTP, Post SMTP, or
`WP_MAIL_SMTP` constants). Keep the password in Key Vault rather than in `wp-config.php` or
the plugin's database row:

```hcl
extra_secrets = {
  "smtp-password" = var.smtp_relay_password # e.g. a Google Workspace relay credential
}

app_service = {
  extra_app_settings = {
    "SMTP_HOST"       = "smtp-relay.gmail.com"
    "SMTP_PORT"       = "587"
    "SMTP_SECURE"     = "tls"
    "SMTP_AUTH"       = "true"
    "SMTP_USERNAME"   = "wordpress@example.com"
    "SMTP_FROM"       = "wordpress@example.com"
    "SMTP_FROM_NAME"  = "Example Site"
  }
}

extra_secret_app_settings = {
  "SMTP_PASSWORD" = "smtp-password"
}
```

Notes:

- **Port 25 is blocked and will not be unblocked.** Relays that only accept 25 will not work.
- The exact setting names depend on which SMTP plugin you use. The module passes them
  through unchanged and does not interpret them.
- Google Workspace SMTP relay additionally requires the sending domain to be authorised in
  the Workspace admin console; allow-listing by IP is impractical because App Service
  outbound IPs change when the plan scales.
- Add SPF/DKIM records for the relay to your DNS or mail will land in spam.

## Environment-aware Defaults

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
> [Version 2 to 3](docs/upgrading/v2-to-v3.md).

Production copies database backups to another Azure region. If backups must stay in one region, set
`database.geo_redundant_backup = false` before the first apply.

Backups of the web app's files are separate and off by default: see
[Backup & Recovery](modules/wordpress-site/README.md#backup--recovery). The `storage` input holds the settings for
blob versioning, soft delete and lifecycle rules; its defaults are in the
[`wordpress-site` inputs](modules/wordpress-site/README.md#inputs).

## Requirements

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

### Pinning to a Version

Always pin module references to a specific version tag to prevent unexpected changes:

```hcl
module "wordpress" {
  source = "github.com/agenticcodingops/azure-wordpress//modules/wordpress-site?ref=v5.1.0"
  # ...
}
```

Available versions are listed on the [Releases](https://github.com/agenticcodingops/azure-wordpress/releases) page.

### Upgrading

See [Which notes to read](docs/upgrading/README.md).

### Version Guarantees

| Version Change | Guarantee |
|---|---|
| **PATCH** (v1.0.0 → v1.0.1) | Bug fixes only. No input/output changes. Safe to upgrade. |
| **MINOR** (v1.0.0 → v1.1.0) | New features with backward compatibility. Existing configs work unchanged. |
| **MAJOR** (v1.0.0 → v2.0.0) | Breaking changes. Review CHANGELOG and update your configuration. |

The v4.1.0 image-default exception is in [Version 4.0 to 4.1](docs/upgrading/v4.0-to-v4.1.md).

## Contributing

Contributions are welcome! Please read our [contributing guidelines](CONTRIBUTING.md) before submitting PRs.

## License

Apache License 2.0 - see [LICENSE](LICENSE) for details.
