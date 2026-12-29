# Share one plan between sites

An App Service plan is the set of servers that web apps run on. Several sites can use one plan, so that you pay for the plan
once. Each site still has its own resource group, MySQL server, Key Vault, storage account and network.

Decide this before you create a site. **You cannot move an existing site to a shared plan by changing a setting.**

## Before you start

You need a working pipeline ([Set up the pipeline](../set-up-the-pipeline.md)) and a new site to add, or a configuration with no
sites yet. To compare the cost of both ways, read [the cost guide](../cost.md#2-estimate-a-shared-plan).

## Step 1: Choose the size of the plan

| Size | Staging slot for each site | Note |
| --- | --- | --- |
| Basic (`B1` to `B3`) | No | Keep autoscale off, which is the default for a shared plan |
| Standard (`S1` to `S3`) | Yes | |
| Premium (`P1v2`, `P1v3` and others) | Yes | |

It is not known how many sites one plan can carry. Nobody has measured it. Start with a few, and watch the CPU and memory of
the plan after each site that you add.

## Step 2: Add the shared plan and the sites

Before the first plan, [prepare the new shared and site groups](../set-up-the-pipeline.md#prepare-the-workload-groups).
Grant access and add each import block at the address used in this root.

Put both modules in the `main.tf` of the environment, and pass the plan to each site:

```hcl
locals {
  plan_sku = "S1"
}

module "shared" {
  source = "github.com/agenticcodingops/azure-wordpress//modules/shared-infrastructure?ref=v5.1.0"

  project_name    = "example"
  environment     = "nonprod"
  location        = "eastus"
  app_service_sku = local.plan_sku
}

module "wordpress_sites" {
  for_each = local.sites
  source   = "github.com/agenticcodingops/azure-wordpress//modules/wordpress-site?ref=v5.1.0"
  # ...

  app_service = {
    plan_id         = module.shared.app_service_plan_id
    use_shared_plan = true
  }
  shared_resource_group_name = module.shared.resource_group_name
  shared_plan_sku            = local.plan_sku
}
```

`# ...` stands for the other settings of a site. The [example with several sites](../../examples/multi-site/) is complete.

Check four points:

1. `use_shared_plan = true` is written out. Terraform must know the answer when it plans.
2. `shared_plan_sku` and `app_service_sku` have the same value. The module uses `shared_plan_sku` to decide whether a site gets
   a staging slot. If you leave it out, it uses `app_service.sku_name`, which defaults to `P1v3`, and then plans a slot on a
   Basic plan too.
3. A **new** site sets `database.mysql_version = "8.4"`. MySQL 8.0 leaves standard support on 31 January 2027. Do not add
   the setting to a site that runs 8.0. It would start
   [an upgrade that you cannot undo](mysql-major-version-upgrade.md).
4. The shared plan has a lock in production: `lock = { kind = "CanNotDelete" }` on `module "shared"`. See
   [Add the locks](../deployment-guide.md#step-10-add-the-locks).

## Step 3: Read the plan and merge

Open a pull request. The plan must import the prepared groups and create the plan and new sites. If CI creates its own groups, expect additions instead. It must not say
`must be replaced` for any web app. **Merging it changes Azure.**

Azure needs a web app and its plan to be in the same resource group. So the web apps and their staging slots are in the
shared group, `rg-<project_name>-shared-<np|prod>`, and everything else is in the group of each site. Use the shared group in
every `az webapp` command.

## Move an existing site to a shared plan

**Do not set `use_shared_plan = true` on a site that already runs.** Its web app would move to another resource group, and
Terraform can do that only by creating a new web app
([azurerm](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/linux_web_app)). The staging slot goes
with it. This was read from the code and not run:

- If the site has a domain of its own, Terraform probably tries to create the new app first. Azure refuses, because the old
  app still has the name.
- If the domain ends in `.azurewebsites.net`, Terraform probably deletes the app first. Its `/home` files are lost.

If a plan says `must be replaced` for a web app or its slot, do not apply it. Revert the change.

Move the site instead: build a second site, give it the domain, then remove the old one. **Each step changes Azure or DNS.** Nobody has
recorded a run of the whole move, so do it with a nonprod site first.

1. [Back up the old site](remove-a-site.md#step-1-back-up-and-check-each-copy).
2. Add the new site to the shared plan, with a new `site_name` and the same `custom_domain`. Set two things, so that it leaves the domain
   alone for now:
   - `custom_hostname_binding_enabled = false`. This needs release 5.1.0 or later.
   - `cloudflare.enabled = false`, if the module manages your Cloudflare records. Keep `cdn_provider = "cloudflare"`. Two sites cannot
     create the same record.
3. Copy the database and the `/home` files: plugins, themes and uploads.
4. Give the domain to the new site, as [below](#give-the-domain-to-the-new-site).
5. Check the new site as in [step 8 of the production guide](../deployment-guide.md#step-8-merge-finish-dns-and-check-the-site). Keep the
   old site until everything works.
6. Remove the old site with [Remove a site](remove-a-site.md), **but keep the DNS records.** Skip every point there that deletes a CNAME, A
   or TXT record of this domain. The new site uses those records now, and without them it goes offline. Delete only a record that still
   points at the old web app.

### Give the domain to the new site

**If you manage the DNS records yourself:**

1. Read the verification ID of the new web app, with the command in
   [If you create the records](../deployment-guide.md#if-you-create-the-records). Compare it with the TXT record `asuid.<subdomain>`, or `asuid`
   for an apex domain. If the values differ, put the new one in the record and wait until it resolves.
2. Remove `custom_hostname_binding_enabled = false` from the new site and merge. Azure can refuse this while the old web app still has the
   domain. It allows only one app for each domain in a deployment unit, which is the group of servers behind a plan
   ([Microsoft Learn](https://learn.microsoft.com/en-us/azure/app-service/manage-custom-dns-migrate-domain#how-do-i-migrate-a-domain-from-another-app)).
   In that case, first set `custom_hostname_binding_enabled = false` on the old site. The domain is offline until you finish point 3.
3. Point the CNAME, or the A record of an apex domain, at the new web app. With Front Door, the new site has an endpoint and a validation token
   of its own: put both in the CNAME and in the TXT record `_dnsauth.<subdomain>`. It has not been tested whether Azure accepts one domain in
   two Front Door profiles.

**If the module manages your Cloudflare records,** use two pull requests. The domain is offline between them:

1. On the old site, set `cloudflare.enabled = false` and `custom_hostname_binding_enabled = false`. The plan must delete only
   its DNS records, its page rules, its binding, the `time_sleep` that waits for DNS, and any other Cloudflare rule that you turned on for it.
2. On the new site, take both settings away again. The plan creates the records and the binding. If the old site owned the page rules of the
   zone, let the new site own them.

## Change the memory for PHP

The module sets `PHP_MEMORY_LIMIT` to `256M` for every site and its staging slot, on a shared plan and on a plan of its own.
The container's default and maximum is `512M`
([Microsoft Learn](https://learn.microsoft.com/en-us/azure/app-service/reference-app-settings#wordpress)). To raise it, add
`PHP_MEMORY_LIMIT = "512M"` to `app_service.extra_app_settings`. The slot gets it too.

## Turn on autoscale

A shared plan has no autoscale setting unless you set `enable_autoscale = true` on `module "shared"`. Keep it off on a Basic
plan. Microsoft documents autoscale for Standard and higher.

## Sources

`modules/shared-infrastructure/variables.tf`, `modules/shared-infrastructure/main.tf`, `modules/wordpress-site/main.tf` and
`modules/app-service/main.tf`.

## Next step

[Add another site](deploy-a-new-site.md).
