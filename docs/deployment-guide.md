# Prepare for production

When you finish this guide, your site runs in a production subscription of its own. Every change to it is first deployed to
nonprod, and reaches production only after a named person approves it.

## Before you start

Do these first:

1. [Set up the pipeline](set-up-the-pipeline.md). This guide extends that workflow.
2. [Deploy a first test site](getting-started.md), so that you have read a plan and seen a site start.
3. [Check the security settings](security-model.md). Some settings are open by default, and that page says which.

You also need:

- **Two subscriptions in Azure**, nonprod and production. Use an administrator for the setup.
  Give each environment its own state account and identity. The nonprod identity must have no access
  to production. See the [alternative for a central team](set-up-the-pipeline.md#option-a-shared-management-subscription).
- **A GitHub plan with environment protection rules.** On GitHub's personal plans and on GitHub Team, required reviewers work
  only in public repositories. Rules for deployment branches work in public repositories, and in private ones on Pro and Team
  ([GitHub](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments)). Without these
  rules, the production job waits for nobody.
- **A domain**, and the right to change its DNS records.
- **For Cloudflare only:** an existing zone, which is Cloudflare's name for a domain that it manages.

| Part | State |
| --- | --- |
| State store, nonprod identity, nonprod workflow, protected `main` branch | Done, in [Set up the pipeline](set-up-the-pipeline.md) |
| Test site | Yours to keep or to remove, in step 3 |
| Production container, production identity, production environment, production job | Still to do, in step 5 |
| Domain, DNS records, locks | Still to do, in steps 6 to 10 |

## How the pipeline runs

```mermaid
sequenceDiagram
    autonumber
    actor You
    participant GH as GitHub
    participant NP as Nonprod subscription
    actor Rev as Reviewer
    participant Prod as Production subscription

    You->>GH: Open a pull request
    GH->>NP: Sign in as the nonprod identity and plan
    GH-->>You: Show the nonprod plan in the job log
    You->>GH: Merge to main
    GH->>NP: Plan again, then apply
    GH->>Rev: Ask for approval of the production job
    Rev->>GH: Approve
    GH->>Prod: Sign in as the production identity, plan, then apply
```

The production identity accepts only a token from a job that names the environment `production`. GitHub holds that job until
a reviewer approves it. The reviewer approves before the production plan exists. If your reviewers must read that plan first,
[split the production job](#if-reviewers-must-read-the-plan-first).

## Step 1: Choose the size of the plan

An App Service plan is the set of servers that your site runs on. Its size decides whether the site can have a staging slot,
a second copy of the web app for testing a change.

| Size | Staging slot | Note |
| --- | --- | --- |
| Basic (`B1` to `B3`) | No | Use it only through [a shared plan](operations/share-a-plan.md). With a plan of its own, the module always creates an autoscale setting. Microsoft documents autoscale for Standard and higher, and it is not known whether Azure accepts it on Basic |
| Standard (`S1` to `S3`) | Yes | The smallest size with slots and autoscale |
| Premium (`P1v2`, `P1v3` and others) | Yes | `P1v3` is the default |

Set the size with `app_service.sku_name`. Several sites can use one plan. If you want that, read
[Share one plan between sites](operations/share-a-plan.md) now. You cannot change it later with a setting.

A slot costs nothing extra on these sizes. It has the name `staging`, an identity of its own that can read the site's vault,
and its own address, `https://app-<project>-<site>-<np|prod>-staging.azurewebsites.net`. `WP_DEBUG` is on there. `always_on`
is off unless you set `app_service.staging_always_on`.

If you do not want the slot, set `app_service.staging_slot_enabled = false`.

> [!WARNING]
> **A slot can be lost.** If you move a site to a Basic size, or set `staging_slot_enabled = false`, Terraform deletes the
> slot, its identity, its access to the vault, its diagnostic settings and everything deployed to it. If you turn it on again
> later, you get a new slot with a new identity.

The outputs `staging_slot_hostname` and `staging_slot_principal_id` are `null` without a slot. Do not use them to decide a
`count`. Use `staging_slot_enabled`, which Terraform knows at plan time. See
[Staging deployment slots](../modules/wordpress-site/README.md#staging-deployment-slots).

## Step 2: Choose the CDN

A CDN stands between visitors and your site. Set `cdn_provider`. Only one CDN is created:

- `cloudflare`, together with `cloudflare.enabled = true`: visitors go through Cloudflare. The module creates the DNS records.
- `azure_front_door`: visitors go through Azure Front Door. You create the DNS records. Leave `front_door.enabled` on. The plan
  fails without it.
- `direct`: there is no CDN, and the web app accepts traffic from every address. You also bind a certificate for your domain
  yourself. Do not use this for a real site unless you accept both.

The three compared:

| `cdn_provider` | Web application firewall (WAF) | Certificate for visitors |
| --- | --- | --- |
| `direct` (default) | None | Azure's own, on the `*.azurewebsites.net` name only. For a custom domain, bind your own ([TLS settings](security-model.md#tls-settings)) |
| `cloudflare`, with `cloudflare.enabled = true` | What your Cloudflare plan provides. Do not rely on the module's `enable_waf` rules yet ([details](security-model.md#waf-rules-beyond-what-the-cdn-plan-provides)) | Cloudflare's |
| `azure_front_door` | Included. It runs in blocking mode in production and in detection mode, which only logs, in nonprod, unless you set `front_door.waf_mode`. It needs the Premium tier, which is the default | A managed certificate |

The [cost guide](cost.md) compares what they cost. [Architecture](architecture.md) shows the path of a request for each.

With Front Door, check one point in advance: nobody has tested whether a first deployment finishes in one run. See
[Request flow: Azure Front Door](architecture.md#request-flow-azure-front-door).

## Step 3: Keep the test site, or remove it

The test site is one module call named `wordpress`. For several sites you use one call with a map of sites, as
[the example](../examples/multi-site/main.tf) does.

**If you do not need the test site,** [remove it](operations/remove-a-site.md#remove-the-first-test-site), then write the new
configuration.

**If you want to keep it,** rename its module call and tell Terraform about the new name. Make these three changes to
`infra/nonprod/main.tf` in one pull request, with no other change in it:

1. Turn the block `module "wordpress"` into `module "wordpress_sites"` with a `for_each`. Replace its first lines with these, and keep
   every other line of the block as it is:

   ```hcl
   module "wordpress_sites" {
     for_each = toset(["examplewp01"]) # the site_name of your test site
     source   = "github.com/agenticcodingops/azure-wordpress//modules/wordpress-site?ref=v5.1.0" # the ?ref= that you have now

     project_name = local.project_name
     site_name    = each.key
     # ... every other line of the old block, unchanged ...
   }
   ```

2. Add this block. Without it, Terraform plans to destroy the running site and create an empty one with the same names. The text in
   brackets is the key of the site in `for_each`:

   ```hcl
   moved {
     from = module.wordpress
     to   = module.wordpress_sites["examplewp01"]
   }
   ```

   Keep the two arguments on separate lines. Terraform rejects a one-line `moved` block with two arguments.
3. Change the outputs that read `module.wordpress` to `module.wordpress_sites["examplewp01"]`. Otherwise the plan fails with
   "Reference to undeclared module".

The plan must list every resource of the site as `has moved to` and must say `Plan: 0 to add, 0 to change, 0 to destroy.`
**Do not merge a plan that destroys anything.** Nonprod applies on merge, with no pause.

When you add a second site in step 7, change `for_each` to a map of sites, `for_each = local.sites`. Keep `examplewp01` as the key of
this site. In the block, read the values that differ, such as `custom_domain`, from `each.key` and `each.value`, not from `locals`.

## Step 4: Prepare the configuration

### Pin the versions

The modules accept a range of provider versions. Your configuration fixes the exact ones:

```hcl
terraform {
  required_version = "1.9.8"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "5.8.0" # an exact version inside the module's ~> 5.6
    }
  }
}

module "wordpress_sites" {
  # A release tag. For an immutable reference, use the tag's commit SHA instead.
  source = "github.com/agenticcodingops/azure-wordpress//modules/wordpress-site?ref=v5.1.0"
  # ... for_each and the settings of your sites ...
}
```

Keep the line `backend "azurerm" {}` from the first guide in the same `terraform` block. Then write the lock file and commit it.
It records the versions of all six providers, also of those that only the modules declare:

```bash
terraform init -backend=false
terraform providers lock -platform=linux_amd64 -platform=darwin_arm64 -platform=darwin_amd64 -platform=windows_amd64
git add .terraform.lock.hcl
```

The pipeline runs `terraform init` without `-upgrade`, so it installs exactly these versions. The modules accept azurerm
`~> 5.6`, azapi `>= 1.13.0, < 3.0`, random `>= 3.5.0, < 4.0`, cloudflare `~> 5.0`, time `>= 0.9.0, < 1.0` and null
`>= 3.2.0, < 4.0`. On 3 October 2026, a new `init` with release 4.1.1 chose azurerm 5.8.0, azapi 2.13.0, cloudflare 5.26.0,
null 3.3.2, random 3.9.1 and time 0.14.2.

To upgrade a provider later, use a pull request:

1. Change the pin.
2. Run `terraform init -upgrade -backend=false`, then the `terraform providers lock` command above.
3. Read the change in the lock file. `-upgrade` moves every provider that you did not pin exactly to its newest allowed
   version, not only the one that you changed.
4. Read the plan of the pull request.

### Set up the Azure and Cloudflare providers

`provider "azurerm" { features {} }` needs no other arguments. It reads the `ARM_*` variables of the workflow. The `azapi`
provider reads the same variables. No resource uses `azapi` now, but the module still declares it, so that an upgrade from an
old release works.

If you use Cloudflare, write `provider "cloudflare" {}` with no arguments. It reads `CLOUDFLARE_API_TOKEN`. Do not pass the
token in a Terraform variable, as `examples/basic-site` does. A saved plan file stores input variables as readable text.

### Choose the MySQL version

For a new site, set `database = { mysql_version = "8.4" }`. The default is `8.0.21`, and MySQL 8.0 leaves standard support on
31 January 2027. For an existing 8.0 server, do not change the setting. It starts
[an upgrade that you cannot undo](operations/mysql-major-version-upgrade.md).

### Never put `depends_on` on the module call

Do not write `depends_on` in a `module` block that calls `wordpress-site`. Terraform then waits until the apply before it
reads some values, whenever one of the targets has a pending change. Two things break:

- Terraform plans to replace its own access policy on the Key Vault of every site. That fails during the apply, and the next
  plan repeats it ([upgrade notes](upgrading/v4.0-to-v4.1.md#why-402-matters)).
- With Cloudflare, Terraform plans to replace the zone's rulesets.

If the module needs a value from another resource, pass that value in an input. Terraform then finds the right order itself.

### If plan and apply use different identities

In this pipeline, one identity plans and applies in each environment. You then leave `deployer_object_id` and
`deployer_tenant_id` out, and you can skip this part.

By default, the module gives access to the vault to whoever runs Terraform. If one identity plans and another applies, the
plan shows the access policy being replaced. Set both inputs in that case, or if you cannot avoid a `depends_on` on the module
call:

- Set both, or neither. The plan fails with only one.
- Use the object ID of the identity that applies, in lower case. Upper case is rejected. Terraform must know both values when it
  plans.
- Give the planning identity the permissions `Get` and `List` on the secrets of each vault, outside the module. Otherwise its
  plan fails.
- On an existing site, a different object ID replaces the access policy, and the old identity loses its access. Do that only as a
  planned change of identity, and give the new identity access first.

Use the subscription holding the production identity for `<identity-subscription-id>`. This command prints the object ID. The production identity exists only after step 5:

```bash
az identity show --subscription <identity-subscription-id> --name id-wordpress-production \
  --resource-group rg-identities-example --query principalId -o tsv
# or, for an app registration:
az ad sp show --subscription <identity-subscription-id> --id <client-id> --query id -o tsv
```

## Step 5: Add production to the pipeline

**This step changes Azure and the settings of GitHub.** It needs an administrator of each.

### Create the container and the identity

Run these commands in one shell. In Git Bash, run `export MSYS_NO_PATHCONV=1` first. Set the values for production:

```bash
env_sub='REPLACE-WITH-PRODUCTION-SUBSCRIPTION-ID'
state_sub="$env_sub"
state_account=sttfstateexampleprod
container=tfstate-production
```

You also need `prefix`, the start of your repository's subjects. Run the first block of commands in
[Create the sign-in identity](set-up-the-pipeline.md#step-2-create-the-sign-in-identity) again. It checks the repository and sets
`prefix`. Point 4 sets `principal_id`.

1. Set `resource_provider_registrations = "none"` and [register the providers](set-up-the-pipeline.md#if-you-turn-off-automatic-registration)
   in the production subscription. Add `Microsoft.Cdn` when using Front Door.
2. Choose a globally unique production account name. Run the Azure commands in
   [step 1 of the pipeline guide](set-up-the-pipeline.md#step-1-create-the-state-store) with the four values
   above. Keep those production values in the shell. This creates the production account, container and lock.
   For the [central option](set-up-the-pipeline.md#option-a-shared-management-subscription), set `state_sub`
   to the separate subscription. If reusing the nonprod account, set `state_account` to its name and run
   only the container creation command.
3. Create the production identity with **one** sign-in, for the environment `production`:

   ```bash
   az group create --subscription "$state_sub" --name rg-identities-example --location eastus
   az identity create --subscription "$state_sub" --name id-wordpress-production \
     --resource-group rg-identities-example --location eastus

   az identity federated-credential create --subscription "$state_sub" --name github-env-production \
     --identity-name id-wordpress-production --resource-group rg-identities-example \
     --issuer https://token.actions.githubusercontent.com \
     --subject "$prefix:environment:production" --audiences api://AzureADTokenExchange
   ```

4. Set `principal_id` to the production identity. Run the container role assignment from
   [step 2](set-up-the-pipeline.md#step-2-create-the-sign-in-identity) with the production values.
   Follow its workload group and custom role instructions for production. Prepare and import a new
   site or shared group when you add that module to the root.

   ```bash
   principal_id=$(az identity show --subscription "$state_sub" --name id-wordpress-production \
     --resource-group rg-identities-example --query principalId -o tsv)
   ```

> [!WARNING]
> **Never add a second subject to the production identity**, such as a branch (`ref:`) or another kind of job. It would skip the
> approval.

### Create the GitHub environment

Create an environment named `production` and set these rules:

- **Required reviewers:** two people or a team, so that somebody other than the person who merged can approve.
- **Prevent self-review:** on, if a second person can approve. The run starts when somebody merges, so this rule stops that
  person from approving their own deployment.
- **Allow administrators to bypass configured protection rules:** off. GitHub turns it on by default. An administrator could
  then start the waiting job with no approval
  ([GitHub](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments#allow-administrators-to-bypass-configured-protection-rules)).
- **Deployment branches and tags:** only `main`.

If you work alone, make yourself the reviewer and leave **Prevent self-review** off. With it on, no production deployment could
ever start. The approval then gives you a pause to check the nonprod site. It is not a second pair of eyes.

A repository administrator can change or delete these rules. Treat everyone with that role as someone who can change
production. If your GitHub plan does not offer the rules, the environment stops nobody, and any workflow on any branch can sign
in to production. Then treat everyone who can write to the repository as someone who can change production.

Add two more repository variables: `PRODUCTION_CLIENT_ID`, the client ID of the new identity, and
`PRODUCTION_SUBSCRIPTION_ID`.

### Create the folder and the job

Create `infra/production` with a `backend.hcl` that names the production state account and container `tfstate-production`, and with a `main.tf` that has
the `terraform` and `provider` blocks but no site yet. Write its lock file as in step 4. Then add this job to
`.github/workflows/infrastructure.yml`:

```yaml
  apply-production:
    needs: apply-nonprod
    runs-on: ubuntu-latest
    environment: production # waits for a required reviewer
    concurrency: production
    env:
      ARM_CLIENT_ID: ${{ vars.PRODUCTION_CLIENT_ID }}
      ARM_SUBSCRIPTION_ID: ${{ vars.PRODUCTION_SUBSCRIPTION_ID }}
    defaults:
      run:
        working-directory: infra/production
    steps:
      - uses: actions/checkout@<commit-sha>
      - uses: hashicorp/setup-terraform@<commit-sha>
        with:
          terraform_version: 1.9.8
      - run: terraform init -input=false -backend-config=backend.hcl
      - run: terraform plan -input=false -lock-timeout=10m -out=tfplan
      - run: terraform apply -input=false -lock-timeout=10m tfplan
```

Because of `needs`, production waits until nonprod has succeeded. If the nonprod job fails, GitHub skips production.

Have a second person review this change, if there is one. Merge it and approve the job. Expect it to pass and to change
nothing.

### If reviewers must read the plan first

The nonprod plan shows what a change does, but not with the values of production. Production has other defaults: a bigger MySQL
server, longer backups, purge protection, longer logs, `WP_DEBUG` off, and with Front Door a firewall that blocks requests
where nonprod only logs them.

To let reviewers read the production plan, split `apply-production` into two jobs: one that plans, and one that needs it and
applies. Both name `environment: production`, because the identity accepts no other job. So each one waits for a reviewer.

A saved plan file can hold the same secrets as the state. Anyone who is signed in to GitHub and can read the repository can
download a workflow artifact. **Never pass the plan file as an artifact in a public repository.** Instead, let the second job
make a new plan, and let it fail unless the resources and actions are the same as in the plan that was read.

### Add a weekly check

A plan that changes nothing proves that Azure still matches your configuration. The production job always applies, so add a
second workflow that only plans. Create `.github/workflows/weekly-check.yml`:

```yaml
name: weekly-check

on:
  workflow_dispatch: # lets you start it by hand
  schedule:
    - cron: "0 6 * * 1" # Monday, 06:00 UTC

permissions:
  contents: read
  id-token: write

env:
  ARM_USE_OIDC: "true"
  ARM_USE_AZUREAD: "true"
  ARM_TENANT_ID: ${{ vars.AZURE_TENANT_ID }}

jobs:
  check-production:
    runs-on: ubuntu-latest
    environment: production # waits for a required reviewer
    concurrency: production-check # in the group "production" it could replace an apply that waits
    env:
      ARM_CLIENT_ID: ${{ vars.PRODUCTION_CLIENT_ID }}
      ARM_SUBSCRIPTION_ID: ${{ vars.PRODUCTION_SUBSCRIPTION_ID }}
    defaults:
      run:
        working-directory: infra/production
    steps:
      - uses: actions/checkout@<commit-sha>
      - uses: hashicorp/setup-terraform@<commit-sha>
        with:
          terraform_version: 1.9.8
          terraform_wrapper: false # with the wrapper, exit code 2 counts as success
      - run: terraform init -input=false -backend-config=backend.hcl
      - run: terraform plan -input=false -lock-timeout=10m -detailed-exitcode
```

Exit code 0 means no changes. Exit code 2 means changes, and the job fails. Send the failure to a person who reads the plan and
corrects it in a pull request. The job waits for the production reviewers, like every production job. Approving it is part of the
check.

If you want the same check for nonprod, add a second job with `environment: nonprod`, the nonprod variables, the folder
`infra/nonprod` and a concurrency group of its own. Without an environment, Azure refuses the sign-in.

### Add the Cloudflare tokens

Skip this unless `cdn_provider = "cloudflare"` and `cloudflare.enabled = true`. **This changes Cloudflare.** The module reads
your zone in every plan, so plans need a token too. Limit each token to the zone of its environment.

| Token | Permissions on the zone | Where you store it |
| --- | --- | --- |
| One for each environment, for the apply | Zone Read, DNS Edit, and Page Rules Edit while `enable_page_rules` is on, which is the default | As the **environment** secret `CLOUDFLARE_API_TOKEN` of `nonprod` and of `production` |
| One for plans on pull requests | Zone Read, DNS Read, and Page Rules Read while `enable_page_rules` is on | As the **repository** secret `CLOUDFLARE_API_TOKEN_READ` |

Add a permission for each other feature that you turn on. The apply token needs Edit and the plan token needs Read. Without it,
the plan fails:

- `enable_cache_rules`: Cache Rules. Cloudflare's page also asks for Account Rulesets Edit and Account Filter Lists Edit, see
  [the module](../modules/cloudflare/README.md).
- `enable_waf`: Zone WAF.
- `enable_zone_setting_overrides`: Zone Settings.

Then pass the tokens in the `env` block of the jobs:

```yaml
      # in plan-nonprod
      CLOUDFLARE_API_TOKEN: ${{ secrets.CLOUDFLARE_API_TOKEN_READ }}
      # in apply-nonprod, in apply-production and in the weekly check
      CLOUDFLARE_API_TOKEN: ${{ secrets.CLOUDFLARE_API_TOKEN }}
```

> [!WARNING]
> **Never store a token with Edit permissions as a repository or organisation secret.** Everyone who can write to the repository
> can use those secrets, and the plan of a pull request runs the code of that pull request.

- Limit the environment `nonprod` to the branch `main` too. Otherwise a pull request can add `environment: nonprod` to a job of
  its own and read the token.
- If both environments use one zone, the nonprod token can change the production records with no approval. Use one zone for each
  environment, or treat the nonprod token as access to production.
- Environment secrets and branch rules in a private repository need GitHub Pro, Team or Enterprise. On the lowest plan, everyone
  who can write to a private repository can change the DNS of the zone.

## Step 6: Prepare DNS

Each environment has its own domain, for example `staging.example.com` and `www.example.com`. Do this step for both. The
picture shows which records you create.

```mermaid
flowchart TD
    A(["Does your domain end in .azurewebsites.net?"])
    A -- Yes --> N["No DNS records"]
    A -- No --> C(["Which cdn_provider?"])
    C -- "cloudflare, enabled = true" --> M["The module creates the records"]
    C -- "direct" --> D["Before the first apply: TXT asuid<br/>After the apply: CNAME to the web app<br/>(A record for an apex domain)"]
    C -- "azure_front_door" --> F["Before the first apply: TXT asuid<br/>After the apply: TXT _dnsauth<br/>Last: CNAME to Front Door"]
```

`cloudflare` with `cloudflare.enabled` left at `false` is like `direct`: you create the records.

> [!WARNING]
> **If the domain already serves a live site, do not change its CNAME or A record yet.** Keep its current record, proxy setting and CDN origin for rollback. If Terraform would write
> the live Cloudflare record, manage DNS separately during the move. Keep `cdn_provider = "cloudflare"`
> and set `cloudflare.enabled = false` on the new site. Check the plan before applying.

### If the module creates the records

With `cdn_provider = "cloudflare"` and `cloudflare.enabled = true`, the module creates the records, waits 120 seconds, and
connects the domain to the web app. Check the page rules first.

The module also creates three page rules by default. They match every host in the zone: `*<cloudflare.domain>/wp-admin/*`,
`*<cloudflare.domain>/wp-login.php*` and `*<cloudflare.domain>/wp-content/*`
([how Cloudflare matches](https://developers.cloudflare.com/rules/page-rules/reference/wildcard-matching/)). So:

- **Only one site in a zone may own them.** Set `cloudflare.enable_page_rules = false` on every other site in that zone, in
  nonprod and in production. If you forget, the apply that creates the second set fails and does not connect the domain.
- The zone needs room for three page rules. Cloudflare's lowest plan allows three in total, and disabled rules count
  ([Cloudflare](https://developers.cloudflare.com/rules/page-rules/)).
- If you remove the site that owns the rules, every site in the zone loses them. Turn them on for another site first.

### If you create the records

Create a TXT record with the name `asuid.<subdomain>`, or `asuid` for an apex domain such as `example.com`. Its value is the
verification ID of the web app. This record alone lets Azure accept your domain
([Microsoft Learn](https://learn.microsoft.com/en-us/azure/app-service/app-service-web-tutorial-custom-domain)).

If a web app of yours exists already, read the ID now:

```bash
az webapp show --subscription <subscription-id> --name app-example-examplewp01-np \
  --resource-group rg-example-examplewp01-np --query customDomainVerificationId -o tsv
```

For production, use the names that end in `-prod` and the production subscription. For a site on a shared plan, the web app is
in the shared group, `rg-<project_name>-shared-<np|prod>`. The module's output `resource_group_name` always names the group of
the site, so do not use it here. You can also pass `--ids <value of the output app_service_id>` in place of the name and the
group.

**If the web app does not exist yet,** you have no ID. Set `custom_hostname_binding_enabled = false` for the site in step 7. The
first apply then creates the site without your domain, and step 8 connects it. This setting needs release 5.1.0 or later. With
release 5.0.0 or earlier, the first apply creates the web app and then fails. Create the TXT record and run the job again.

You create the records that send visitors to the site in step 8, when the site exists. With `azure_front_door`, never point the
domain at the web app. The web app answers 403 to everything except your Front Door.

## Step 7: Add the site to nonprod and read the plan

1. Add one entry to the map in `infra/nonprod/main.tf`. Choose the name as in
   [Choose the names](getting-started.md#step-1-choose-the-names). The [example with several sites](../examples/multi-site/)
   shows a map with its entries. Check two things in the module call:
   - The three `WORDPRESS_ADMIN_*` settings are there. Without them, the WordPress installer is open to the public
     ([The administrator account](getting-started.md#the-administrator-account)).
   - The vault lets your runner in. Otherwise the first apply fails with a 403
     ([The two network inputs](getting-started.md#the-two-network-inputs)).
2. Before the first plan for this site, have the administrator [prepare its workload group and grant access](set-up-the-pipeline.md#prepare-the-workload-groups).
   Add the group's import block at `module.wordpress_sites["<site-key>"].azurerm_resource_group.main`.
   With subscription Contributor under the [shared management option](set-up-the-pipeline.md#option-a-shared-management-subscription),
   omit this group bootstrap and import; Terraform creates the group instead.
   If this is the first call to the module in the folder, write the lock file again, as in
   [Pin the versions](#pin-the-versions). Open a pull request.
3. Read the plan. **Do not merge until both are true:**
   - With the scoped-role default, it imports the prepared group and adds only the new site's resources.
     The only update allowed is applying the module's intended tags to that imported group. With subscription Contributor,
     expect creation of the group instead of an import. Stop on any other update, replacement or deletion.
   - It does not change or replace `azurerm_key_vault_access_policy.terraform` on any other site. If it does, look for a
     `depends_on` on the module call or for a change of identity ([step 4](#step-4-prepare-the-configuration)).

## Step 8: Merge, finish DNS and check the site

**This step changes Azure and DNS.**

1. Merge, when somebody who can stop the web app at once is ready
   ([why, and which role](getting-started.md#before-you-start)). The nonprod job creates the site.
2. If you set `custom_hostname_binding_enabled = false`, read the verification ID with the command in step 6. Create the TXT
   record and wait until it resolves. Then remove the setting in a second pull request. Its plan must add only the binding of the
   host name.
3. **If the domain already serves a live site**, leave traffic there while you
   [check WordPress inside the new app](operations/deploy-a-new-site.md#verify). Keep the old site
   available. Move traffic only after the new app passes. If the domain has no live site, continue
   straight to the DNS change. With `direct`, or with Cloudflare records that you manage yourself, create a CNAME from `<subdomain>` to the web app's default
   host name. In Cloudflare, turn the proxy on for that record, because the web app refuses visitors who do not come through
   Cloudflare. For an apex domain with `direct`, create an A record with the IP address of the web app.
4. With Front Door, create a TXT record `_dnsauth.<subdomain>` with the value of the output `custom_domain_validation_token`.
   Then create a CNAME from `<subdomain>` to the value of the output `front_door_endpoint_hostname`. An apex domain cannot hold a
   CNAME. Use an alias record in Azure DNS, or your provider's CNAME flattening.
5. Check the site as in [the first guide](getting-started.md#step-7-check-the-installer-then-sign-in): the installer is closed,
   you can sign in, and you are the only administrator. Use your own domain in place of the `azurewebsites.net` address. Behind a
   CDN, the `azurewebsites.net` addresses of the site and its slot answer 403, which is correct. With `direct`, first
   bind a certificate for your domain ([TLS settings](security-model.md#tls-settings)). WordPress sends every visitor to your
   domain, and a browser refuses it without one.
6. For a live move, confirm the public request reaches the new app using its HTTP logs or a page unique to it.
   If a check fails, restore the previous DNS record or CDN origin and proxy setting. Confirm the old site
   serves its expected content again. Preserve any writes received by the new site before you retry.

`terraform output` shows only the outputs of your own configuration. To see an output of the module, add an `output` block for
it, as [this example](../modules/wordpress-site/README.md#running-a-second-copy-of-a-site) does.

## Step 9: Add the site to production

**This is a production deployment.**

1. Prepare DNS for the production domain as in step 6.
2. Prepare the production site's group and access as in step 7, using the production subscription and identity.
   Add the module call and the same entry to `infra/production/main.tf`, with `environment = "production"` and the production
   values. For the scoped-role default, include the matching group import. Write the lock file again, as in [Pin the versions](#pin-the-versions), because the module needs more providers. Open a
   pull request. Its plan is a nonprod plan, so expect `No changes.`
3. Merge. The production job waits for a reviewer.
4. The reviewer checks that the nonprod site works and that somebody who can stop the production web app is ready, then approves. The
   job plans and applies.
5. Read the plan in the log at once. It must pass the same two checks as in step 7. If it does not, stop all other changes and
   find out why. To read the plan before it runs, [split the job](#if-reviewers-must-read-the-plan-first).
6. Finish DNS and check the site, as in step 8. Change the administrator password.

## Step 10: Add the locks

A lock stops the deletion of a site, by mistake or by a wrong plan. **It changes what every later apply can do.**

First let the deploying identity manage locks. It needs the permission `Microsoft.Authorization/locks/*`, which Contributor does
not include. Give it a custom role with only that permission, on each site or shared group that it must lock. Keep the state group outside that scope.
See [Azure lock permissions](https://learn.microsoft.com/en-us/azure/azure-resource-manager/management/lock-resources#who-can-create-or-delete-locks). Do this for each
environment that uses locks.

Then add the lock to the module call:

```hcl
module "wordpress_sites" {
  for_each = local.sites
  # ...

  # Per site, so that one site can be unlocked without unlocking the others.
  lock = each.value.locked ? { kind = "CanNotDelete" } : null
}

module "shared" {
  # ...
  lock = { kind = "CanNotDelete" } # on the shared resource group
}
```

The second block is for a shared plan only. That lock covers the web apps and slots of every site on the plan. The module accepts
only `CanNotDelete`. A `ReadOnly` lock would block the plan itself.

A lock blocks every deletion in its resource group. While it exists, these changes fail during the apply:

- the removal of the site;
- the removal of its staging slot;
- every change that replaces a resource, such as a new `key_vault_name_suffix` or a change of `geo_redundant_backup`.

[Resource locks](../modules/wordpress-site/README.md#resource-locks) has the full list. To make such a change, set
`locked = false` for that site and apply. Make the change and apply. Then lock the site again and apply. A site that uses the older
setting `enable_resource_lock = true` needs `enable_resource_lock = false` instead. If the site uses a shared plan and the change deletes or
replaces its web app or its slot, remove the `lock` of `module "shared"` in the same way.

## Step 11: Check the result

1. **The locks exist:**

   ```bash
   az lock list --subscription <production-subscription-id> --resource-group rg-example-examplewp01-prod \
     --query "[].{name:name, level:level}" -o table
   ```

   For a shared plan, run it for `rg-<project>-shared-prod` too. For nonprod, use the `-np` group and the nonprod subscription.

2. **Only approved jobs reach production:**

   ```bash
   gh api repos/ORG/REPO/environments/production \
     --jq '{can_admins_bypass, rules: [.protection_rules[] | {type, prevent_self_review}], deployment_branch_policy}'
   gh api repos/ORG/REPO/environments/production/deployment-branch-policies \
     --jq '.branch_policies[] | [.type, .name] | @tsv'
   ```

   Expect `can_admins_bypass` as `false`, a `required_reviewers` rule, `custom_branch_policies` as `true`, and only `branch main`
   in the list. `prevent_self_review` is `true` unless you work alone. If `can_admins_bypass` is missing, read the setting on the page
   of the environment. GitHub returns it, but its reference does not list it.

3. **The production identity has one sign-in:**

   ```bash
   az identity federated-credential list --subscription <identity-subscription-id> \
     --identity-name id-wordpress-production --resource-group rg-identities-example --query "[].subject" -o tsv
   ```

   Expect one line. It starts with your repository's prefix and ends with `environment:production`. Then set the pipeline guide’s shell values for production, including its principal ID. Repeat checks 3 and 4 of
   [the pipeline guide](set-up-the-pipeline.md#step-8-check-the-set-up) for this identity.

4. **A new plan changes nothing.** Run the weekly check of step 5 once by hand, from `main`. For nonprod, read the plan of a pull
   request that changes nothing in `infra/nonprod`.

   `azurerm_key_vault_access_policy.terraform` must not be changed or replaced, and its `object_id` must be a known value. The line
   `will be read during apply` for `module.key_vault.data.azurerm_client_config.current` is harmless. With Cloudflare, a change in
   its published addresses shows up as an update. With Front Door, both the web app and its slot keep the same profile ID in their
   list of allowed sources. The first plan after an upgrade can remove an old `azapi_update_resource` from the state, which changes
   nothing in Azure ([upgrade notes](upgrading/front-door-origin-restrictions.md)).

> [!WARNING]
> **Never apply a plan that you made with your own account.** The module would replace the pipeline's access to the vault with
> yours, and the next pipeline run would fail with a 403.

## If you must go back

### Undo a change of the configuration

Revert the pull request. The pipeline then applies the opposite change. This restores settings, not data.

**Read the plan of the revert for each environment.** Stop if it destroys or replaces the MySQL server, the storage account, the web
app or the vault. A revert can replace something that the first change only updated. For example, more database storage is added in
place, but less storage needs a new MySQL server
([azurerm](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/mysql_flexible_server)). Read the
production plan with the weekly check before anybody approves. A lock turns such a plan into an error instead of a loss.

### If the change already deleted data

A revert creates an empty resource with the old name. **Recover the data before you revert**, because the new resource takes the name:

- **Storage account:** Azure can sometimes recover it for 14 days, if its resource group exists and nobody has created an account
  with that name since
  ([Microsoft Learn](https://learn.microsoft.com/en-us/azure/storage/common/storage-account-recover)).
- **Web app and its files:** you can restore a deleted app for 30 days, into an app that exists
  ([Microsoft Learn](https://learn.microsoft.com/en-us/azure/app-service/app-service-undelete)). Restore only the content, into the
  app that Terraform manages. Domains, bindings, certificates and slots do not come back.
- **MySQL server:** Azure keeps the backup of a deleted server for up to five days. The resource group must exist
  ([Microsoft Learn](https://learn.microsoft.com/en-us/azure/mysql/flexible-server/how-to-restore-dropped-server)). A new server with
  the same name takes over its resource ID, and Microsoft does not say whether the old backup can still be reached then. Export the
  database before you apply any plan that replaces the server.
- **Key Vault:** there is nothing to restore. The module writes every secret again. In production, a deleted vault that still holds the
  name is recovered, and the apply then stops on secrets that exist already until you import them.

If you recover something under its old name, import it into the state before the revert runs. Otherwise the apply fails with
"already exists".

### Undo a module upgrade

Read the [upgrade note](upgrading/README.md) of the release first. Then decide for each environment. Nonprod may be further along than
production.

| Situation | What to do |
| --- | --- |
| No apply has run with the new provider versions | Set the old `?ref=`, the old provider pins and the old lock file. The lock file alone is not enough: `terraform init` fails while the pin names the newer version |
| An apply has run | Set only the old `?ref=`. Keep the newer pins and lock file, if the old release allows them |
| The old release does not allow the newer providers | Do not go back. Correct the problem in a new change. Every move from 4.x to 3.x is this case |

The reason is in the state. Every apply writes the provider's schema version into it, even an apply that changes nothing. An older
provider may not be able to read that. The plan then stops with `Resource instance managed by newer provider version`, and
`-refresh=false` does not help. From azurerm 5.6, `azurerm_storage_container` is at schema version 2, and every site has one. The last
4.x release, 4.81.0, reads only version 1.

### What you cannot undo

- Purge protection of a vault, once it is on.
- The retention period of deleted secrets, which Azure fixes when it creates the vault.
- A change of `geo_redundant_backup`, which replaces the MySQL server.
- An upgrade of the MySQL major version.
- The removal of a site.
- `staging_slot_enabled = false` on a site that has a slot.
- `storage_key_secret_enabled = false` in a vault without purge protection.
- A provider upgrade that raised a schema version in the state, such as azurerm 4.x to 5.x.

### If the state itself is damaged

Go to [Recover the Terraform state](operations/recover-the-state.md).

## Sources

- `modules/wordpress-site/main.tf`, `modules/wordpress-site/variables.tf`, `modules/app-service/main.tf` and
  `modules/cloudflare/page-rules.tf`
- [Dependency lock file](https://developer.hashicorp.com/terraform/language/v1.9.x/files/dependency-lock) and
  [`terraform providers lock`](https://developer.hashicorp.com/terraform/cli/v1.9.x/commands/providers/lock)
- [GitHub: deployments and environments](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments)
- [Azure App Service: staging slots](https://learn.microsoft.com/en-us/azure/app-service/deploy-staging-slots) and
  [autoscale](https://learn.microsoft.com/en-us/azure/app-service/manage-automatic-scaling)

## Next step

[Set up alerts](operations/alerting.md).
