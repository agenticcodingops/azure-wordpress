---
name: verify-terraform-offline
description: "Use to verify a Terraform module change without Azure credentials: committed test suites, terraform console, mock-provider plan differentials."
---

Part of the project guidance. Section names mentioned here are in [CLAUDE.md](../../../CLAUDE.md) or the files its index lists.

## Verifying a Change Without Azure Credentials

Committed plan-only suites live in each module's `test-suites/` directory. Run them with
Terraform 1.9.8 after `terraform init -backend=false`, for example
`terraform -chdir=modules/wordpress-site test -test-directory=test-suites`. CI runs these in both the
`Validate` and the consumer-version matrices, through `scripts/tests/run_module_suite.sh`. Except for the Cloudflare suite described below, every provider used by a suite must be mocked, including `azapi` even though
it remains only as a provider requirement. Mocks require Terraform 1.7 or newer; the
modules' supported CLI floor is unchanged. Keeping fixtures outside the default
`tests/` directory lets Terraform 1.6 initialize modules without parsing mock syntax. Test execution needs no credentials or
external provider API calls; initialization may download providers unless a local mirror or
cache is already populated. See CONTRIBUTING.md for the all-module loop and mutation
checks that prove assertions catch inverted conditions.

Run the Cloudflare suite with `python3 scripts/tests/run_cloudflare_suite.py --terraform <1.9.8-binary>`.
Terraform 1.9.8 cannot populate a computed nested list through a mock or data override:
object defaults yield an empty list and list values fail type checking. The runner serves
a deterministic zones response on `127.0.0.1:18765` while the real provider plans all four
cases. The suite pins its API endpoint to that loopback address and uses a dummy token;
it needs no cloud credentials. The port must be free; the runner closes it on completion.

A real `terraform plan` needs credentials (`modules/key-vault` has
`data "azurerm_client_config"`). Two additional techniques help inspect changes
without cloud credentials:

**1. `terraform console` for expression semantics.** Run against the real module, not a copy, with `TF_DATA_DIR` pointed outside the repo. This is how you prove an environment-aware default actually fires:

```bash
export TF_DATA_DIR=<scratch>/tfdata
terraform -chdir=modules/wordpress-site init -backend=false
BASE="-var project_name=x -var site_name=x -var location=eastus \
      -var tenant_id=00000000-0000-0000-0000-0000000000aa -var custom_domain=x.example.com"
echo 'jsonencode({raw=var.<new_var>, resolved=local.<x>_config})' \
  | terraform -chdir=modules/wordpress-site console $BASE -var environment=production
```

Wrap in `jsonencode()` — bare `null` prints as a blank line and is easy to misread as "no output". Confirm the raw variable is `null` (or the `coalesce` fallback is dead code) and that an explicit `false` survives: `coalesce` skips `null` but **keeps `false` and `0`**, and skips `""`. Delete any `.terraform.lock.hcl` it leaves behind.

**2. `terraform test` with `mock_provider` for a real plan.** Mocks the whole credential surface — with `cdn_provider = "direct"` the only live data source in the tree is `data.azurerm_client_config.current`, so one `mock_data` block suffices. The strongest available proof of backward compatibility is a **before/after plan differential**: extract `origin/main` and your working tree with `git archive` (use `git stash create` for the latter, so both sides are extracted identically and line-ending differences don't show up as spurious diffs), drop a byte-identical fixture in each, share one `.terraform.lock.hcl`, and diff the `-verbose` output. An empty diff means no plan change.

Two constraints, both discovered the hard way:

- Either tier works as a fixture since v4.0.1 (`app_service = { sku_name = "B1" }` or `"S1"`). Through v4.0.0, `azurerm_key_vault_access_policy.staging_slot` counted on `module.app_service.staging_slot_principal_id != null`, which is unknown on a greenfield S\*/P\* plan, so every first S\*/P\* plan failed with `Invalid count argument` — real deploys too, not just mocks. It now counts on the SKU, mirroring `local.sku_supports_slots`. Measured on TF 1.9.8: S1 dedicated and S1 shared-plan plans pass, and a B1 plan is byte-identical before and after the fix.
- Guard against vacuous results: an empty diff between two *failures* is also empty. Assert exit code 0, grep that the resource was positively planned, and grep its actual attribute values. The fixture's names must pass the module's own validation (`project_name` 2–24 chars, `site_name` 2–22): with `site_name = "x"` both sides fail on variables before any plan, identically.

Limits worth stating in any report: these are greenfield **create** plans, so they prove identical planned *arguments*, not provider-side diffing against real state — and mocks bypass `PlanResourceChange`, so **`# forces replacement` is invisible**. ForceNew claims must be sourced from the provider docs, not from these plans.
