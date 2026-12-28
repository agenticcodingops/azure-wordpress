# Example: one site

Deploy a single WordPress site with Cloudflare CDN on Azure.

## Prerequisites

1. Azure subscription with Owner or Contributor access
2. Cloudflare account with a registered domain
3. Terraform >= 1.6.0

## Version Pinning

This example pins module sources to a specific release tag (`?ref=v5.1.0`). To use a different version:

1. Check available versions on the [Releases](https://github.com/agenticcodingops/azure-wordpress/releases) page
2. Update the `?ref=` tag in `main.tf`
3. Run `terraform init -upgrade` to fetch the new version

## Network Access Defaults

From v2.0.0 both Key Vault and Storage **deny public data-plane access by default**. This
example sets both inputs explicitly: the first changes its default, the second keeps it so the
choice is visible rather than implied:

| Input | Why it is set | Tighter alternative |
|---|---|---|
| `key_vault_public_network_access_enabled = true` | Terraform is not a trusted Azure service, so creating the vault's secrets 403s unless the deploying principal can reach it. Hosted CI runners have a rotating egress range that cannot be allow-listed. | `key_vault_network_acls_ip_rules = ["<runner IP>"]` on a self-hosted runner with a stable IP |
| `storage_network_rules_default_action = "Deny"` | The example keeps the default `Deny`. Media stays on the app's `/home` storage by default and a scheduled backup, which this example does not turn on, would reach the account over the VNet integration, so nothing in the default setup meets the firewall. Set `Allow` only if you install a Blob offload plugin that points media URLs at the account's own blob endpoint: **visitors' browsers** then fetch media directly from Azure, from addresses that cannot be allow-listed, and with `Deny` those requests 403. `Allow` removes only that firewall gate: the account also disallows anonymous blob access and the uploads container is private, so an anonymous browser still cannot read a blob. See [Media](../../docs/architecture.md#media) and the [security model](../../docs/security-model.md#key-vault-and-storage-deny-public-access-by-default). | None: `Deny` is the tighter setting. If you add such a plugin, do not rely on a CDN custom domain and `storage_network_rules_ip_rules` instead of `Allow`; see [Media](../../docs/architecture.md#media) |

From v3.0.0, Key Vault purge protection and soft-delete retention default by environment:
`true`/90 in production and `false`/7 in nonprod, so a destroyed nonprod vault's name is
immediately reusable. Both are commented in `main.tf` if you need the old behaviour; see
[the v2 to v3 notes](../../docs/upgrading/v2-to-v3.md) before changing them on
an existing deployment, because they force a vault replacement.

## Quick Start

1. Set `WORDPRESS_ADMIN_USER`, `WORDPRESS_ADMIN_EMAIL` and `WORDPRESS_ADMIN_PASSWORD` in
   `app_service.extra_app_settings` in `main.tf`. Take the password from a `random_password` resource, and add the output
   `wordpress_admin_password`, as [the first guide](../../docs/getting-started.md#step-2-write-the-configuration) does. Never write
   the password itself in a file. The container then installs WordPress itself on first start. Without these settings the installer is
   open on the public custom domain from the moment the apply finishes, and whoever completes it first becomes administrator.

2. Check the configuration. This creates nothing in Azure:
   ```bash
   terraform init
   terraform validate
   ```

   Expect `Success! The configuration is valid`.

3. Deploy it from a pipeline. **Do not run `terraform apply` in this folder.** Terraform would write its state to a file on
   your computer, with the database password and the storage key in plain text. Follow
   [Set up the pipeline](../../docs/set-up-the-pipeline.md). Then, on a new branch, copy `main.tf`, `variables.tf` and `outputs.tf` into its
   `infra/nonprod` folder, in place of the placeholder `main.tf`. Keep `backend.hcl`. Change the copies:

   - Add the line `backend "azurerm" {}` to the `terraform` block.
   - Write `provider "cloudflare" {}` without arguments and delete the variable `cloudflare_api_token`. Give the token to the jobs as
     [Add the Cloudflare tokens](../../docs/deployment-guide.md#add-the-cloudflare-tokens) shows.
   - Delete the line `subscription_id` from `provider "azurerm"`, and the variable `azure_subscription_id`. The workflow already names the
     subscription.
   - Write your values into `variables.tf`, as the `default` of each variable. `custom_domain` and `cloudflare_domain`
     have no default yet, and the plan fails without them.
     `terraform.tfvars.example` shows the form of each value. **Do not use a `terraform.tfvars` file for this.** Git usually ignores such files,
     as in this repository, so your values would not reach the pipeline.
   - If you use `cdn_origin_header_values`, do not write the values in a file, because they are secret. Store them as a GitHub secret, and give
     them to the plan and apply jobs as the environment variable `TF_VAR_cdn_origin_header_values`.

4. [Lock the provider versions](../../docs/getting-started.md#step-3-lock-the-provider-versions) and open a pull request.

## Cost

This example uses an App Service plan of SKU B1 and a MySQL server of SKU B_Standard_B2s. Their prices, with
the date and region they were taken for, are in the [cost guide](../../docs/cost.md). Cloudflare plan fees are
outside that table. This example's Cloudflare settings work on its lowest plan if the zone has no other page rules:
the site creates three, which is all that plan allows per zone. Before you deploy a second site or environment into the
same zone, set `enable_page_rules = false` in its `cloudflare` block. The
[cost guide](../../docs/cost.md#price-table) explains why (note 3).

## SKU Note

With a dedicated plan, the app-service module also creates an autoscale setting on the plan. Microsoft documents
autoscale for Standard tier and up, and whether Azure accepts it on a B1 plan has not been tested. If the apply fails on that setting, use `S1`, or a shared
plan as in [`examples/multi-site`](../multi-site/). See
[The other choices](../../docs/getting-started.md#the-other-choices).

## After the deployment

- Open the `wordpress_admin_url` output (for example `https://blog.example.com/wp-admin`) and sign in with the
  administrator that you set in step 1. [The first guide](../../docs/getting-started.md#step-7-check-the-installer-then-sign-in) shows how to
  read the first password. Change it at once
- Media uploads stay on the app's `/home` storage by default. The module installs no Blob offload plugin; the
  `MICROSOFT_AZURE_*` app settings only let you configure one yourself, and a plugin's unsigned media URLs do
  not load from this module's storage account; see [Media](../../docs/architecture.md#media).
