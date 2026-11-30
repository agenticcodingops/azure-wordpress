# Setup from a clean machine

The repository requires Terraform `>= 1.6.0`; CI currently checks Terraform `1.17.2` and the consumer version `1.9.8` ([README prerequisites](../../README.md#prerequisites), [validation workflow](../../.github/workflows/validate.yml)).
Use Terraform `1.9.8` for the first-deployment example because that exact configuration was tested with that version ([getting started](../getting-started.md#prerequisites), [test record](../getting-started.md#how-this-configuration-was-tested)).
The repository does not pin versions of Git, Azure CLI, GitHub CLI, or a package manager, so their installation commands and versions are **UNVERIFIED** ([getting-started prerequisites](../getting-started.md#prerequisites), [deployment prerequisites](../deployment-guide.md#prerequisites)).

1. Install Git, Azure CLI, GitHub CLI, and Terraform `1.9.8`; only the Terraform version is verified by the repository ([validation workflow](../../.github/workflows/validate.yml), [getting started prerequisites](../getting-started.md#prerequisites)).
2. Clone the public repository and install its local hooks; the hook installer is required once per fresh clone ([contributor instructions](../../AGENTS.md#setup--once-per-clone)).

   ```bash
   git clone https://github.com/agenticcodingops/azure-wordpress.git
   cd azure-wordpress
   sh .githooks/install.sh
   terraform version
   ```

3. **[PERSON APPROVES]** Sign in to Azure as an administrator and create the remote state account, protected containers, lock, and separate CI identities by running the exact commands in deployment steps 1 and 2 ([state commands](../deployment-guide.md#step-1-create-the-state-store), [identity commands](../deployment-guide.md#step-2-create-the-ci-identities)).
4. **[PERSON DECIDES]** Register the listed Azure resource providers when the provider is configured with `resource_provider_registrations = "none"`; add `Microsoft.Cdn` when using Front Door ([deployment prerequisites](../deployment-guide.md#prerequisites)).
5. Create `infra/nonprod/main.tf` and `infra/nonprod/backend.hcl` from the v5.0.0 example, replacing every placeholder and using no real secret in either file ([getting-started configuration](../getting-started.md#the-configuration)).
6. From that directory, initialize without a backend and create the provider lock file for the four documented platforms ([getting started step 4](../getting-started.md#step-4-lock-the-provider-versions)).

   ```bash
   cd infra/nonprod
   terraform init -backend=false
   terraform providers lock -platform=linux_amd64 -platform=darwin_arm64 -platform=darwin_amd64 -platform=windows_amd64
   git add .terraform.lock.hcl
   ```

7. **[PERSON APPROVES]** Open a pull request, let CI run the following plan, and do not merge until the four documented plan checks pass ([getting started steps 5 and 6](../getting-started.md#step-5-open-a-pull-request)).

   ```bash
   terraform init -input=false -backend-config=backend.hcl
   terraform plan -input=false -lock-timeout=10m
   ```

8. Merge, then let the non-production job create and apply a saved plan with these commands ([getting started step 7](../getting-started.md#step-7-merge-and-apply)).

   ```bash
   terraform plan -input=false -lock-timeout=10m -out=tfplan
   terraform apply -input=false -lock-timeout=10m tfplan
   ```

9. **[PERSON DECIDES]** Run every verification in the guide and stop both apps if either host exposes the WordPress installer ([getting started step 8](../getting-started.md#step-8-sign-in-and-check-the-installer-is-closed), [verification commands](../getting-started.md#verify)).
10. Azure acceptance of this clean-machine sequence is **UNVERIFIED** by the recorded mock test because that test never called Azure and was not rerun at v5.0.0 ([test record](../getting-started.md#how-this-configuration-was-tested)).
