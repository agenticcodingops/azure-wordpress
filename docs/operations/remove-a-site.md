# Remove a site

When you finish this guide, the site and everything that belongs only to it are gone from Azure: the web app and its files,
the database, the storage account and the vault. **You cannot undo this.** Back up first.

- To remove a site from a configuration with several environments, follow the steps from the top.
- To remove the site from the first guide, back up as in step 1, then go to
  [Remove the first test site](#remove-the-first-test-site).

## Before you start

You need:

- the pipeline from [Set up the pipeline](../set-up-the-pipeline.md), and for a production site the production job from
  [Prepare for production](../deployment-guide.md#step-5-add-production-to-the-pipeline);
- access to the web app over SSH, with `az webapp ssh` or the SSH option of the SCM site. The SCM site, also called Kudu,
  is the deployment address of the web app. The Reader role is not enough. Website Contributor or Contributor is
  ([Microsoft Learn](https://learn.microsoft.com/en-us/azure/app-service/resources-kudu));
- the right to change DNS, if you created the site's DNS records by hand;
- an Azure administrator. A removal often stops at two resources that somebody must
  [delete by hand](#if-the-removal-stops-at-the-resource-group).

In the commands, `<np|prod>` is `np` for nonprod and `prod` for production.

> [!WARNING]
> **Does another site use the domain now?** This is so after a
> [move to a shared plan](share-a-plan.md#move-an-existing-site-to-a-shared-plan). Then keep its CNAME, A and TXT records, and skip every
> point below that deletes them. Without them the other site goes offline.

## Step 1: Back up, and check each copy

You cannot export the database from your own computer. The MySQL server has no public address, and its subnet accepts
connections only from the web app's subnet. So work inside the web app.

1. If you closed the SCM site with `app_service_scm_ip_restriction_default_action = "Deny"`, allow your address first. This
   changes Azure.
2. Open a shell in the web app:

   ```bash
   az webapp ssh --subscription <subscription-id> --resource-group <app-resource-group> --name <app-name>
   ```

3. In that shell, export the database and pack the files:

   ```bash
   mkdir -p /home/backups && wp db export /home/backups/wordpress.sql --path=/home/site/wwwroot --allow-root
   tar -czf /home/backups/wwwroot.tar.gz -C /home/site wwwroot
   ```

   **Never write the export under `/home/site/wwwroot`.** That folder is public. `wp db export` uses `mysqldump`. If the
   container does not have it, install it in the same session.

   The second file holds `wp-config.php`, the themes, the plugins and the uploads. If you installed a plugin that keeps
   uploads in Blob Storage, the uploads are there instead.
4. Download both files through the SCM site.
5. Copy every container of the storage account, not only the uploads. If you turned on `app_service_backup_enabled`, copy the
   backup container too. For example, use `az storage blob download-batch --auth-mode key ...`. With `--auth-mode login` you
   need the role Storage Blob Data Reader, which Owner and Contributor do not include. If
   `storage_network_rules_default_action` is `"Deny"`, first add your public IPv4 address to
   `storage_network_rules_ip_rules`, as a plain address and not as a `/32` range, and apply.
6. Check the copies. The export lists the tables of the site, and the archive unpacks.

You can also keep the database by restoring it to a new server. Put that server in a resource group and a virtual network
that Terraform does not manage. A restore keeps the network of the original unless you change it on the **Networking** tab,
and a server left in `snet-db-<site>` stops the removal of that subnet.

Blob soft delete does not help after the storage account itself is deleted
([Microsoft Learn](https://learn.microsoft.com/en-us/azure/storage/blobs/soft-delete-blob-overview)).

## Step 2: Remove the locks

Skip this step if you set no locks. **It changes Azure.**

Turn off the lock of this site, as [Add the locks](../deployment-guide.md#step-10-add-the-locks) shows, and apply. If the site uses a
shared plan, turn off the lock of the shared resource group too. While it is off, the web apps of the other sites on that
plan have no protection. Step 7 turns it on again.

## Step 3: Remove the site from nonprod

Keep the group role assignments until Terraform finishes deleting the group. Remove any import block for the
site along with its module or map entry. Keep imports for surviving sites and the shared plan.

1. In a pull request, delete the site's entry from the map in `infra/nonprod/main.tf`.
2. Read the plan. It must destroy only the nonprod resources of this site. If it changes another site, stop. A pull
   request that changes only `infra/production/` shows `No changes` here, which says nothing about production.
3. Before you merge, delete the CNAME or A record of the nonprod domain, as in point 1 of
   [step 4](#step-4-delete-the-dns-records-in-this-order). Leave the TXT records.
4. **This step deletes the site.** Merge the pull request. When the job is finished, check the other nonprod sites, then delete
   the TXT records.

If the job stops at the resource group, see [below](#if-the-removal-stops-at-the-resource-group).

## Step 4: Delete the DNS records in this order

**This step changes DNS.** Do it for each environment. Skip it in two cases:

- Another site uses the domain now.
- The module manages the records, which it does with `cdn_provider = "cloudflare"` and `cloudflare.enabled = true`. The module then
  deletes them before the web app.

1. Before the apply that removes the site, delete the CNAME record. For an apex domain, such as `example.com`, delete the A
   record. Delete any `www` record that you added.
2. After the apply, delete the TXT record `asuid.<subdomain>`, or `asuid` for an apex domain. With Front Door, delete the TXT
   record `_dnsauth.<subdomain>` too.

> [!WARNING]
> **Never delete the `asuid` record while the CNAME still exists.** Azure keeps the name of a deleted web app for you only
> for a while. After that, anyone can create an app with that name. If your CNAME still points at it and no `asuid` record is
> in place, they can bind your domain to their app.

Microsoft describes this risk for [App Service](https://learn.microsoft.com/en-us/azure/app-service/reference-dangling-subdomain-prevention)
and [in general](https://learn.microsoft.com/en-us/azure/security/fundamentals/subdomain-takeover). The names of Front Door
endpoints hold a code of your tenant, so the risk is much smaller there. Delete that CNAME too.

## Step 5: Remove the site from production

**This is a production change.** The production job plans and applies in one run after the approval, so nobody can read the
plan first. Change that before you remove a production site:

1. Split the production job, as
   [Prepare for production](../deployment-guide.md#if-reviewers-must-read-the-plan-first) shows.
2. In a pull request, delete the site's entry from `infra/production/main.tf`. Merge it. The `production` environment accepts
   only `main`, so there is no plan before the merge.
3. Delete the CNAME or A record of the production domain, as in step 4. Leave the TXT records.
4. Approve the plan job and read its plan in the log. It must destroy only the resources of this site.
5. If it does, approve the apply job. If it does not, reject the job and revert the pull request.
6. When the site is gone, delete the TXT records.

If you do not split the job, keep every other production site locked during the removal. A wrong deletion then fails.

## Step 6: Check that everything is gone

```bash
az group exists --subscription <subscription-id> -n rg-<project>-<site>-<np|prod>
```

Expect `false`. The next plan reports no changes.

### If the removal stops at the resource group

A removal often fails at its last step, after about ten minutes, with
`deleting Resource Group "rg-<project>-<site>-<np|prod>": the Resource Group still contains Resources`. Everything else is
deleted by then.

The reason is that Azure creates two resources of its own when the module creates Application Insights. Terraform does not
know them, and Azure does not delete them
([Microsoft Learn](https://learn.microsoft.com/en-us/azure/azure-monitor/alerts/proactive-failure-diagnostics)):

- an alert rule, `Failure Anomalies - appi-<project>-<site>-<np|prod>`;
- usually an action group, `Application Insights Smart Detection`.

Do not delete them before the removal. While Application Insights exists, Azure can create the rule again.

**The next commands delete resources in Azure.** List the two resources, compare them with the ones in the error, then
delete only those:

```bash
az resource list --subscription <subscription-id> -g rg-<project>-<site>-<np|prod> \
  --query "[?starts_with(name, 'Failure Anomalies - ') || name=='Application Insights Smart Detection'].id" -o tsv
az resource delete --ids "<each id printed above>"
```

If the error lists anything else, stop and find out what created it. Then run the failed job again. In production, the new
run needs approval again.

Do this soon. Until the group is gone, every later run in that environment fails in the same way, and a stuck nonprod
removal also stops every production job.

Do not set `prevent_deletion_if_contains_resources = false` on a provider that manages other sites. Terraform would then
delete everything in any resource group that it removes. The setting
`application_insights { disable_generated_rule = true }` does not solve it either: it deletes the rule, but not the action
group.

## Step 7: Turn the shared lock on again

If you turned off the lock of a shared resource group in step 2, turn it on and apply. **This changes Azure.**

## Remove the first test site

Use this section for the site from [Deploy a first test site](../getting-started.md), which has no lock, no domain of its own
and no production copy.

1. Back up what you want to keep, as in [step 1](#step-1-back-up-and-check-each-copy).
2. In a pull request, remove any site group import block, then delete three things from `infra/nonprod/main.tf`: the `module "wordpress"` block, the
   `random_password` resource and the three `output` blocks. Keep the provider block, `backend.hcl` and
   `.terraform.lock.hcl`.
3. Read the plan. It must say `Plan: 0 to add, 0 to change, 34 to destroy.` Every resource in it must be
   `random_password.wp_admin` or start with `module.wordpress.`. Do not merge until both are true.
4. **This step deletes the site.** Merge. The job plans again and applies with no pause. Compare the plan summary in its log
   with the one from point 3.
5. Expect the job to fail at the resource group, as described [above](#if-the-removal-stops-at-the-resource-group). Delete the
   two resources and run the job again. Its plan says `0 to add, 0 to change, 1 to destroy`.

You can use the same names again at once.

There is a way to avoid point 5, for this test site only. In the pull request, add
`resource_group { prevent_deletion_if_contains_resources = false }` to the `features` block of the provider. Terraform then
deletes the group with everything in it, also resources that it does not manage.

> [!WARNING]
> **Do not run `terraform plan -destroy` while `main.tf` still declares the site.** The next push to `main` would create the
> site again.

If you want a separate job that destroys the site, it must meet all of these conditions:

- It is a workflow with `workflow_dispatch`, and it is already on the default branch.
- It sets `environment: nonprod`, `concurrency: nonprod` and the same `ARM_*` variables as `apply-nonprod`. Without
  `environment: nonprod`, Azure refuses the sign-in.
- It runs `terraform init -input=false -backend-config=backend.hcl`, then
  `terraform plan -destroy -input=false -lock-timeout=10m -out=tfplan`. It stops unless the summary reads
  `Plan: 0 to add, 0 to change, 34 to destroy.` Then it runs `terraform apply -input=false -lock-timeout=10m tfplan`.
- The very next push to `main` removes the module block. Otherwise `apply-nonprod` creates the site again.

## If you need the site's name or data later

- **The name of a production vault stays reserved for 90 days.** Purge protection is on in production, so nobody can delete
  the vault for good before that
  ([Microsoft Learn](https://learn.microsoft.com/en-us/azure/key-vault/general/soft-delete-overview)). To use the same
  `site_name` sooner, set a new `key_vault_name_suffix`.
- **The name of a nonprod vault is available at once.** Purge protection is off there, and Terraform purges the vault.

Azure can sometimes bring back deleted data. Do not plan on it:

| What | How long | Condition |
| --- | --- | --- |
| Web app with its files | 30 days, on paid plans ([Microsoft Learn](https://learn.microsoft.com/en-us/azure/app-service/app-service-undelete)) | |
| Storage account | 14 days, not guaranteed ([Microsoft Learn](https://learn.microsoft.com/en-us/azure/storage/common/storage-account-recover)) | Nobody has taken its name. First create the resource group again, with its original name |
| MySQL server | Up to 5 days, through the REST API ([Microsoft Learn](https://learn.microsoft.com/en-us/azure/mysql/flexible-server/how-to-restore-dropped-server)) | Its backup still exists. First create the resource group again, with its original name |

## Sources

`modules/database/main.tf`, `modules/networking/main.tf`, `modules/key-vault/main.tf` and `modules/wordpress-site/main.tf`.
[Failure Anomalies](../../modules/wordpress-site/README.md#failure-anomalies-platform-created) describes the two resources that
Azure creates.

## Next step

Go back to [the guides for running your sites](README.md).
