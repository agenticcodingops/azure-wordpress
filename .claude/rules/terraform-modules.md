---
paths:
  - "modules/**"
  - "examples/**"
---

Part of the project guidance. Section names mentioned here are in [CLAUDE.md](../../CLAUDE.md) or the files its index lists.

## Provider Version Pinning

**Every module must declare `required_providers` with an upper bound.** Lock files are gitignored and CI runs `terraform init -backend=false` fresh, so an unconstrained module resolves the newest major and breaks:

- `azurerm` is pinned `~> 5.6` in every module, and the bound is identical on purpose. The composition module calls the sub-modules, so Terraform intersects the constraints; one module on a different major cannot init. v4.0.0 moved the tree off 4.x. The 4.x code used arguments that 5.x renamed or removed (`enable_rbac_authorization`, subnet `service_endpoints`, `private_dns_zone_name`, Front Door `minimum_tls_version` and `behavior_on_match`, diagnostic `metric` blocks). Those names are history. A later major breaks the same way if a single module moves alone.
- `cloudflare` is pinned `~> 5.0`. `data.cloudflare_ip_ranges` renamed its attributes across majors: 4.x exposes `ipv4_cidr_blocks`/`ipv6_cidr_blocks`, 5.x exposes `ipv4_cidrs`/`ipv6_cidrs`. This repo uses the 5.x names.

Nine modules carry a `versions.tf`; `wordpress-site` and `shared-infrastructure` declare theirs inline in `main.tf`. Adding a module without constraints reintroduces the breakage silently — it only surfaces when a new provider major ships.

~~**Four constraints still break that rule at v4.0.1:** `azapi >= 1.12.0`, `random >= 3.5.0` and `time >= 0.9.0` in `wordpress-site/main.tf`, and `null >= 3.2.0` in `database/versions.tf`. The examples also declare `cloudflare >= 4.0.0`. They are bounded in the R2 batch of the platform-hardening programme; do not copy them.~~ **Resolved in v4.1.0:** every provider constraint in `modules/` and `examples/` now has an upper bound — azapi `>= 1.13.0, < 3.0` (1.13.0 is the first release whose `body` accepts an HCL object, which the Front Door restriction uses; `>= 1.12.0` was too low), random `>= 3.5.0, < 4.0`, time `>= 0.9.0, < 1.0`, null `>= 3.2.0, < 4.0`, and the examples' cloudflare `~> 5.0`.

## Azure Verified Modules First

