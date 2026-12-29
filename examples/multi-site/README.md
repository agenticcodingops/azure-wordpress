# Example: several sites

Run several WordPress sites on one App Service plan. You pay for the plan once.

## Architecture

```mermaid
flowchart TB
    subgraph shared["Shared resource group"]
        plan["One App Service plan"]
        plan --> w1["Web app: main-site"]
        plan --> w2["Web app: blog"]
        plan --> w3["Web app: docs"]
    end
    w1 --> r1["Resource group of main-site<br/>MySQL, Key Vault, storage, network"]
    w2 --> r2["Resource group of blog<br/>MySQL, Key Vault, storage, network"]
    w3 --> r3["Resource group of docs<br/>MySQL, Key Vault, storage, network"]
```

With a Standard or Premium plan, each web app also has a staging slot in the shared group.

## Cost Comparison

A shared plan is paid once; each site still pays for its own MySQL server, storage, Key Vault and DNS zone. The
[cost guide](../../docs/cost.md#2-estimate-a-shared-plan) compares dedicated and shared plans for three sites,
with dated prices.

## Cloudflare Page Rules

Every site creates three Cloudflare page rules, and their URLs are built from the zone's domain, so they match every
host in the zone. Cloudflare's lowest plan allows three page rules per zone, so this example's three sites in one
zone make the second site's apply fail on that plan. One site should hold the rules. The
`cloudflare` block in `main.tf` is shared by every site, so add `enable_page_rules = each.key == "main-site"` to it,
with the `sites` key of the site you choose, and not a plain `true` or `false`. Removing that site removes
the rules for all three. See note 3 of the [cost guide](../../docs/cost.md#price-table).

## Version Pinning

This example pins module sources to a specific release tag (`?ref=v5.1.0`). To use a different version:

1. Check available versions on the [Releases](https://github.com/agenticcodingops/azure-wordpress/releases) page
2. Update the `?ref=` tag for **both** `shared-infrastructure` and `wordpress-site` modules in `main.tf`
3. Run `terraform init -upgrade` to fetch the new version

> Always use the same version tag for both modules.

## Network Access Defaults

From v2.0.0 Key Vault and Storage deny public data-plane access by default, so this example
sets `key_vault_public_network_access_enabled = true` and
`storage_network_rules_default_action = "Allow"` on every site. Without the first, the first
apply 403s creating vault secrets. The storage firewall defaults to `Deny`; `Allow` removes only
that gate for browsers that fetch media from the blob endpoint, because the account also
disallows anonymous blob access and the uploads container is private. Media stays on each app's
`/home` storage by default; see [Media](../../docs/architecture.md#media). Both inputs are
applied per site inside the `for_each`, so every site in `var.sites` gets them. See
[`examples/basic-site/README.md`](../basic-site/README.md#network-access-defaults) for the
rationale and the tighter IP-allow-list alternative.

From v3.0.0 Key Vault purge protection and soft-delete retention default by environment
(`true`/90 production, `false`/7 nonprod). Because these are applied per site, adopting
v3.0.0 on an existing **nonprod** multi-site deployment replaces **every** site's vault, and
each one needs its `key_vault_name_suffix` bumped, or both inputs pinned to `true`/`90`.

## Usage

1. Set `WORDPRESS_ADMIN_USER`, `WORDPRESS_ADMIN_EMAIL` and `WORDPRESS_ADMIN_PASSWORD` in
   `app_service.extra_app_settings` in `main.tf`, so no site leaves the WordPress installer open to whoever reaches it first. Take
   the password from a `random_password` resource, as [the first guide](../../docs/getting-started.md#step-2-write-the-configuration)
   does, and never write the password itself in a file. Every site shares that block. To give each site its own password, put
   `for_each = var.sites` in the `random_password` resource, and read it with
   `random_password.wp_admin[each.key].result`. The output is then a map:

   ```hcl
   output "wordpress_admin_passwords" {
     value     = { for name, password in random_password.wp_admin : name => password.result }
     sensitive = true
   }
   ```

   After the deployment, `terraform output -json wordpress_admin_passwords` shows them, to somebody who
   [may read the state](../../docs/getting-started.md#step-7-check-the-installer-then-sign-in).

2. Check the configuration. This creates nothing in Azure:
   ```bash
   terraform init
   terraform validate
   ```

   Expect `Success! The configuration is valid`.

3. Deploy it from a pipeline. **Do not run `terraform apply` in this folder.** Terraform would write its state to a file on
   your computer, with the database passwords and the storage keys in plain text. Follow
   [Set up the pipeline](../../docs/set-up-the-pipeline.md). Then, on a new branch, copy `main.tf`, `variables.tf` and `outputs.tf` into its
   `infra/nonprod` folder, in place of the placeholder `main.tf`. Keep `backend.hcl`. Change the copies:

   - Add the line `backend "azurerm" {}` to the `terraform` block.
   - Write `provider "cloudflare" {}` without arguments and delete the variable `cloudflare_api_token`. Give the token to the jobs as
     [Add the Cloudflare tokens](../../docs/deployment-guide.md#add-the-cloudflare-tokens) shows.
   - Delete the line `subscription_id` from `provider "azurerm"`, and the variable `azure_subscription_id`. The workflow already names the
     subscription.
   - Write your values into `variables.tf`, as the `default` of each variable. `project_name`, `cloudflare_domain`
     and `sites` have no default yet, and the plan fails without them.
     `terraform.tfvars.example` shows the form of each value. **Do not use a `terraform.tfvars` file for this.** Git usually ignores such files,
     as in this repository, so your values would not reach the pipeline.
   - If you use `cdn_origin_header_values`, do not write the values in a file, because they are secret. Store them as a GitHub secret, and give
     them to the plan and apply jobs as the environment variable `TF_VAR_cdn_origin_header_values`.

4. [Lock the provider versions](../../docs/getting-started.md#step-3-lock-the-provider-versions) and open a pull request.

## Scaling

- **Add sites**: Add entries to the `sites` map in `variables.tf`
- **Remove sites**: Remove entries, after backing up and removing any locks. See
  [Remove a site](../../docs/operations/remove-a-site.md)
- **Scale up**: Change `app_service_sku` (for example from B1 to P1v3)

## Capacity

How many sites one plan can carry has not been measured. It depends on traffic, plugins and PHP memory (256 MB per
worker). Watch the plan's CPU and memory after each site you add; see the
[cost guide](../../docs/cost.md#2-estimate-a-shared-plan).
