# Upgrade the modules

## When to use

You pin the module with `?ref=v<VERSION>` and want to move to a newer release. The same steps apply to a patch, a
minor and a major release; a major release needs the extra reading in step 1.

## Prerequisites

- The release you run now, and the one you want. Releases are cut by release-please from conventional commits, so
  `fix:` is a patch, `feat:` a minor and `feat!:` or a `BREAKING CHANGE:` footer a major
  ([Version guarantees](../reference/defaults-and-versions.md#version-guarantees)).
- Terraform at the version your CI uses. This repository validates with Terraform 1.17.2 and with 1.9.8, the
  version that [Set up the pipeline](../set-up-the-pipeline.md) uses; the modules accept 1.6.0 or later. For OpenTofu, see
  [Limits](../../README.md#limits).
- Providers pinned exactly in the root and a committed `.terraform.lock.hcl`
  ([Pin the versions](../deployment-guide.md#pin-the-versions)).
- The [pipeline](../set-up-the-pipeline.md), with its [production part](../deployment-guide.md#step-5-add-production-to-the-pipeline): nonprod applies first, production waits for a
  reviewer.
- No `depends_on` on the module call, and the lock state of the resource groups known (a `CanNotDelete` lock turns
  any replacement into a failed apply).

## Steps

1. **Read what changed between your release and the target.** List the releases, then read the upgrade page for
   every transition in between ([upgrade guide](../upgrading/README.md)) and the changelog entry of each release:

   ```bash
   gh release list -R agenticcodingops/azure-wordpress --limit 10
   gh release view v<TARGET> -R agenticcodingops/azure-wordpress
   ```

   Look for `BREAKING CHANGES`, new provider bounds, and any input whose default changed. A release can also
   change a default without a breaking marker; the upgrade pages say so where it happened (for example the container
   image default in [4.0 to 4.1](../upgrading/v4.0-to-v4.1.md)). A major release can remove an input:
   [4.3 to 5.0](../upgrading/v4.3-to-v5.0.md) removes the unused Cloudflare account ID and the deprecated
   `plan_density_limit`, and says which callers must edit their configuration before the plan will run.

2. **Change the pin in a branch.** Update `?ref=` in every `module` source that points at this repository, and
   change `required_providers` only if the release's notes say a provider range moved. Do not skip releases that
   carry an upgrade page; read each.

3. **Update the providers and the lock file.**

   ```bash
   terraform init -upgrade -input=false -backend-config=backend.hcl
   ```

   Commit the lock file change. Providers installed from the public registry normally record checksums that other
   platforms can match, so nothing more is usually needed. Run `terraform providers lock` only when providers come
   through a mirror or cache, or when `terraform init` on another platform reports a checksum mismatch, listing every
   platform your CI and operators run on:

   ```bash
   terraform providers lock -platform=linux_amd64 -platform=windows_amd64 -platform=darwin_arm64
   ```

4. **Plan nonprod and read it.** Compare it with what the upgrade note says that the plan must show.

   ```bash
   terraform plan -input=false -lock-timeout=10m -no-color > plan.txt
   grep -n -E "must be replaced|forces replacement|will be destroyed" plan.txt
   ```

   Delete `plan.txt` when done: a plan can print values you do not want in a log or an artifact. Stop if the plan
   replaces or destroys the MySQL server, the storage account, the web app or the Key Vault, or if it updates or
   replaces `azurerm_key_vault_access_policy.terraform`
   ([Troubleshooting](troubleshooting.md#a-plan-wants-to-replace-the-terraform-access-policy)). A version bump alone
   is expected to plan no resource change when the release's opt-ins stay off (see
   [4.1.1 to 4.3.0](../upgrading/v4.1.1-to-v4.3.0.md)); the upgrade page for each release says otherwise where it is not so.

5. **Merge and apply nonprod, then check the site** ([Verify](#verify)).

6. **Repeat for production** in a second pull request. Read the production plan before you approve the apply (the
   production job plans and applies in one run unless you
   [split it](../deployment-guide.md#if-reviewers-must-read-the-plan-first)).

7. **Turn on new opt-ins separately.** A pin bump and an opt-in are different changes: do each opt-in in its own pull
   request ([Turn on optional features](optional-features.md)).

## Verify

- A re-plan as the environment's CI identity reports no changes. From v4.3.5 that includes `azure_front_door`
  (see [Check the result](../deployment-guide.md#step-11-check-the-result)).
- `azurerm_key_vault_access_policy.terraform` was not updated or replaced in any plan.
- The site answers and the health check is green (`curl -sS -o /dev/null -w '%{http_code}\n' https://<custom-domain>/wp-includes/images/blank.gif` prints `200`).
- `terraform version` and the lock file match what CI runs.

## Rollback

Decide per environment, because nonprod applies before production
([Undo a module upgrade](../deployment-guide.md#undo-a-module-upgrade)):

- **No apply has run there with the new providers:** set the previous `?ref=`, the previous provider pins and the
  previous lock file, then plan.
- **An apply has run there:** set only the previous `?ref=`. Keep the newer pins and lock file if the previous
  version's provider constraints allow them. An apply upgrades the state of any resource whose schema version the
  new provider has raised, and an older provider that cannot read that version stops the plan with
  `Resource instance managed by newer provider version`. If no resource's schema changed, a provider rollback may still
  work; check the plan to find out.
- **The previous version's constraints exclude the newer providers** (any move back from v4.x to v3.x): roll forward
  with a fix instead.
- **Read the revert's plan** before it applies. A revert restores configuration, not data, and it can replace
  something the original change only updated.

Some changes cannot be undone by reverting a pin: Key Vault purge protection, the soft-delete retention period,
`geo_redundant_backup`, a MySQL major-version upgrade, removing a site, and a provider upgrade that raised a schema
version. [What you cannot undo](../deployment-guide.md#what-you-cannot-undo) lists them all.

## Sources

[Which notes to read](../upgrading/README.md), `CHANGELOG.md`,
`.github/workflows/validate.yml` (`TERRAFORM_VERSION`, `TERRAFORM_VERSION_CONSUMER`).

## Next step

Go back to [the guides for running your sites](README.md).
