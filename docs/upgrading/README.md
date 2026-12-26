# Upgrade guide

Latest release: **v5.0.0**. Pin module sources with `?ref=v5.0.0`. Releases are listed on the [Releases](https://github.com/agenticcodingops/azure-wordpress/releases) page.

These pages hold the upgrade notes that were in the repository README, in `modules/wordpress-site/README.md`, and in the changelog's upgrade-path sections. Changelog text is copied unchanged. A statement about what a release changed is cited to [`CHANGELOG.md`](../../CHANGELOG.md) or to that version's [release notes](https://github.com/agenticcodingops/azure-wordpress/releases). Where neither states a plan diff, or whether anything is replaced or destroyed, the page says **UNKNOWN**.

Read every page between the release you are on and the release you are moving to.

When taking the origin restriction ownership change, also follow
[Front Door origin access restrictions](front-door-origin-restrictions.md). It needs no manual state step.

| Transition | Page | Releases on the page |
| --- | --- | --- |
| v1 to v2 | [v1 to v2](v1-to-v2.md) | v2.0.0 |
| v2 to v3 | [v2 to v3](v2-to-v3.md) | v3.0.0 |
| v3 to v4 | [v3 to v4](v3-to-v4.md) | v3.1.0, v4.0.0 |
| 4.0 to 4.1 | [4.0 to 4.1](v4.0-to-v4.1.md) | v4.0.1, v4.0.2, v4.1.0 |
| 4.1.0 to 4.1.1 | [4.1.0 to 4.1.1](v4.1.0-to-v4.1.1.md) | v4.1.1 |
| 4.1.1 to 4.3.0 | [4.1.1 to 4.3.0](v4.1.1-to-v4.3.0.md) | v4.2.0, v4.3.0 |
| 4.3.0 to 4.3.1 | no page: v4.3.1 changes one CI workflow and no module ([changelog](../../CHANGELOG.md#431-2026-10-25)); a consumer on v4.3.0 plans no changes | v4.3.1 |
| 4.3.1 to 4.3.2 | no page: v4.3.2 attaches the Front Door caching rule set to the route (#138, fixed in #140; the changelog entry is written when the release is cut, so this row cites the pull request). A consumer with `cdn_provider = "azure_front_door"` plans in-place updates of the route and of the three rules' orders (the admin rule moves from order 0, a global rule in Azure's terms, to order 1) and nothing else; any other consumer plans no changes. After apply, `wp-admin/` and `wp-login.php` are no longer cached at the edge and `wp-content/uploads/` and static assets are cached for the configured minutes | v4.3.2 |
| 4.3.2 to 4.3.3 | no page: v4.3.3 changes CI tooling and no module ([changelog](../../CHANGELOG.md#433-2026-11-10)) | v4.3.3 |
| 4.3.3 to 4.3.4 | no page: v4.3.4 removes the Cloudflare module's managed-phase ruleset ([changelog](../../CHANGELOG.md#434-2026-11-12)). The note is in the Cloudflare module README, [Upgrading: managed-phase ruleset removal](../../modules/cloudflare/README.md#upgrading-managed-phase-ruleset-removal): read it before you apply if `enable_waf = true` ever created that ruleset | v4.3.4 |
| 4.3.4 to 4.3.5 | [Front Door origin access restrictions](front-door-origin-restrictions.md) for the origin restriction ownership change (#167). The same release splits the Front Door static cache rule (#171); that note is in the Front Door module README under [Caching Rules](../../modules/front-door/README.md#caching-rules) ([changelog](../../CHANGELOG.md#435-2026-11-12)) | v4.3.5 |
| 4.3 to 5.0 | [4.3 to 5.0](v4.3-to-v5.0.md): removes two inputs that nothing read. A direct caller of `modules/cloudflare` must delete the `cloudflare_account_id` argument, and a caller of `modules/wordpress-site` that sets the deprecated `plan_density_limit` must delete that argument; nobody else has to change anything, and no resource changes. The `azapi` provider requirement stays | v5.0.0 |
| After v5.0.0 | `modules/app-service` now marks its `custom_domain_verification_id` output sensitive. Terraform redacts the value in normal CLI output and rejects a root output that passes it through unless its `output` block sets `sensitive = true`. [#219](https://github.com/agenticcodingops/azure-wordpress/pull/219) | Next release |
| After v5.0.0 | `modules/wordpress-site` adds two optional inputs, `name_discriminator` and `custom_hostname_binding_enabled`, and the sensitive output `custom_domain_verification_id`. With neither input set, planned resources and existing outputs do not change. One case needs action: a root output that passes the whole module object through, such as `output "sites" { value = module.wordpress_sites }`, now fails the plan with "Output refers to sensitive values". Set `sensitive = true` on that output, or list the outputs you want instead. Nobody else has to change anything. Do not set `name_discriminator` on an existing site: it replaces the web app, the MySQL server and the storage account, and their data is lost. See [Running a second copy of a site](../../modules/wordpress-site/README.md#running-a-second-copy-of-a-site). [#237](https://github.com/agenticcodingops/azure-wordpress/issues/237) | Next release |
| After v5.0.0 | Optional audit inputs, off by default; with none set, no plan changes. `modules/wordpress-site` adds `app_service_audit_logs_enabled`, `mysql_audit_log_enabled`, `mysql_audit_log_events` and `application_insights_local_authentication_enabled` (default `true`, as before). `modules/database` adds `audit_log_enabled` and `audit_log_events`; `modules/monitoring` adds the first and the last. Read [Audit logs](../../modules/wordpress-site/README.md#audit-logs) before you turn on the MySQL log: most events copy statement text to the workspace. [#243](https://github.com/agenticcodingops/azure-wordpress/issues/243) | Next release |
| MySQL 8.0 to 8.4 | [MySQL 8.0 to 8.4](mysql-8.0-to-8.4.md) | input added in v4.1.0 |
| PHP security release | [Taking a PHP security release with a dated image tag](php-security-release.md) | any release: `wordpress_version` |

The v2 to v3 page has the Key Vault lifecycle diagram. The PHP security release page is not a module upgrade: it covers the day the PHP project ships a security fix and the floating image tags have not moved, with the registry reads, the proof after the container start, the soak and the rollback. Patch, minor, and major guarantees stay in the repository README under [Version guarantees](../../README.md#version-guarantees).

## How to upgrade

Moved from the repository README:

1. Check the [CHANGELOG](../../CHANGELOG.md) for the target version
2. Look for **BREAKING CHANGES** — these require configuration updates
3. Update the `?ref=` tag in all module source URLs
4. Run `terraform init -upgrade` to fetch the new version
5. Run `terraform plan` to review changes before applying