**Any new Azure resource uses an [Azure Verified Module](https://azure.github.io/Azure-Verified-Modules/) when one is *Available*.** Check the [resource index](https://azure.github.io/Azure-Verified-Modules/indexes/terraform/tf-resource-modules/) and the [pattern index](https://azure.github.io/Azure-Verified-Modules/indexes/terraform/tf-pattern-modules/) before writing the resource. Operator rule, 2026-09-26.

- **If the module is Available,** call it with an exact version, and pass the AVM interfaces through rather than re-implementing them. As measured 2026-11-13, these are Available, all at 0.x except `avm-res-web-serverfarm` (2.x):
  - `avm-res-web-site`, `avm-res-web-serverfarm`
  - `avm-res-dbformysql-flexibleserver`
  - `avm-res-keyvault-vault` (listed as **Orphaned** in the index on 2026-11-13, not Available)
  - `avm-res-storage-storageaccount`
  - `avm-res-operationalinsights-workspace`, `avm-res-insights-component`
  - `avm-res-cdn-profile`
  - `avm-res-network-virtualnetwork`, `avm-res-network-privatednszone`
  - `avm-res-insights-actiongroup`, `avm-res-insights-activitylogalert`
- **Read the module's own constraints before calling it.** Registry data for the latest version of each, measured the same day:
  - Seven of the sixteen measured candidates declare the `modtm` provider. All but MySQL need Terraform ≥ 1.9 (Storage ≥ 1.10, Key Vault and network security group ≥ 1.11). CI validates with Terraform 1.17.2, which meets all of them, and with 1.9.8, the version the consumer's CI runs, which meets the ≥ 1.9 floor but not Storage's ≥ 1.10 or the ≥ 1.11 of Key Vault and the network security group. Adopting one of those three therefore fails the Validate on consumer Terraform job until `TERRAFORM_VERSION_CONSUMER` in `validate.yml` is raised, and it raises the Terraform version every consumer needs (the modules declare `>= 1.6.0` today). Adopting any candidate that needs ≥ 1.9 also fails the Validate on floor Terraform job until `required_version` and `TERRAFORM_VERSION_FLOOR` are raised.
  - As measured 2026-11-13, six cap azurerm below this tree's `~> 5.6`: MySQL (`>= 4.55.0, < 5.0.0`), CDN profile (`~> 4.0`), Key Vault (`< 5.0`), Log Analytics workspace (`< 5.0.0`), Front Door WAF policy (`< 5.0`) and autoscale setting (`< 5.0`). Terraform intersects the constraints, so they cannot init here; write the azurerm resource until they support 5.6. The Application Insights component module requires no azurerm.
- **If it is only Proposed, or absent** (as of that date: metric alert, scheduled-query rule, consumption budget, availability test), write the azurerm resource directly. Shape the variables to the AVM interface conventions so a later switch is cheap:
  - `lock = { kind, name }` (the current AVM spec adds an optional `notes`; `wordpress-site` and
    `shared-infrastructure` take it, and accept only `kind = "CanNotDelete"`, because ReadOnly blocks the POST
    list operations every refresh makes)
  - `diagnostic_settings` as a map
  - `role_assignments` as a map
  - `managed_identities = { system_assigned, user_assigned_resource_ids }`
  - `tags`
- **Existing modules here are bespoke.** Migrate one to AVM only when a planned change already touches it, and never as a drive-by:
  - Since version 1.3.0 of Terraform, a [`moved` block can cross a module package boundary](../../docs/avm-adoption-assessment.md#migration-mechanics), so the module can carry the move and the consumer pastes nothing. Use `import` plus `removed` as the fallback.
  - The AVM Key Vault module defaults to RBAC (`legacy_access_policies_enabled = false`); this repo uses access policies today. On a new vault the deployer needs `Microsoft.Authorization/roleAssignments/write` only for the assignments the module creates through its `role_assignments` inputs (all empty by default), but it still needs data-plane roles for any keys or secrets the module manages: Key Vault Crypto Officer for keys and Key Vault Secrets Officer for secrets, or Key Vault Administrator for both. Moving one of this repo's vaults to RBAC invalidates its access policies, so the App Service identities that read secrets would need role assignments in their place, unless `legacy_access_policies_enabled = true` keeps the policies.
- In a PR that adds a resource, name the AVM module you considered and why you did or did not use it.

## Network Posture

Key Vault and Storage **deny public data-plane access by default**. Two consequences that break deploys if unhandled:

- **Terraform is not a trusted Azure service.** Its data-plane calls create the Key Vault secrets, so they 403 unless the deploying principal is reachable — set `key_vault_network_acls_ip_rules` to the runner's egress IP, or `key_vault_public_network_access_enabled = true`. The site's App Service subnet is allow-listed automatically (it carries the `Microsoft.KeyVault` service endpoint), so Key Vault references keep resolving.
- **Media stays on `/home` by default, and the module installs no plugin.** The `MICROSOFT_AZURE_*` app settings configure no plugin the image ships; they exist so an operator can install and configure a Blob offload plugin. If you install one that points media URLs at `<account>.blob.core.windows.net`, browsers fetch media from Azure directly, bypassing the CDN, from IPs that cannot be allow-listed. Then, unless the blob endpoint is fronted by a CDN custom domain, set `storage_network_rules_default_action = "Allow"`. With no such plugin, `"Deny"` is viable: the scheduled App Service backup reaches the account over the app subnet.

`key_vault_public_network_access_enabled` drives **only** `network_acls.default_action` — the module never sets the ARM-level `public_network_access_enabled` argument. This is a firewall on a live public endpoint, not a private-endpoint configuration, so IP rules and service-endpoint subnets apply normally.

When `cdn_provider = "cloudflare"`, Cloudflare's live IPv4 egress ranges are added to the storage allow-list via `data.cloudflare_ip_ranges`. IPv6 is omitted deliberately: Azure Storage IP rules are IPv4-only and also reject `/31`–`/32` prefixes.

## Composition vs Standalone Modules

`modules/wordpress-site` does **not** instantiate `modules/monitoring`. It creates the Log Analytics Workspace and Application Insights inline so the App Insights connection string is available for Key Vault before App Service exists. Consequences:

- The standalone `monitoring` module enforces a production floor of `max(var.retention_days, 90)`; the composition applies its own environment-aware default with **no floor**.
- Changes to `modules/monitoring` do not affect consumers of `wordpress-site`.
- The composition's alerts are its own as well: three baseline metric alerts in `main.tf` and, from v4.1.0, the
  opt-in availability tests and the `monitoring.alerts` families (MySQL, 5xx rate, health check, Resource Health)
  in `monitoring.tf`. Every one of them routes through `local.alert_action_group_ids` (the site action group plus
  `extra_action_group_ids`). `monitoring.alerts.db_failure_threshold`, dead code before v4.1.0, now feeds the
  MySQL `aborted_connections` alert.

`modules/database` similarly has a `null_resource` guard rejecting Burstable SKUs in production, but the composition hardcodes `enforce_production_sku = false`, so that guard is unreachable through `wordpress-site`.
