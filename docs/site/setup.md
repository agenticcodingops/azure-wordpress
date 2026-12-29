# Setup from a clean machine

The repository requires Terraform `>= 1.6.0`; CI currently checks Terraform `1.17.2`, the consumer version `1.9.8` and, with `init` and `validate` only, `1.6.6` ([README prerequisites](../../README.md#prerequisites), [validation workflow](../../.github/workflows/validate.yml)). CI also runs `init` and `validate` with OpenTofu, but not the test suites, because most of them do not pass there yet. No deployment with OpenTofu is recorded ([README limits](../../README.md#limits)).
Use Terraform `1.9.8` for the first-deployment example; the v4.1.1 configuration was mock-tested with that version ([getting started](../getting-started.md#before-you-start), [test record](../getting-started.md#how-this-configuration-was-tested)).
The repository does not pin versions of Git, Azure CLI, GitHub CLI, or a package manager, so their installation commands and versions are **UNVERIFIED** ([getting-started prerequisites](../getting-started.md#before-you-start), [deployment prerequisites](../set-up-the-pipeline.md#before-you-start)).

1. Install Git, Azure CLI, GitHub CLI, and Terraform `1.9.8`; only the Terraform version is verified by the repository ([validation workflow](../../.github/workflows/validate.yml), [getting started prerequisites](../getting-started.md#before-you-start)).
2. Create or use a GitHub repository you control for the consumer configuration, clone it, and work from its root. You need admin rights to create the pipeline's GitHub environment. The configuration fetches the module through its pinned `?ref=` source ([getting-started prerequisites](../getting-started.md#before-you-start), [configuration](../getting-started.md#step-2-write-the-configuration)).
3. **[PERSON APPROVES]** Sign in to Azure as an administrator and create, in the nonprod subscription, the remote state account, its nonprod container, the lock, and the nonprod CI identity by running the exact commands in steps 1 and 2 of the pipeline guide ([state commands](../set-up-the-pipeline.md#step-1-create-the-state-store), [identity commands](../set-up-the-pipeline.md#step-2-create-the-sign-in-identity)).
4. **[PERSON APPROVES]** Prepare the [workload groups and imports](../set-up-the-pipeline.md#prepare-the-workload-groups). Register the listed Azure resource providers and configure the provider with `resource_provider_registrations = "none"`; add `Microsoft.Cdn` when using Front Door ([registration commands](../set-up-the-pipeline.md#if-you-turn-off-automatic-registration)).
5. Lay out `infra/nonprod`, write the pipeline's nonprod plan and apply jobs, and create the `nonprod` GitHub environment by following steps 3 to 5 of the pipeline guide. The pipeline must plan on pull requests and apply from `main` ([root layout](../set-up-the-pipeline.md#step-4-create-the-folder-for-the-test-environment), [pipeline](../set-up-the-pipeline.md#step-5-add-the-workflow)).
6. **[PERSON APPROVES]** Open the first pull request with these files and merge it after `plan-nonprod` passes. Then protect the `main` branch and check the set-up, by following steps 6 to 8 of the pipeline guide. Do not leave out the protection: without it, a direct push to `main` changes Azure with no plan that anybody has read ([first pull request](../set-up-the-pipeline.md#step-6-open-the-first-pull-request), [branch protection](../set-up-the-pipeline.md#step-7-protect-the-main-branch), [checks](../set-up-the-pipeline.md#step-8-check-the-set-up)).
7. On a new branch, replace the placeholder `infra/nonprod/main.tf` with the v5.1.0 example, change its names, and write no real secret in it. Keep `infra/nonprod/backend.hcl` as it is ([getting-started configuration](../getting-started.md#step-2-write-the-configuration)).
8. From that directory, initialize without a backend and create the provider lock file for the four documented platforms ([getting started step 3](../getting-started.md#step-3-lock-the-provider-versions)).

   ```bash
   cd infra/nonprod
   terraform init -backend=false
   terraform providers lock -platform=linux_amd64 -platform=darwin_arm64 -platform=darwin_amd64 -platform=windows_amd64
   git add .terraform.lock.hcl
   ```

9. **[PERSON APPROVES]** Open a pull request, let CI run the following plan, and do not merge until the four documented plan checks pass ([getting started steps 4 and 5](../getting-started.md#step-4-open-a-pull-request)).

   ```bash
   terraform init -input=false -backend-config=backend.hcl
   terraform plan -input=false -lock-timeout=10m
   ```

10. Merge, when somebody who can stop the web app at once is ready, then let the non-production job create and apply a saved plan with these commands ([who that is](../getting-started.md#before-you-start), [getting started step 6](../getting-started.md#step-6-merge-and-let-github-create-the-site)).

    ```bash
    terraform plan -input=false -lock-timeout=10m -out=tfplan
    terraform apply -input=false -lock-timeout=10m tfplan
    ```

11. **[PERSON DECIDES]** Run every verification in the guide and stop both apps if either host exposes the WordPress installer ([getting started step 7](../getting-started.md#step-7-check-the-installer-then-sign-in), [verification commands](../getting-started.md#step-8-check-the-rest)).
12. Azure acceptance of this clean-machine sequence is **UNVERIFIED** by the recorded mock test because that test never called Azure and was not rerun at v5.0.0 or v5.1.0 ([test record](../getting-started.md#how-this-configuration-was-tested)).
