# Add another site

## When to use

You already run this module in production (remote state, CI that plans pull requests and applies from `main`, one
root per environment) and want to add one more WordPress site. For a first deployment use
[Deploy a first test site](../getting-started.md); for the pipeline itself use
[Set up the pipeline](../set-up-the-pipeline.md). This guide is the short, repeatable version of steps 6 to 9 of
[Prepare for production](../deployment-guide.md#step-6-prepare-dns).

## Prerequisites

- A working root configuration per environment, with the [pipeline](../set-up-the-pipeline.md) and its
  [production part](../deployment-guide.md#step-5-add-production-to-the-pipeline), and the module
  source pinned with `?ref=v5.1.0` (or the release you run).
- No `depends_on` on the `wordpress-site` module call, and `deployer_object_id`/`deployer_tenant_id` set if plan
  and apply run as different identities ([the two cases that need them](../deployment-guide.md#if-plan-and-apply-use-different-identities)).
  Both are read from `modules/wordpress-site/main.tf`.
- Rights to change DNS for the site's domain, if the module does not manage it (see step 2).
- The inputs with no default: `project_name`, `site_name`, `environment`, `location`, `tenant_id` and
  `custom_domain` (`modules/wordpress-site/variables.tf`).

## Steps

1. **Choose names that are free.** Four names are global across Azure, and the vault and storage names do not
   contain `project_name`, so a short common `site_name` is likely to clash.

   | Resource | Name |
   | --- | --- |
   | App Service | `app-<project_name>-<site_name>-[<name_discriminator>-]<np\|prod>` |
   | MySQL server | `mysql-<project_name>-<site_name>-[<name_discriminator>-]<np\|prod>` |
   | Key Vault | `kv-<site_name, hyphens removed, cut to 14 characters>-<np\|prod><key_vault_name_suffix>` |
   | Storage account | `sttr<site_name, hyphens removed, cut to 12 characters>[<name_discriminator>]<np\|prod>` |

   The part in square brackets is there only when you set `name_discriminator`, which needs v5.1.0 or
   later. Leave it unset for a new site. It is for a second copy of a site that already runs. The copy goes in a subscription of its own, because its resource
   group name does not change.

   - A second copy of the same site must also set its own `key_vault_name_suffix`, because the discriminator does
     not change the vault name.
   - **Never set or change the discriminator on an existing site.** That **replaces** its web app, MySQL server and
     storage account, and their data is lost.
   - Tools that read the site name out of the app name read a longer name, and site `foo` with discriminator `b`
     builds the same names as a site called `foo-b`, and the same storage account name as a site called `foob`.

   See [Running a second copy of a site](../../modules/wordpress-site/README.md#running-a-second-copy-of-a-site).

   Sources: `modules/app-service/main.tf`, `modules/database/main.tf`, `modules/key-vault/main.tf`,
   `modules/storage/main.tf`. Check the storage name, the most likely clash:

   ```bash
   az storage account check-name --subscription <subscription-id> --name <storage-account-name> --query nameAvailable
   ```

   Expect `true`. A clash on another name shows only at apply, as "name already in use"; see
   [If a name is already in use](../getting-started.md#if-a-name-is-already-in-use) for how to recover.

2. **Prepare DNS.** What you create depends on `cdn_provider`:

   - For a domain that serves a live site, save its DNS record, proxy setting and CDN origin. Keep traffic
     there until you have checked the new app. If the new module would write the live Cloudflare record,
     keep `cdn_provider = "cloudflare"` and set `cloudflare.enabled = false` to manage the record yourself.
   - `cloudflare` with `cloudflare.enabled = true`: the module creates the records and binds the domain. Give the
     pipeline a Cloudflare token first (see [Replace passwords and keys](rotate-secrets.md#cloudflare-api-tokens)). Leave
     `cloudflare.enable_page_rules` on for exactly one site per zone.
   - `azure_front_door`, `direct`, or `cloudflare` with `cloudflare.enabled = false`: create the TXT record
     `asuid.<subdomain>` holding the app's domain verification ID, before the first apply. The ID can be read only from
     an app that exists: if you do not have it yet, see "No verification ID yet" below. With `direct`, or with
     Cloudflare records you manage yourself, also point the CNAME at the app (proxied, in Cloudflare).
     For an apex `custom_domain` the TXT record is `asuid` itself, the mapping is an A record (an apex cannot hold a
     CNAME). With `direct`, that A record holds the app's IP address, so create it after the first apply.
     With Front Door, create the `_dnsauth` TXT record after the first apply, then point the name at the endpoint: a
     CNAME for a subdomain, an alias record or your DNS provider's CNAME flattening for an apex.
     If the domain already serves a live site, create only the TXT record now and leave its CNAME or A record alone:
     repoint it only after the new site is verified.
   - **No verification ID yet.** Create no `asuid` record now, and choose one of these:
     - Defer the binding. This needs v5.1.0 or later. Set
       `custom_hostname_binding_enabled = false` on the site when you add it in step 4. Step 6 creates the record and
       turns the binding on.
     - With v5.0.0 or earlier, let the first apply in step 6 create the app and fail at the binding. Then create the record and
       run the pipeline again.
   - A `custom_domain` ending in `.azurewebsites.net` needs no DNS.
   - `direct` with your own domain also needs a certificate. The module binds the host name without one, so HTTPS on
     the custom domain fails certificate validation until you bind an App Service managed or imported certificate
     yourself ([security model, TLS settings](../security-model.md#tls-settings)). Until then, verify against the app's
     default host name.

   Treat every DNS change on a live domain as its own reviewed change. The exact records are in
   [Prepare DNS](../deployment-guide.md#step-6-prepare-dns).

3. **Decide the Key Vault and storage network inputs.** Both deny public data-plane access by default. Terraform
   is not a trusted Azure service, so the first apply fails at the Key Vault secrets unless the runner can reach the
   vault: set `key_vault_network_acls_ip_rules` to the runner's egress address, or
   `key_vault_public_network_access_enabled = true`. Keep `storage_network_rules_default_action` at its default,
   `"Deny"`, unless you install a Blob offload plugin that points browsers at the blob endpoint. See
   [Troubleshooting](troubleshooting.md#key-vault-403-from-ci) and the
   [security model](../security-model.md#key-vault-and-storage-deny-public-access-by-default).

4. **Add the site and open a pull request.** Add one entry to the map your root passes to the module, or a new
   `module` block, based on `examples/multi-site/main.tf` (shared plan) or `examples/basic-site/main.tf` (dedicated
   plan). If the site joins a shared plan, set `app_service.use_shared_plan = true` and pass
   `shared_resource_group_name` ([Share one plan between sites](share-a-plan.md)).
   Before the first plan, ask the administrator to [prepare and grant access to the workload groups](../set-up-the-pipeline.md#prepare-the-workload-groups).
   Add the matching import block for each new group to this root. Keep existing groups in state.
   To defer the binding (step 2), set `custom_hostname_binding_enabled = false` in the same entry.
   Give the new site MySQL 8.4 (`database = { mysql_version = "8.4" }`, or `mysql_version` in the
   `examples/multi-site` map): MySQL 8.0 leaves standard support on 2027-01-31, and a later move to 8.4 cannot be undone.
   The module's default is still `8.0.21`. This is for a new server only: on an existing 8.0 server it plans an
   in-place upgrade ([runbook](mysql-major-version-upgrade.md)).
   Run the formatter locally:

   ```bash
   terraform fmt -recursive -check -diff
   ```

5. **Read the nonprod plan.** CI runs the equivalent of:

   ```bash
   terraform init -input=false -backend-config=backend.hcl
   terraform plan -input=false -lock-timeout=10m -detailed-exitcode
   ```

   Exit code 2 means changes, which is expected here. Check the import of each pre-created group and its tags. The plan must add only the resources you requested. It must not
   update or replace `azurerm_key_vault_access_policy.terraform` on any existing site. If it does, look for a
   `depends_on` on the module call or a change of planning identity, and read
   [Deferred data-source reads](troubleshooting.md#a-plan-wants-to-replace-the-terraform-access-policy).

6. **Merge and apply nonprod.** If you deferred the binding, finish it now:

   1. Read the verification ID of the new app. On a shared plan, the app is in the shared resource group.

      ```bash
      az webapp show --subscription <subscription-id> --resource-group <app-resource-group> --name <app-name> \
        --query customDomainVerificationId -o tsv
      ```

      The module's `custom_domain_verification_id` output has the same value. To read it there, the root
      configuration needs its own `output` block; see the example in
      [Running a second copy of a site](../../modules/wordpress-site/README.md#running-a-second-copy-of-a-site).
   2. Publish it as the `asuid` TXT record from step 2, and wait until the record resolves.
   3. Remove `custom_hostname_binding_enabled = false` in a second pull request. Its plan must add only the hostname
      binding. Merge it.

   With `azure_front_door`, create the `_dnsauth` TXT record now. Set the endpoint CNAME only when ready to send traffic. Verify below before
   you touch production.

7. **Repeat steps 1 to 6 for production** in its own pull request, after nonprod is verified. Production has its own
   app, so read its verification ID from that app. The production job waits for its reviewers; read its plan with the
   [weekly check](../deployment-guide.md#add-a-weekly-check) if your pipeline has one.

## Verify

Run these checks for each environment.

1. **If the domain already serves a live site**, a public request still tests that site. From a location
   already allowed by the new app's SCM rules, open an authenticated shell in the new app. Use the
   shared resource group if the app uses a shared plan.

   ```bash
   az webapp ssh --subscription <subscription-id> --resource-group <app-resource-group> --name <app-name>
   ```

   Inside the app, run these read-only checks. The first must exit zero. The second must show the expected
   site title. They exercise the new WordPress installation and its database with the access rules in place.

   ```bash
   wp core is-installed --path=/home/site/wwwroot --allow-root &&
     wp option get blogname --path=/home/site/wwwroot --allow-root
   ```

   Keep the old site available. Once the checks pass, move the DNS record or CDN origin. **If the domain
   has no live site**, connect it as soon as the app is ready. For either case, wait until the domain
   routes to the new site before checking public TLS, the CDN, the installer and sign-in. Bind a certificate
   first for a direct site on a custom domain.

   ```bash
   curl -sS -o /dev/null -w '%{http_code}\n' "https://<custom-domain>/wp-includes/images/blank.gif"
   ```

   Expect 200 for the default health check path. Confirm the origin with a page unique to the new site
   or a matching request in its HTTP logs. A cached image alone cannot identify the origin.

2. The installer is closed on production and on the staging slot, if there is one
   ([how to check it](../getting-started.md#step-7-check-the-installer-then-sign-in)).
3. A re-plan reports no changes.
4. Alerts are routed ([Set up alerts](alerting.md)) and a backup is scheduled if you use one
   ([Back up and restore](backup-and-restore.md)).

## Rollback

- **If a live move fails**, restore the saved DNS record or CDN origin and proxy setting. Check the
  public domain serves the old content again. Retain the new app and reconcile any writes it received.
- **Before the first successful apply:** close the pull request.
- **After an apply:** remove the map entry. That destroys the site's database, storage, vault and the web app's
  files, so [back up first](backup-and-restore.md) and follow
  [Remove a site](remove-a-site.md) (locks, DNS, the production plan,
  platform-created alert rules). Removing a site is not undoable.
- A site that applied but misbehaves is better stopped than removed: `az webapp stop --subscription <subscription-id>
  --resource-group <app-resource-group> --name <app-name>` (add `--slot staging` for the slot), then fix and
  `az webapp start`.

## Sources

`modules/wordpress-site/variables.tf`, `modules/wordpress-site/main.tf`, `examples/basic-site/main.tf`,
`examples/multi-site/main.tf`.

## Next step

[Set up alerts](alerting.md) for the new site.
