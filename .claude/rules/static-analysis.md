---
paths:
  - "modules/**"
  - "examples/**"
  - ".github/workflows/validate.yml"
  - ".scanning/**"
---

Part of the project guidance. Section names mentioned here are in [CLAUDE.md](../../CLAUDE.md) or the files its index lists.

## Static Analysis Constraints

**Checkov and Trivy resolve a plain variable's `default`, but cannot see through an `optional()` attribute inside an object-typed variable.** A secure default written as `storage = { network_rules_default_action = optional(string, "Deny") }` is reported as a misconfiguration (CKV_AZURE_35); the same default on a top-level variable passes. Verified: literal → pass, plain variable → pass, object attribute → fail.

This is why the Key Vault and Storage network settings are **top-level variables** (`key_vault_network_acls_*`, `storage_network_rules_*`) rather than attributes on the `key_vault`/`storage` objects. Keep security-relevant defaults flat.

**An unresolvable value does not automatically fail — it depends on the check's base class.** This file previously generalised "`coalesce()` via a `local` → fail" from CKV_AZURE_35. That generalisation is wrong:

- Checks deriving from `BaseResourceValueCheck` call `_is_variable_dependant()` *before* the equality test and return **UNKNOWN**, which is neither a pass nor a failure.
- `CKV_AZURE_35` fails instead only because its check body is a bare string equality with no variable guard.

Measured when v3.0.0 introduced `coalesce(var.key_vault_purge_protection_enabled, var.environment == "production")`: CKV_AZURE_110 moved PASSED → UNKNOWN, CKV_AZURE_42 stayed PASSED, and the run went **0 failed → 0 failed**. CI stayed green with no skip added. The real cost is silent: a check that used to be enforced simply stops being evaluated.

**A partial render makes results depend on graph size.** Checkov stops its variable-render loop early once `RENDER_EDGES_DUPLICATE_PERCENT` (default 90) of edges repeat for `RENDER_EDGES_DUPLICATE_ITER_COUNT` (default 4) iterations. Measured with 3.3.19 in v4.1.0: adding the MySQL alert locals to `wordpress-site` left `storage_network_rules_default_action` unresolved and failed CKV_AZURE_35/36 on the storage account, with no storage change at all. `validate.yml` therefore sets `RENDER_EDGES_DUPLICATE_ITER_COUNT: "50"`. Rendered fully, both the previous `main` and the change pass CKV_AZURE_35/36, and both surface the same two findings that the partial render had left UNKNOWN. Both are suppressed inline on their one resource (`#checkov:skip=`), not in `validate.yml`'s list, so the checks still run on any other Key Vault or web app:

- **CKV_AZURE_110** (purge protection) renders the nonprod branch of the environment-aware default above: off in nonprod on purpose, on in production.
- **CKV_AZURE_214** (always on) is a false positive. `always_on` defaults to `true` at every layer, but Checkov cannot read the `optional(bool, true)` inside `var.app_service` (the object-attribute blindness above).
- **CKV_AZURE_53** (public network access for MySQL) is a false positive on the flexible server. The check reads `public_network_access_enabled`, which AzureRM 5 replaced with `public_network_access`, and the provider sets that to `Disabled` itself when `delegated_subnet_id` and `private_dns_zone_id` are both given, as `modules/database` does. Checkov 3.3.29 (the action bump in #125) started reporting it: 40 passed, 1 failed, on `azurerm_mysql_flexible_server.main`. It is skipped inline on that resource, so the check stays active for any other flexible server.

Set the same variable locally, or local results will not match CI.

**So: measure, don't assume.** Run checkov `-d .` from the repo root (never `-d modules/<x>` alone — the at-risk instance is the one rendered through the `module` call, and Checkov reports only that nested instance) before and after, and diff the failed-check sets. Do not pre-emptively add a skip.

Terraform itself has the same indirection, with a sharper consequence: an `optional()` default is substituted **before** the value reaches any `coalesce()`, so `coalesce(var.database.backup_retention_days, ...)` can never see `null` while that attribute declares `optional(number, 7)`. Any environment-aware default written that way is dead code. Leave the object attribute's default off and select in the `*_config` local.
