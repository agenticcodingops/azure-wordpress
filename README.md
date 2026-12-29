# Terraform Azure WordPress

[![Validate](https://github.com/agenticcodingops/azure-wordpress/actions/workflows/validate.yml/badge.svg?branch=main)](https://github.com/agenticcodingops/azure-wordpress/actions/workflows/validate.yml?query=branch%3Amain)
[![Terraform Security Scan](https://github.com/agenticcodingops/azure-wordpress/actions/workflows/terraform-scan.yml/badge.svg?branch=main)](https://github.com/agenticcodingops/azure-wordpress/actions/workflows/terraform-scan.yml?query=branch%3Amain)
[![Semgrep](https://github.com/agenticcodingops/azure-wordpress/actions/workflows/semgrep.yml/badge.svg?branch=main)](https://github.com/agenticcodingops/azure-wordpress/actions/workflows/semgrep.yml?query=branch%3Amain)
[![Latest release](https://img.shields.io/github/v/release/agenticcodingops/azure-wordpress?sort=semver)](https://github.com/agenticcodingops/azure-wordpress/releases/latest)

Terraform modules (reusable infrastructure code) that run WordPress on Microsoft Azure. You write one block of settings
per site, called a module call, and Terraform creates the web app, a MySQL database with no public address, a vault for
the secrets, storage, networking and monitoring.

> [!WARNING]
> **The defaults are not ready for production.** They make a first deployment easy. They do not lock the site
> down. By default, every address can reach the web app and its deployment endpoint (called SCM or Kudu). Work through
> [Before you go live](#before-you-go-live) before you use a site for real.

## Features

| Part | What one call creates |
| --- | --- |
| Web app | Azure App Service on Linux, running Microsoft's WordPress image. Uploads stay on its own `/home` storage by default |
| App Service plan | The servers for the web app: size `P1v3` unless you choose another, scaling between 1 and 5 instances. Several sites can [share one plan](docs/operations/share-a-plan.md) |
| Staging slot | A second app with its own address, for testing changes. It shares the site's database. It needs a Standard or Premium plan, as the default is ([details](modules/wordpress-site/README.md#staging-deployment-slots)) |
| Database | Azure Database for MySQL Flexible Server on a private subnet. You can restore its data to an earlier time |
| Secrets | A Key Vault. The web app reads its secrets with a managed identity (a sign-in that Azure manages) |
| Storage | A storage account with a private container, which is a folder for files. Nothing is written to it until you turn on backups or add an upload plugin |
| Networking | A virtual network and a private DNS zone, so that only the web app's subnet can reach the database |
| Monitoring | Application Insights, a Log Analytics workspace, logs and metrics from the web app, and metrics from MySQL. MySQL's slow-query and audit logs are off by default |

These are off until you set them: Cloudflare or Azure Front Door in front of the site,
[alerts](modules/wordpress-site/README.md#alerting), [availability tests](modules/wordpress-site/README.md#availability-tests),
[scheduled backups of the web app](modules/wordpress-site/README.md#backup--recovery) and
[database login without a password](modules/wordpress-site/README.md#passwordless-database-access-managed-identity).

## Architecture

This is one site, and the way a request reaches WordPress. You choose one of the three ways in with `cdn_provider`. A CDN is
a network between visitors and the site. Dashed lines lead to or from parts that work only when you set them up.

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

Not drawn: the web app and the slot each have a deployment endpoint (SCM or Kudu), which skips the CDN.
[How it fits together](docs/architecture.md) explains each part and has the detailed diagrams.

## Quick Start

Check a complete configuration on your own computer. You need no Azure account for this, and it creates nothing in Azure.

### Prerequisites

<a name="requirements"></a>You need Git and [Terraform](https://developer.hashicorp.com/terraform/install) >= 1.6.0. If you use OpenTofu instead, read
[what CI checks with it](#limits) first. Terraform downloads the providers, its plugins for Azure and other services.
[Requirements](docs/reference/defaults-and-versions.md#requirements) lists the version of each one.

| Name | Version |
| --- | --- |
| terraform | >= 1.6.0 |
| azurerm, the provider for Azure | ~> 5.6 |

To deploy later, you also need [Azure subscriptions and a pipeline](docs/set-up-the-pipeline.md#before-you-start), which is
an automated job that runs Terraform. You need a Cloudflare account only if you choose Cloudflare.

### 1. Copy this into `main.tf` in an empty folder

Change `site_name` to a name of your own: 2 to 22 lowercase letters, numbers and hyphens. Start with a letter, and do not
end with a hyphen. Keep the three `WORDPRESS_ADMIN_*` settings: without them, WordPress shows its installer to the public,
and whoever completes it first becomes the administrator.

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
  environment  = "nonprod" # a test environment; the other value is "production"
  location     = "eastus"
  tenant_id    = data.azurerm_client_config.current.tenant_id

  # For evaluation only: no CDN, and Azure's own address for the web app. It must match the name
  # of the web app, which ends in "np" for nonprod and "prod" for production.
  cdn_provider  = "direct"
  custom_domain = "app-${local.project_name}-${local.site_name}-np.azurewebsites.net"
  # Opens the vault's firewall to every network, so that a hosted pipeline can write the secrets.
  key_vault_public_network_access_enabled = true
  # For a new server only. On an 8.0 server it plans an upgrade that cannot be undone.
  database = { mysql_version = "8.4" }

  app_service = {
    sku_name = "S1"
    extra_app_settings = {
      WORDPRESS_ADMIN_USER     = "wpadmin"
      WORDPRESS_ADMIN_EMAIL    = "admin@example.com"
      WORDPRESS_ADMIN_PASSWORD = random_password.wp_admin.result
    }
  }
}
```

If you already have a MySQL 8.0 server, read [Upgrade MySQL to 8.4](docs/operations/mysql-major-version-upgrade.md) first.

### 2. Check it

In that folder, run:

```bash
terraform init
terraform validate
```

Expect `Success! The configuration is valid`. You may also see a warning about a relative DNS record name. It comes from
the Cloudflare module, which this configuration does not use. The folder then takes about 900 MB on your disk, almost all
of it providers. You can delete it afterwards.

### 3. Deploy it

Do not run `terraform apply` in this folder. Terraform would keep its state, a record of everything it created, in a
local file with the site's passwords in plain text. Instead, let a pipeline deploy it:

1. [Understand the Azure cost](docs/cost.md): Azure charges for what a deployment creates.
2. [Set up the pipeline](docs/set-up-the-pipeline.md) once.
3. [Deploy a first test site](docs/getting-started.md).

## Limits

| Limit | What it means |
| --- | --- |
| Not a finished website | You bring a protected place for the Terraform state, the pipeline, the theme, the plugins and the content |
| No email as deployed | Password resets and notifications fail until you set up a [mail relay](docs/reference/outbound-email.md), a service that sends email for the site |
| Not proven on live Azure | This repository has no record of anyone applying the v5.1.0 getting-started configuration to Azure. That configuration was planned at an earlier release with a stand-in that never contacts Azure ([test record](docs/getting-started.md#how-this-configuration-was-tested)) |
| CI tests Terraform | CI, the automatic checks on each change, runs the test suites on Terraform and does not deploy a site. With OpenTofu it runs only `init` and `validate`, because most of the test suites do not pass there yet. Nobody has recorded a deployment with OpenTofu |

[Limits](docs/site/limits.md) has the longer list, and [open questions](docs/site/gaps.md) says what is not known.

## Before you go live

Each of these needs an action or a decision from you. The [security model](docs/security-model.md#at-a-glance) lists every control.

| Subject | What to do |
| --- | --- |
| WordPress installer | Set the three `WORDPRESS_ADMIN_*` settings [before the first apply](docs/getting-started.md#the-administrator-account) |
| Access to the site | [Choose a CDN](docs/deployment-guide.md#step-2-choose-the-cdn): Cloudflare or Azure Front Door. The web app then admits only that CDN. For Cloudflare, set `cdn_provider = "cloudflare"` and also `cloudflare.enabled = true`: without the second setting, the module creates no DNS records. All Cloudflare accounts share the same addresses, so also [accept only your own zone](docs/security-model.md#binding-the-origin-to-one-cdn-account), which is your domain in Cloudflare |
| SCM (Kudu) | Add your addresses to `app_service_scm_ip_restrictions` and set `app_service_scm_ip_restriction_default_action = "Deny"` ([SCM plane](docs/security-model.md#scm-plane)) |
| Key Vault firewall | The module closes it, but the example above opens it to every network. If your pipeline has a fixed address, [allow only that address](docs/getting-started.md#the-two-network-inputs) |
| Publishing passwords | Basic authentication for FTP and Web Deploy is on. [Turn it off](docs/security-model.md#scm-plane) if your deployment does not need it |
| MySQL connections | The server accepts connections without TLS until you set [`mysql_require_secure_transport = true`](docs/security-model.md#mysql-connections-do-not-require-tls) |
| Certificate | With `cdn_provider = "direct"` and a domain of your own, [bind a certificate yourself](docs/security-model.md#a-certificate-for-the-custom-domain) |
| Terraform state | It holds the generated secrets in plain text. [Protect it](docs/security-model.md#terraform-state-holds-generated-secrets) as you would the secrets |

## Where to go next

Next page for a new site: [Understand the Azure cost](docs/cost.md). The [documentation index](docs/README.md) has the full
reading order.

| You want to | Read |
| --- | --- |
| Run production, with an approval step | [Prepare for production](docs/deployment-guide.md) |
| Start from a complete example | [One site with Cloudflare](examples/basic-site/README.md) or [several sites on one plan](examples/multi-site/README.md) |
| <a name="cdn-options"></a>Choose between Cloudflare, Front Door and no CDN | [Choose the CDN](docs/deployment-guide.md#step-2-choose-the-cdn) |
| <a name="module-composition"></a><a name="modules"></a>Look up a module or a setting | [Modules](docs/architecture.md#modules) and [`wordpress-site` inputs](modules/wordpress-site/README.md#inputs) |
| <a name="environment-aware-defaults"></a>See what a production site and a test site (`nonprod`) get by default | [Environment-aware defaults](docs/reference/defaults-and-versions.md#environment-aware-defaults) |
| <a name="versioning"></a><a name="pinning-to-a-version"></a><a name="upgrading"></a><a name="version-guarantees"></a>Pin a version, and see what a release can change | [Versioning](docs/reference/defaults-and-versions.md#versioning) |
| <a name="custom-secrets"></a><a name="retiring-the-storage-key-secret"></a>Add your own secrets, or stop storing the storage key | [Secrets in the site's Key Vault](docs/reference/secrets.md) |
| <a name="outbound-email-smtp-relay"></a>Send email | [Send email from WordPress](docs/reference/outbound-email.md) |
| Run, repair or upgrade a site | [Look after your sites](docs/operations/README.md) and the [upgrade notes](docs/upgrading/README.md) |

Contributions are welcome: read [CONTRIBUTING.md](CONTRIBUTING.md) first. License: [Apache License 2.0](LICENSE).
