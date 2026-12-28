# Evidence recorded in the repository

## Runs and measurements

- On 2026-11-13, Terraform `1.9.8` initialized and validated the resource-group AVM spike with exit code 0; Terraform `1.17.1` did the same ([evidence ledger L10-L13](../avm-adoption-assessment-ledger.md)).
- On 2026-11-13, a different AVM spike failed initialization on Terraform `1.9.8` with exit code 1, and a Key Vault policy spike failed validation with a dependency cycle ([evidence ledger L9 and L20](../avm-adoption-assessment-ledger.md)).
- The getting-started configuration was mocked on Terraform `1.9.8` against release v4.1.1 and planned 34 additions, including the staging slot, its Key Vault policy, and the administrator password; the record says Azure was not called and v5.0.0 was not rerun ([test record](../getting-started.md#how-this-configuration-was-tested)).
- A MySQL 8.0-to-8.4 Burstable upgrade was measured once on 2026-11-14 with Terraform `1.17.1` and azurerm `5.14.0`, using a new server with an empty database ([MySQL upgrade run](../operations/mysql-major-version-upgrade.md#steps-burstable)).
- The image-tag check on 2026-10-17 found floating `8.2` and `8.3` tags, no floating `8.4` tag, and dated 8.4 tags through the date recorded in the runbook ([image-tag record](../operations/image-tag-policy.md#what-the-tag-is-and-what-the-registry-offers)).
- The current validation workflow runs format checks, initializes and validates 11 modules on Terraform `1.17.2`, `1.9.8` and `1.6.6`, runs the module test suites on the first two, initializes and validates the same modules and the README example with OpenTofu, runs Checkov, tests the review guard, checks generated module documentation, validates scan configuration, and runs a `Required guards` job that fails unless the review guard, the scan configuration check and the commit check all succeeded ([validation workflow](../../.github/workflows/validate.yml)).

## Merged changes and fixes

- Release 4.1.1 on 2026-10-02 fixed the 5xx-rate alert to count only site traffic through issue 68 and commit `e90aa56` ([changelog](../../CHANGELOG.md#411-2026-10-02)).
- Release 4.3.2 on 2026-10-31 attached the Front Door caching rule set to its route through issue 140 and commit `1e5d90f` ([changelog](../../CHANGELOG.md#432-2026-10-31)).
- Release 4.3.4 on 2026-11-12 removed an ineffective Cloudflare managed-phase ruleset through issue 166 and commit `9185ae7` ([changelog](../../CHANGELOG.md#434-2026-11-12)).
- Release 4.3.5 on 2026-11-12 split a static cache rule to stay within 10 match values and gave each origin restriction list one owner through issues 171 and 167 ([changelog](../../CHANGELOG.md#435-2026-11-12)).
- Release 5.0.0 on 2026-11-13 removed the deprecated `plan_density_limit` input through issue 178 and commit `f47306e` ([changelog](../../CHANGELOG.md#500-2026-11-13)).

The repository records these changes as releases, issues, and commits, but it does not label them as customer incidents ([changelog](../../CHANGELOG.md)).
