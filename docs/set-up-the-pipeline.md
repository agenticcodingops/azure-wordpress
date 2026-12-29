# Set up the pipeline

A pipeline is an automated job that runs Terraform for you. You set it up once, before your first site. When you finish
this page, you have:

- a protected place for Terraform's state, which is its record of everything it created;
- a sign-in that lets GitHub change your test subscription, with no password stored in GitHub;
- a GitHub workflow that shows a plan on each pull request, and applies it after you merge.

This page sets up one test environment, called `nonprod`. It creates no WordPress site. You add production later, in
[Prepare for production](deployment-guide.md).

<img src="assets/from-empty-folder-to-site.svg" width="520" alt="From an empty folder to a running site, in eight steps. On your computer: 1, check the configuration. This needs no Azure account. Once, by an administrator: 2, create the state store. 3, create the sign-in for GitHub. 4, add the workflow. For each site: 5, open a pull request. 6, read the plan. 7, merge, and GitHub creates the site. 8, sign in and change the password.">

This page covers the part "Once, by an administrator" in the picture. Its own steps have other numbers.

## Before you start

You need:

- **One Azure subscription** for nonprod. Use a second subscription when you add production.
- An administrator who can create resources and [assign Azure roles](https://learn.microsoft.com/en-us/azure/role-based-access-control/role-assignments-steps).
- **A GitHub repository** where you have admin rights. The steps use GitHub Actions. Other CI systems work the same way,
  with their own OIDC issuer and subject.
- **The Azure CLI (`az`) and the GitHub CLI (`gh`)**, both signed in.
- **A Bash shell.** On Windows, use WSL or Git Bash. In Git Bash, run `export MSYS_NO_PATHCONV=1` first. Without it, Git
  Bash rewrites values that start with `/subscriptions/`. On a Mac, run `bash` first, because the normal shell there reads
  some of the commands differently.

Every name in the commands is an example. Replace `sttfstateexample` (a storage account name must be unique in all of
Azure), `ORG/REPO` and each value in angle brackets. You can keep the other names.

### Choose the scopes before you start

Keep one state account per environment. Losing one account then affects only that environment.
Keep the state account and the deploy identity in separate groups outside all site and shared plan groups.
The modules manage their groups. An administrator creates each workload group first. Terraform imports it.
Give CI [Contributor](https://learn.microsoft.com/en-us/azure/role-based-access-control/built-in-roles/privileged#contributor)
only on the groups it deploys. With Contributor on the whole subscription, even separate groups
cannot protect state or identities. CI could enable shared keys and list them, or add a federated
sign-in to another identity. [Azure role scopes](https://learn.microsoft.com/en-us/azure/role-based-access-control/scope-overview)

### Option: a shared management subscription

Choose this if CI needs Contributor on a whole workload subscription, or if one team manages state
for many subscriptions. Existing adopters using this layout need to change nothing.

- Step 1: set `state_sub` to the separate subscription. You may reuse one account with a separate
  container per environment. Losing that account then affects both environments. Create its lock once.
- Step 2: create the identities in that separate subscription too. Assign only the container data role
  there. Assign workload roles in the environment subscription. Use the same deployment region in both setups. If you use subscription Contributor
  there, assign it to the environment identity at `/subscriptions/$env_sub` in Azure role assignments.
  Omit the group bootstrap, import and custom lookup role. Terraform creates its groups.
- In step 8 check each identity in both subscriptions. The only assignment allowed in the separate
  subscription is its own container role. Keep the production identity separate from the nonprod identity.

## Step 1: Create the state store

An Azure administrator does this step. **Every command creates or changes something in Azure.**

The state holds secrets in plain text: the database password, the storage account key and the Application Insights
connection string. Protect the state store as carefully as those secrets.

```bash
# Replace these example values before running the commands.
env_sub='REPLACE-WITH-NONPROD-SUBSCRIPTION-ID'
state_sub="$env_sub"
state_account=sttfstateexample
container=tfstate-nonprod
```

Use the values for your chosen layout in the remaining commands.

```bash
az group create --subscription "$state_sub" --name rg-tfstate-example --location eastus

az storage account create --subscription "$state_sub" --name "$state_account" --resource-group rg-tfstate-example \
  --location eastus --sku Standard_LRS --kind StorageV2 --min-tls-version TLS1_2 \
  --allow-blob-public-access false --allow-shared-key-access false

az storage account blob-service-properties update --subscription "$state_sub" --account-name "$state_account" \
  --resource-group rg-tfstate-example --enable-versioning true \
  --enable-delete-retention true --delete-retention-days 30 \
  --enable-container-delete-retention true --container-delete-retention-days 30

az storage container-rm create --subscription "$state_sub" --storage-account "$state_account" \
  --name "$container" --resource-group rg-tfstate-example

az lock create --subscription "$state_sub" --name tfstate-protect --lock-type CanNotDelete \
  --resource-group rg-tfstate-example
```

You now have a storage account with one container, `tfstate-nonprod`. Each setting has a purpose:

| Setting | What it does | What it does not do |
| --- | --- | --- |
| Shared keys off | Only identities in Microsoft Entra ID can read the state. Terraform then needs `use_azuread_auth = true`, which step 4 sets | |
| Versioning and blob soft delete | You can get back an earlier state file after a bad write or a deletion, for 30 days | They do not survive if the container or the account is deleted |
| Container soft delete | You can restore a deleted container, with its versions, for 30 days | |
| `CanNotDelete` lock | Nobody can delete the account or its resource group through Azure Resource Manager | It does not stop the deletion of a container through the storage data API. The identity's data role allows that |

Without the lock, a deleted account can be recovered only within 14 days, and Azure does not guarantee it
([Microsoft Learn](https://learn.microsoft.com/en-us/azure/storage/common/storage-account-recover)).

The lock does not affect reading, writing or locking the state. It does block the removal of role assignments and
diagnostic settings in the resource group. To change the identity's role later, remove the lock, make the change and
create the lock again.

Terraform locks the state while it runs, so two jobs cannot write to it at the same time.

## Step 2: Create the sign-in identity

An Azure administrator does this step. **It changes Azure.**

GitHub signs in with OIDC. GitHub gives each job a short-lived token, and Azure accepts it only if the token's subject
matches exactly. The subject says which repository and which kind of job is asking. Check each subject before you save
it, because it decides who can deploy.

First read how your repository's subjects start:

```bash
# Stop if this repository customises its subject. The credentials below use the default format, a custom
# template replaces that format, and none of them would then match a real token.
[ "$(gh api repos/ORG/REPO/actions/oidc/customization/sub --jq .use_default)" = "true" ] \
  || { echo "custom subject template: read a real token's subject first"; exit 1; }

prefix=$(gh api repos/ORG/REPO/actions/oidc/customization/sub --jq '.sub_claim_prefix | strings | select(length > 0)')
echo "$prefix"   # repo:ORG/REPO, or repo:ORG@<owner-id>/REPO@<repo-id> for an immutable subject
[ -n "$prefix" ] || { echo "no sub_claim_prefix: read a real token's subject first"; exit 1; }
```

The `exit 1` closes the shell when a check fails, so read the message. If you see one of the two messages, do not guess
the subject. Read it from a real token, for example with GitHub's `github/actions-oidc-debugger` action.

Register Microsoft.ManagedIdentity in the subscription that holds the identities if needed. Then create the identity and its two sign-ins, one for pull requests and one for the `nonprod` environment:

```bash
# Keep the values from step 1 in this shell.

az group create --subscription "$state_sub" --name rg-identities-example --location eastus

az identity create --subscription "$state_sub" --name id-wordpress-nonprod \
  --resource-group rg-identities-example --location eastus

az identity federated-credential create --subscription "$state_sub" --name github-pull-request \
  --identity-name id-wordpress-nonprod --resource-group rg-identities-example \
  --issuer https://token.actions.githubusercontent.com \
  --subject "$prefix:pull_request" --audiences api://AzureADTokenExchange

az identity federated-credential create --subscription "$state_sub" --name github-env-nonprod \
  --identity-name id-wordpress-nonprod --resource-group rg-identities-example \
  --issuer https://token.actions.githubusercontent.com \
  --subject "$prefix:environment:nonprod" --audiences api://AzureADTokenExchange
```

Read the object ID of the environment identity. Use the same shell as step 1.

```bash
principal_id=$(az identity show --subscription "$state_sub" --name id-wordpress-nonprod \
  --resource-group rg-identities-example --query principalId -o tsv)
```

Grant the container role with that object ID.

```bash
container_scope="/subscriptions/$state_sub/resourceGroups/rg-tfstate-example/providers/Microsoft.Storage/storageAccounts/$state_account/blobServices/default/containers/$container"
az role assignment create --subscription "$state_sub" --assignee-object-id "$principal_id" \
  --assignee-principal-type ServicePrincipal --role "Storage Blob Data Owner" --scope "$container_scope"
```

The state role follows the documentation of Terraform 1.9. The documentation of newer versions recommends Storage Blob
Data Contributor on the container. If you run a newer Terraform, use the role that its documentation names.

> [!WARNING]
> **A pull request runs its own code with this identity.** Anyone who can open a pull request in the repository can act as
> the identity while the plan runs. Never give it a role on production, and never let production share its state container.

### Prepare the workload groups

**UNVERIFIED on Azure.** Do this before planning the first site and each additional site.
Use an administrator. Register the [resource providers](#if-you-turn-off-automatic-registration) first.
Set `resource_provider_registrations = "none"` in each root.

For the first test site, use the names below. For another site, substitute its project, site,
location and environment suffix. Use an empty group reserved for this module.

```bash
site_group=rg-example-examplewp01-np
az group create --subscription "$env_sub" --name "$site_group" --location eastus
az role assignment create --subscription "$env_sub" --assignee-object-id "$principal_id" \
  --assignee-principal-type ServicePrincipal --role Contributor \
  --scope "/subscriptions/$env_sub/resourceGroups/$site_group"
```

In the root that calls the module, add this block alongside the module call. Replace the ID
with the ID of the group you just created. Match the module's location. Terraform can add its tags.

```hcl
import {
  to = module.wordpress.azurerm_resource_group.main
  id = "/subscriptions/<environment-subscription-id>/resourceGroups/rg-example-examplewp01-np"
}
```

For a site map the address is `module.wordpress_sites["<site-key>"].azurerm_resource_group.main`.
For a new shared plan, repeat the group and role commands with `rg-<project>-shared-<np|prod>`.
Import that group at `module.shared.azurerm_resource_group.shared`. Review each import ID before
applying. Remove the import block after it enters state, before renaming or removing the module.

### Subscription permissions for the provider

An administrator defines a custom role per environment and assigns it to the identity at the
environment subscription. Name it `WordPress provider checks nonprod` or `WordPress provider checks production` as appropriate. Leave data actions empty.
The proposed actions below are **UNVERIFIED on Azure**. Test a complete create and removal in nonprod.
Stop on an unexplained denial. Keep Contributor scoped to the workload groups.

| Actions | Why |
| --- | --- |
| `Microsoft.Resources/subscriptions/providers/read`, `Microsoft.Resources/subscriptions/locations/read` | Read registered providers and available locations. [Resource Manager permissions](https://learn.microsoft.com/en-us/azure/role-based-access-control/permissions/management-and-governance) |
| `Microsoft.Storage/checkNameAvailability/read`, `Microsoft.Web/checkNameAvailability/read` | Check global storage and web app names. [Storage](https://learn.microsoft.com/en-us/azure/role-based-access-control/permissions/storage), [Web](https://learn.microsoft.com/en-us/azure/role-based-access-control/permissions/web-and-mobile) |
| `Microsoft.DBforMySQL/checkNameAvailability/action`, `Microsoft.DBforMySQL/locations/checkNameAvailability/action` | Check MySQL server names at subscription or location scope. [Database permissions](https://learn.microsoft.com/en-us/azure/role-based-access-control/permissions/databases) |
| `Microsoft.KeyVault/checkNameAvailability/read`, `Microsoft.KeyVault/deletedVaults/read`, `Microsoft.KeyVault/locations/deletedVaults/read` | Check a vault name, list deleted vaults and look up a deleted vault in its region. [Key Vault permissions](https://learn.microsoft.com/en-us/azure/role-based-access-control/permissions/security) |
| `Microsoft.KeyVault/locations/deletedVaults/purge/action` | Purge a deleted vault when purge protection is off. This can permanently remove **any** such vault in that subscription. [Key Vault recovery](https://learn.microsoft.com/en-us/azure/key-vault/general/key-vault-recovery) |

Use the [custom role editor](https://learn.microsoft.com/en-us/azure/role-based-access-control/custom-roles-portal).
Give it no role assignment, registration, key listing or identity management rights.
The [storage data role](https://learn.microsoft.com/en-us/azure/role-based-access-control/built-in-roles/storage#storage-blob-data-owner)
belongs only on the container.

### When the subject changes

GitHub has two default formats. Repositories that were created, renamed or transferred after 15 July 2026 use
`repo:ORG@OWNER_ID/REPO@REPO_ID`. So do older ones that opted in, in the repository or the organisation. Other
repositories use `repo:ORG/REPO`. The command above reads the right one for you.

GitHub's API returns `sub_claim_prefix`, but its REST reference does not list that field yet.

If you rename or transfer the repository, or opt in to the new format, the subject changes and every sign-in fails. Create
the new credential next to the old one, run the workflow, then delete the old one
([GitHub](https://docs.github.com/en/actions/reference/security/oidc#immutable-subject-claims),
[Microsoft Learn](https://learn.microsoft.com/en-us/entra/workload-id/workload-identities-github-immutable-subjects)).
A subject that holds only names can be used by someone else who takes the same names later. Owners of older repositories
can opt in to the new format in the OIDC settings of the repository or the organisation.

## Step 3: Create the GitHub environment and the variables

A GitHub administrator does this step. **It changes the settings of the repository.**

1. In the repository, open **Settings**, then **Environments**. Create an environment named `nonprod`. It needs no rules
   for a test site.
2. Read the identity's client ID, in the shell that you used for step 2:

   ```bash
   az identity show --subscription "$state_sub" --name id-wordpress-nonprod \
     --resource-group rg-identities-example --query clientId -o tsv
   ```

3. Open **Settings**, then **Secrets and variables**, then **Actions**. Add three **repository** variables:

   | Variable | Value |
   | --- | --- |
   | `AZURE_TENANT_ID` | The ID of your Microsoft Entra tenant |
   | `NONPROD_CLIENT_ID` | The client ID that you read above |
   | `NONPROD_SUBSCRIPTION_ID` | The ID of the nonprod subscription |

These IDs are not secrets. Do not add them as variables of the environment: GitHub gives those only to jobs that name the
environment
([GitHub](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments)). The plan job
for pull requests names none, so it could not read them. Do not add an environment to that job either. It would change the
subject of its token, and Azure would refuse the sign-in.

## Step 4: Create the folder for the test environment

Start a new branch in your repository. Create two files in the folder `infra/nonprod`.

`infra/nonprod/backend.hcl` tells Terraform where its state is. It holds no secret:

```hcl
resource_group_name  = "rg-tfstate-example"
storage_account_name = "sttfstateexample" # use the account from step 1
container_name       = "tfstate-nonprod"
key                  = "wordpress.tfstate"
use_azuread_auth     = true
```

`infra/nonprod/main.tf` is a placeholder. It creates nothing, and you replace it in the next guide:

```hcl
terraform {
  required_version = ">= 1.6.0"

  # The values come from backend.hcl at "terraform init".
  backend "azurerm" {}
}
```

Each environment has a folder of its own. When you add production, the repository looks like this:

```text
infra/
  nonprod/
    main.tf               # module calls with environment = "nonprod"
    backend.hcl           # container_name = "tfstate-nonprod"
    .terraform.lock.hcl   # you create it in the next guide
  production/             # later, in "Prepare for production"
    main.tf
    backend.hcl
    .terraform.lock.hcl
```

## Step 5: Add the workflow

On the same branch, create `.github/workflows/infrastructure.yml`. Replace each `<commit-sha>` with the full commit SHA of
the release of that action that you want to use. A tag can be moved to other code later, and a commit SHA cannot.

```yaml
name: infrastructure

on:
  pull_request:
    branches: [main]
  push:
    branches: [main]

permissions:
  contents: read
  id-token: write # lets each job request a GitHub OIDC token

env:
  ARM_USE_OIDC: "true"
  ARM_USE_AZUREAD: "true"
  ARM_TENANT_ID: ${{ vars.AZURE_TENANT_ID }}

jobs:
  plan-nonprod:
    if: github.event_name == 'pull_request'
    runs-on: ubuntu-latest
    env:
      ARM_CLIENT_ID: ${{ vars.NONPROD_CLIENT_ID }}
      ARM_SUBSCRIPTION_ID: ${{ vars.NONPROD_SUBSCRIPTION_ID }}
    defaults:
      run:
        working-directory: infra/nonprod
    steps:
      - uses: actions/checkout@<commit-sha>
      - uses: hashicorp/setup-terraform@<commit-sha>
        with:
          terraform_version: 1.9.8
      - run: terraform init -input=false -backend-config=backend.hcl
      - run: terraform plan -input=false -lock-timeout=10m

  apply-nonprod:
    if: github.event_name == 'push'
    runs-on: ubuntu-latest
    environment: nonprod
    concurrency: nonprod
    env:
      ARM_CLIENT_ID: ${{ vars.NONPROD_CLIENT_ID }}
      ARM_SUBSCRIPTION_ID: ${{ vars.NONPROD_SUBSCRIPTION_ID }}
    defaults:
      run:
        working-directory: infra/nonprod
    steps:
      - uses: actions/checkout@<commit-sha>
      - uses: hashicorp/setup-terraform@<commit-sha>
        with:
          terraform_version: 1.9.8
      - run: terraform init -input=false -backend-config=backend.hcl
      - run: terraform plan -input=false -lock-timeout=10m -out=tfplan
      - run: terraform apply -input=false -lock-timeout=10m tfplan
```

The first job, `plan-nonprod`, runs on each pull request and changes nothing in Azure. The second job, `apply-nonprod`, runs
after each merge to `main`. It makes a new plan and applies that plan at once, with no pause.

This workflow has no production job on purpose. A production job runs after each change on `main`, and it would fail
because you have no `infra/production` folder and no production identity yet.

Keep `concurrency` and `-lock-timeout`:

- `concurrency: nonprod` runs one apply at a time. If a newer apply is waiting, it replaces the older one that waits, and
  it applies `main` as it is then.
- A plan on a pull request also locks the state. `-lock-timeout=10m` makes a job wait for the lock. Without it, Terraform
  tries once and fails.
- Do not put `plan-nonprod` in the `nonprod` group. A new job in a group cancels the one that waits, so a plan could cancel
  an apply.

## Step 6: Open the first pull request

1. Open a pull request with the three new files. The `plan-nonprod` job starts.
2. Read its log. Expect `No changes.` near the end. The job signed in to Azure and read its state container.
3. Merge the pull request. The `apply-nonprod` job starts on `main`. Expect it to pass and to add nothing.

Both sign-ins now work. This does not yet prove that the identity can create resources in the nonprod subscription. The
first site proves that.

If a job fails, find the message here:

| Message | What to do |
| --- | --- |
| `AADSTS700213` | Azure prints the subject that the token carried. Correct the credential only if that text is your repository's prefix, followed by exactly `pull_request` or `environment:nonprod` |
| `No such file or directory` for `infra/nonprod` | The folder is not in the pull request. Add both files of step 4 |
| A 403 from the storage account | The state role of step 2 is missing, or it is new. A new role can take up to 10 minutes to work |

## Step 7: Protect the main branch

Do this now, and not earlier. GitHub accepts a check as required only when it has passed in the repository in the last
seven days
([GitHub](https://docs.github.com/en/pull-requests/collaborating-with-pull-requests/collaborating-on-repositories-with-code-quality-features/troubleshooting-required-status-checks)).
`plan-nonprod` passed in step 6.

Open **Settings**, then **Rules**, then **Rulesets**. Create a branch ruleset for `main`, with no bypass actors, and turn on:

| Rule | Two or more people | You work alone |
| --- | --- | --- |
| Require a pull request before merging | On, with at least 1 approval | On, with 0 approvals. GitHub does not let you approve your own pull request |
| Require status checks to pass | `plan-nonprod` | `plan-nonprod` |
| Block force pushes | On | On |
| Restrict deletions | On | On |

Without this ruleset, anyone who can write to the repository can push straight to `main`, and Azure changes with no plan
that anybody has read.

If you work alone, you are the only control. Read each plan yourself before you merge, and do not count the pull request
as a second opinion.

On GitHub's lowest plan, rulesets work only in public repositories. Without them, treat everyone who can write to the
repository as someone who can change the nonprod subscription.

## Step 8: Check the set-up

1. The `main` branch is protected:

   ```bash
   gh api repos/ORG/REPO/rules/branches/main --jq '[.[].type] | unique'
   ```

   Expect `pull_request`, `required_status_checks`, `non_fast_forward` and `deletion`. If you use classic branch protection instead of
   a ruleset, read `repos/ORG/REPO/branches/main/protection`.

2. The state store has its lock:

   ```bash
   az lock list --subscription "$state_sub" --resource-group rg-tfstate-example -o table
   ```

   Expect `tfstate-protect`.

3. As an administrator, audit the identity's assignments. Use the values from steps 1 and 2.
   Run this for each environment identity. Inspect every subscription holding state or identities,
   including the other environment when you add it.

   ```bash
   az role assignment list --subscription "$state_sub" --all --include-groups \
     --assignee "$principal_id" --query "[].{role:roleDefinitionName,scope:scope}" -o table
   ```

   Check parent scopes separately. With `--all`, the CLI lists assignments in the subscription.
   An explicit scope includes inherited assignments. Repeat for each subscription you audit.

   ```bash
   az role assignment list --subscription "$state_sub" --scope "/subscriptions/$state_sub" \
     --include-inherited --include-groups --assignee "$principal_id" \
     --query "[].{role:roleDefinitionName,scope:scope}" -o table
   ```

   **Fail the check** on any assignment outside the following list, any missing expected grant or
   any failed query. For a custom role, inspect its current actions and data actions.
   A familiar name alone proves nothing.

   - Its storage data role on exactly its own container.
   - In its own workload subscription only, Contributor on the named site and shared groups,
     the custom subscription actions listed in step 2 and, if used, lock rights on those workload groups.
   - With the [separate subscription option](#option-a-shared-management-subscription), allow
     subscription Contributor only in its workload subscription. Repeat the command with
     `--subscription "$env_sub"` there. There must be no assignment in the other workload subscription.

   Fail on any grant that allows key listing, changing the state account or changing an identity
   in the protected groups. Give CI no role assignment on the identities' group or its children.
   For a repeatable check, keep the expected role and scope pairs under review. The following
   example checks all direct grants inside the state subscription. Use one tab between fields.
   This example assumes the first site group has been prepared. Adapt the expected lines to the approved groups and lock roles.
   Build the list from step 2, never by copying the actual assignments.

   ```bash
   (
     set -eu
     expected=$(printf 'Storage Blob Data Owner\t%s' "$container_scope")
     if [ "$state_sub" = "$env_sub" ]; then
       expected+=$'\n'$(printf 'Contributor\t/subscriptions/%s/resourceGroups/%s' "$env_sub" "$site_group")
       environment=nonprod # use production when checking its identity
       expected+=$'\n'$(printf 'WordPress provider checks %s\t/subscriptions/%s' "$environment" "$env_sub")
     fi
     actual=$(az role assignment list --subscription "$state_sub" --all --include-groups \
       --assignee "$principal_id" --query "[].[roleDefinitionName,scope]" -o tsv)
     diff -u <(printf '%s\n' "$expected" | sort) <(printf '%s\n' "$actual" | sort)
   )
   ```

4. The identity belongs to no group. Expect no output:

   ```bash
   az rest --subscription "$state_sub" --method get \
     --url "https://graph.microsoft.com/v1.0/servicePrincipals/$principal_id/transitiveMemberOf?\$select=displayName" \
     --query "value[].displayName" -o tsv
   ```

## If you turn off automatic registration

An administrator registers these providers once per workload subscription. Set `env_sub`
to that subscription. Include `Microsoft.Cdn` for Front Door. **This changes Azure.**

```bash
for ns in Microsoft.Web Microsoft.DBforMySQL Microsoft.KeyVault Microsoft.Storage Microsoft.Network \
          Microsoft.OperationalInsights Microsoft.Insights Microsoft.AlertsManagement; do
  az provider register --subscription "$env_sub" --namespace "$ns" --wait
done
```

## Sources

- [Terraform `azurerm` backend, version 1.9](https://developer.hashicorp.com/terraform/language/v1.9.x/backend/azurerm)
  and [the current version](https://developer.hashicorp.com/terraform/language/backend/azurerm)
- [Sensitive data in state](https://developer.hashicorp.com/terraform/language/v1.9.x/state/sensitive-data)
- [AzureRM provider: OIDC authentication](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/guides/service_principal_oidc)
- [GitHub: subjects of OIDC tokens](https://docs.github.com/en/actions/reference/security/oidc)
- [Azure Blob Storage: soft delete](https://learn.microsoft.com/en-us/azure/storage/blobs/soft-delete-blob-overview)

## Next step

[Deploy a first test site](getting-started.md).
