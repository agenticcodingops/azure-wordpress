# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [5.1.1](https://github.com/agenticcodingops/azure-wordpress/compare/v5.1.0...v5.1.1) (2026-12-31)


### Bug Fixes

* reject availability test URLs without a host ([#265](https://github.com/agenticcodingops/azure-wordpress/issues/265)) ([ba2698e](https://github.com/agenticcodingops/azure-wordpress/commit/ba2698efc02988324d9ee65ca650995b4ae5c9ca))
* require whole numbers for day and location counts ([#267](https://github.com/agenticcodingops/azure-wordpress/issues/267)) ([cf272e4](https://github.com/agenticcodingops/azure-wordpress/commit/cf272e458c8fae1c0459a404fb9b709edf7c7ca5))

## [5.1.0](https://github.com/agenticcodingops/azure-wordpress/compare/v5.0.0...v5.1.0) (2026-12-27)


### Features

* **wordpress-site:** add inputs for a second copy of a site ([#241](https://github.com/agenticcodingops/azure-wordpress/issues/241)) ([cccd9a5](https://github.com/agenticcodingops/azure-wordpress/commit/cccd9a5e16a3363dced1f421f41103431caebd86)), refs [#237](https://github.com/agenticcodingops/azure-wordpress/issues/237)
* **wordpress-site:** add optional audit log inputs ([#244](https://github.com/agenticcodingops/azure-wordpress/issues/244)) ([1fc5e15](https://github.com/agenticcodingops/azure-wordpress/commit/1fc5e1540f829f6203d246877a3b19c71a48cd1c))


### Bug Fixes

* **app-service:** mark custom_domain_verification_id output sensitive ([#219](https://github.com/agenticcodingops/azure-wordpress/issues/219)) ([96cce98](https://github.com/agenticcodingops/azure-wordpress/commit/96cce986f045c2cbe04bb1ddb33a8b4dc8e6ae12))
* **cloudflare:** accept zones with more than two labels ([#245](https://github.com/agenticcodingops/azure-wordpress/issues/245)) ([cc88c1b](https://github.com/agenticcodingops/azure-wordpress/commit/cc88c1b40a7481f7676d32b1591488a3deba487f)), refs [#239](https://github.com/agenticcodingops/azure-wordpress/issues/239)
* **dns-zones:** make the unused project_name input optional ([#231](https://github.com/agenticcodingops/azure-wordpress/issues/231)) ([03617ba](https://github.com/agenticcodingops/azure-wordpress/commit/03617ba292d7edfc58ac471299efcf598c159b39))
* **wordpress-site:** keep whole-module outputs working after v5.0.0 ([#248](https://github.com/agenticcodingops/azure-wordpress/issues/248)) ([652ddcc](https://github.com/agenticcodingops/azure-wordpress/commit/652ddccb6fdcf38ab16d0e52c902bf64568fca16))

## [5.0.0](https://github.com/agenticcodingops/azure-wordpress/compare/v4.3.5...v5.0.0) (2026-11-13)


### ⚠ BREAKING CHANGES

* **wordpress-site:** the plan_density_limit input of modules/wordpress-site is removed. A module block that still sets it fails with "Unsupported argument" at terraform init or terraform validate, before anything is planned. Delete the argument; the value was never used, so no plan changes. Callers that do not set it need no change.
* **cloudflare:** callers of modules/cloudflare must stop passing cloudflare_account_id, or Terraform stops with "Unsupported argument". For this removal, callers of modules/wordpress-site need no change: an account_id left inside the cloudflare object is ignored and can be deleted at any time. No resource changes.

### Features

* **cloudflare:** remove the unused cloudflare_account_id input ([443655d](https://github.com/agenticcodingops/azure-wordpress/commit/443655d0c2d0acdf18699203da36cfb31e9d7c1f))
* **wordpress-site:** remove the deprecated plan_density_limit input ([#178](https://github.com/agenticcodingops/azure-wordpress/issues/178)) ([f47306e](https://github.com/agenticcodingops/azure-wordpress/commit/f47306ed6146a5040b2366223495c2cc04fc3c6c))

## [4.3.5](https://github.com/agenticcodingops/azure-wordpress/compare/v4.3.4...v4.3.5) (2026-11-12)


### Bug Fixes

* **front-door:** split the static cache rule to stay within 10 match values ([#171](https://github.com/agenticcodingops/azure-wordpress/issues/171)) ([d3a35d5](https://github.com/agenticcodingops/azure-wordpress/commit/d3a35d5effcfc5755c5760a7dbb60319c22081e0))
* **wordpress-site:** give each origin restriction list one owner ([#167](https://github.com/agenticcodingops/azure-wordpress/issues/167)) ([cad0d0c](https://github.com/agenticcodingops/azure-wordpress/commit/cad0d0c9070b1145d7f3cfa40559e73699910a0d))

## [4.3.4](https://github.com/agenticcodingops/azure-wordpress/compare/v4.3.3...v4.3.4) (2026-11-12)


### Bug Fixes

* **cloudflare:** remove ineffective managed-phase ruleset ([#166](https://github.com/agenticcodingops/azure-wordpress/issues/166)) ([9185ae7](https://github.com/agenticcodingops/azure-wordpress/commit/9185ae74df6cf2ac6d616d7392e3721f9c3549f8))

## [4.3.3](https://github.com/agenticcodingops/azure-wordpress/compare/v4.3.2...v4.3.3) (2026-11-10)


### Bug Fixes

* **ci:** read the Checkov floor from PyPI in the freshness manifest ([#163](https://github.com/agenticcodingops/azure-wordpress/issues/163)) ([226e76d](https://github.com/agenticcodingops/azure-wordpress/commit/226e76df0cd1d9015b7d7caadaac356645e1042b))

## [4.3.2](https://github.com/agenticcodingops/azure-wordpress/compare/v4.3.1...v4.3.2) (2026-10-31)


### Bug Fixes

* **front-door:** attach the caching rule set to the route so its admin, uploads and static rules apply ([#140](https://github.com/agenticcodingops/azure-wordpress/issues/140)) ([1e5d90f](https://github.com/agenticcodingops/azure-wordpress/commit/1e5d90f1c844b69620966434a98e4341603e8868))

## [4.3.1](https://github.com/agenticcodingops/azure-wordpress/compare/v4.3.0...v4.3.1) (2026-10-25)


### Bug Fixes

* **ci:** exempt the dependency-update bot's merged commits from the push scan of main ([#131](https://github.com/agenticcodingops/azure-wordpress/issues/131)) ([65081eb](https://github.com/agenticcodingops/azure-wordpress/commit/65081eb5b61b7fbed4b95fd287ea78e83b44b9dc))

## [4.3.0](https://github.com/agenticcodingops/azure-wordpress/compare/v4.2.0...v4.3.0) (2026-10-12)


### Features

* **app-service:** add scheduled App Service backup ([#109](https://github.com/agenticcodingops/azure-wordpress/issues/109)) ([524fec9](https://github.com/agenticcodingops/azure-wordpress/commit/524fec9bed8b37a192b5613160559a7848777e63))
* **app-service:** allow opting out of the staging slot ([#107](https://github.com/agenticcodingops/azure-wordpress/issues/107)) ([6c39c53](https://github.com/agenticcodingops/azure-wordpress/commit/6c39c53a08452c28d9d4e9495e1be436fd922290))
* **database:** support passwordless app access with a managed identity ([#111](https://github.com/agenticcodingops/azure-wordpress/issues/111)) ([b680302](https://github.com/agenticcodingops/azure-wordpress/commit/b6803027de161adcaf5abdd269bc460cbe3ba9b2))
* **storage:** add a flat opt-out for the storage-key secret ([#110](https://github.com/agenticcodingops/azure-wordpress/issues/110)) ([ed89221](https://github.com/agenticcodingops/azure-wordpress/commit/ed89221bf5433e3d9b23651d54dada8d0d35a097))

## [4.2.0](https://github.com/agenticcodingops/azure-wordpress/compare/v4.1.1...v4.2.0) (2026-10-11)


### Features

* **app-service:** optional request-header filter on the Cloudflare allow rules ([#104](https://github.com/agenticcodingops/azure-wordpress/issues/104)) ([56b027e](https://github.com/agenticcodingops/azure-wordpress/commit/56b027e629a2b54a897494e9df09ec9f1a9e3a16))

## [4.1.1](https://github.com/agenticcodingops/azure-wordpress/compare/v4.1.0...v4.1.1) (2026-10-02)


### Bug Fixes

* **wordpress-site:** count only site traffic in the 5xx-rate alert ([#68](https://github.com/agenticcodingops/azure-wordpress/issues/68)) ([e90aa56](https://github.com/agenticcodingops/azure-wordpress/commit/e90aa5609b8abddbd5b66d48623e126ab44af1ac)), closes [#67](https://github.com/agenticcodingops/azure-wordpress/issues/67)

## [4.1.0](https://github.com/agenticcodingops/azure-wordpress/compare/v4.0.2...v4.1.0) (2026-09-28)


### Features

* add AVM-shaped lock inputs for the site and shared resource groups ([#65](https://github.com/agenticcodingops/azure-wordpress/issues/65)) ([31b9f3e](https://github.com/agenticcodingops/azure-wordpress/commit/31b9f3e88970908a7fcc9d6e55a1890e47be8fdf))
* **app-service:** let consumers drop the media-offload storage app settings ([#62](https://github.com/agenticcodingops/azure-wordpress/issues/62)) ([24e61b7](https://github.com/agenticcodingops/azure-wordpress/commit/24e61b7be04b92e31941a36ff62ceab6a6e612fc))
* **database:** add opt-in slow query log server parameters ([#65](https://github.com/agenticcodingops/azure-wordpress/issues/65)) ([31b9f3e](https://github.com/agenticcodingops/azure-wordpress/commit/31b9f3e88970908a7fcc9d6e55a1890e47be8fdf))
* **database:** expose the database server version, default unchanged ([#62](https://github.com/agenticcodingops/azure-wordpress/issues/62)) ([24e61b7](https://github.com/agenticcodingops/azure-wordpress/commit/24e61b7be04b92e31941a36ff62ceab6a6e612fc))
* **wordpress-site:** accept the deploying principal's IDs as optional inputs ([#62](https://github.com/agenticcodingops/azure-wordpress/issues/62)) ([24e61b7](https://github.com/agenticcodingops/azure-wordpress/commit/24e61b7be04b92e31941a36ff62ceab6a6e612fc))
* **wordpress-site:** add opt-in diagnostic settings for Key Vault, blob storage and the staging slot ([#65](https://github.com/agenticcodingops/azure-wordpress/issues/65)) ([31b9f3e](https://github.com/agenticcodingops/azure-wordpress/commit/31b9f3e88970908a7fcc9d6e55a1890e47be8fdf))
* **wordpress-site:** add opt-in MySQL, 5xx-rate, health-check and Resource Health alerts ([#65](https://github.com/agenticcodingops/azure-wordpress/issues/65)) ([31b9f3e](https://github.com/agenticcodingops/azure-wordpress/commit/31b9f3e88970908a7fcc9d6e55a1890e47be8fdf))
* **wordpress-site:** add standard availability tests with an N-of-M alert ([#65](https://github.com/agenticcodingops/azure-wordpress/issues/65)) ([31b9f3e](https://github.com/agenticcodingops/azure-wordpress/commit/31b9f3e88970908a7fcc9d6e55a1890e47be8fdf))


### Bug Fixes

* **app-service:** default the container image to the floating 8.3 tag, which plans an in-place image update of the app and any staging slot for consumers who leave it unset ([#62](https://github.com/agenticcodingops/azure-wordpress/issues/62)) ([24e61b7](https://github.com/agenticcodingops/azure-wordpress/commit/24e61b7be04b92e31941a36ff62ceab6a6e612fc))
* bound every provider below its next major ([#62](https://github.com/agenticcodingops/azure-wordpress/issues/62)) ([24e61b7](https://github.com/agenticcodingops/azure-wordpress/commit/24e61b7be04b92e31941a36ff62ceab6a6e612fc))
* **wordpress-site:** deprecate the unused plan_density_limit input ([#62](https://github.com/agenticcodingops/azure-wordpress/issues/62)) ([24e61b7](https://github.com/agenticcodingops/azure-wordpress/commit/24e61b7be04b92e31941a36ff62ceab6a6e612fc))
* **wordpress-site:** stop deferring the CDN zone lookup behind the app service ([#62](https://github.com/agenticcodingops/azure-wordpress/issues/62)) ([24e61b7](https://github.com/agenticcodingops/azure-wordpress/commit/24e61b7be04b92e31941a36ff62ceab6a6e612fc))

## [4.0.2](https://github.com/agenticcodingops/azure-wordpress/compare/v4.0.1...v4.0.2) (2026-09-26)


### Bug Fixes

* **wordpress-site:** read the deploying principal outside the key_vault depends_on ([#59](https://github.com/agenticcodingops/azure-wordpress/issues/59)) ([f46a73c](https://github.com/agenticcodingops/azure-wordpress/commit/f46a73caf10e491db167f65300ca707562354136))

## [4.0.1](https://github.com/agenticcodingops/azure-wordpress/compare/v4.0.0...v4.0.1) (2026-09-24)


### Bug Fixes

* **wordpress-site:** count the staging-slot Key Vault policy on the SKU ([#52](https://github.com/agenticcodingops/azure-wordpress/issues/52)) ([7edb097](https://github.com/agenticcodingops/azure-wordpress/commit/7edb0970d72250c8dcf0f22842a4e09e77f029fa))

## [4.0.0](https://github.com/agenticcodingops/azure-wordpress/compare/v3.1.0...v4.0.0) (2026-09-24)


### ⚠ BREAKING CHANGES

* Root modules must require azurerm ~> 5.6. Module inputs are unchanged.

### Features

* move every module to azurerm 5.x ([#49](https://github.com/agenticcodingops/azure-wordpress/issues/49)) ([a231a23](https://github.com/agenticcodingops/azure-wordpress/commit/a231a23a914cd4a181f342b35ad5cab5efa6b973))

## [3.1.0](https://github.com/agenticcodingops/azure-wordpress/compare/v3.0.0...v3.1.0) (2026-08-08)


### Features

* harden the SCM/Kudu plane, expose basic-auth publishing controls, re-export database_server_name ([#30](https://github.com/agenticcodingops/azure-wordpress/issues/30)) ([b860e9e](https://github.com/agenticcodingops/azure-wordpress/commit/b860e9e3f31f5692b4f940e4cbbdf5e5fad2b7be))

## [3.0.0](https://github.com/agenticcodingops/azure-wordpress/compare/v2.0.0...v3.0.0) (2026-08-02)


### ⚠ BREAKING CHANGES

* **wordpress-site:** nonprod deployments that leave both new inputs unset get a Key Vault destroy-and-recreate. Azure permits enabling purge protection but never disabling it, and soft_delete_retention_days cannot be updated after creation, so Terraform can only reach the new values by replacing the vault. The apply fails unless key_vault_name_suffix is bumped in the same change, because the soft-deleted vault still holds the name and the provider recovers it rather than creating a new one. Set key_vault_purge_protection_enabled = true and key_vault_soft_delete_retention_days = 90 to keep the previous behaviour. Production consumers are unaffected.

Upgrade notes: [v2 to v3](docs/upgrading/v2-to-v3.md).

### Features

* **wordpress-site:** expose Key Vault purge protection and soft-delete retention ([#24](https://github.com/agenticcodingops/azure-wordpress/issues/24)) ([354bd9c](https://github.com/agenticcodingops/azure-wordpress/commit/354bd9c2b442614ddd3de8236970014d70fce66d))
* **wordpress-site:** expose `app_service_principal_id`, removing the need for a consumer to re-read the site with a `data "azurerm_linux_web_app"` block ([354bd9c](https://github.com/agenticcodingops/azure-wordpress/commit/354bd9c2b442614ddd3de8236970014d70fce66d))

## [2.0.0](https://github.com/agenticcodingops/azure-wordpress/compare/v1.3.2...v2.0.0) (2026-08-02)


### ⚠ BREAKING CHANGES

* Key Vault and Storage now deny public data-plane access by default.
* **wordpress-site:** six object attributes no longer carry a default, so consumers that leave them unset now get environment-selected values instead of the old fixed ones.

Upgrade notes: [v1 to v2](docs/upgrading/v1-to-v2.md).

### Features

* **wordpress-site:** activate environment-aware defaults ([#21](https://github.com/agenticcodingops/azure-wordpress/issues/21)) ([ee3615f](https://github.com/agenticcodingops/azure-wordpress/commit/ee3615f8b6549e2adf5f3beb9337cbd34237bba8))
* **wordpress-site:** add extra_secrets and extra_secret_app_settings pass-through ([6287b5f](https://github.com/agenticcodingops/azure-wordpress/commit/6287b5f2e685d9a18d07b42b09f6930e908a6167))


### Bug Fixes

* **app-service:** use an allow-list for deployment-slot tier detection ([9edabcf](https://github.com/agenticcodingops/azure-wordpress/commit/9edabcfef8b3220f355819b21800a98821ef9aba))
* pin providers and deny public data-plane access by default ([#19](https://github.com/agenticcodingops/azure-wordpress/issues/19)) ([8d81c74](https://github.com/agenticcodingops/azure-wordpress/commit/8d81c74c8aec607fd3e8fac92e4d228b03800561))

## [1.3.2](https://github.com/agenticcodingops/azure-wordpress/compare/v1.3.1...v1.3.2) (2026-06-12)


### Bug Fixes

* **cloudflare:** ignore zone_id changes on page rules to prevent forced replacement ([#14](https://github.com/agenticcodingops/azure-wordpress/issues/14)) ([ba23376](https://github.com/agenticcodingops/azure-wordpress/commit/ba2337647f59ecc738f65502a1d07dc077490920))

## [1.3.1](https://github.com/agenticcodingops/azure-wordpress/compare/v1.3.0...v1.3.1) (2026-05-17)


### Bug Fixes

* **monitoring:** add app_service_plan_id variable ([e7c181f](https://github.com/agenticcodingops/azure-wordpress/commit/e7c181f920d4aabbb2690948258dd6f01adf38ec))
* **monitoring:** scope high_cpu alert to App Service Plan ([398cbed](https://github.com/agenticcodingops/azure-wordpress/commit/398cbed689a0c708fbac8104496c73e50ae7d7b6))
* **monitoring:** scope high_cpu alert to App Service Plan ([463e1ac](https://github.com/agenticcodingops/azure-wordpress/commit/463e1acc4f1e9bd40aa0aa284bbbb3c040cb1501))
* **monitoring:** scope high_cpu alert to App Service Plan ([6774761](https://github.com/agenticcodingops/azure-wordpress/commit/67747612f914d6e5ff6ddafc7aadf3919ece1642))

## [1.3.0](https://github.com/agenticcodingops/azure-wordpress/compare/v1.2.0...v1.3.0) (2026-05-17)


### Features

* Add configurable key_vault_name_suffix to avoid soft-delete conflicts ([459b5d4](https://github.com/agenticcodingops/azure-wordpress/commit/459b5d42523c02c2be601702c90eaee567b7999f))


### Bug Fixes

* **app-service:** fetch live Cloudflare IPs at apply time, protect staging slot ([3de7594](https://github.com/agenticcodingops/azure-wordpress/commit/3de75948cc762da4d917bac1e8dbeb0df06a664d))
* **app-service:** fetch live Cloudflare IPs at apply time, protect staging slot ([832acd9](https://github.com/agenticcodingops/azure-wordpress/commit/832acd903710c1e9ca6527df614a2a00ee4031fe))
* **app-service:** replace index() with ip_restriction.key in dynamic blocks ([18a2680](https://github.com/agenticcodingops/azure-wordpress/commit/18a2680c7515e30c5361773d4222dc2d1c100628))
* use CpuPercentage instead of CpuTime for high CPU alert metric ([9755189](https://github.com/agenticcodingops/azure-wordpress/commit/97551899ecb5b33e0528873ed6be21d8e8f78f75))

## [1.2.0](https://github.com/agenticcodingops/azure-wordpress/compare/v1.1.0...v1.2.0) (2026-05-17)


### Features

* Add configurable key_vault_name_suffix to avoid soft-delete conflicts ([459b5d4](https://github.com/agenticcodingops/azure-wordpress/commit/459b5d42523c02c2be601702c90eaee567b7999f))


### Bug Fixes

* pre-launch hardening for WP-Cron, health checks, page rules, and resource locks ([a4039fd](https://github.com/agenticcodingops/azure-wordpress/commit/a4039fd434b7660ac1e53c774898b7d2c3b87ecc))
* use CpuPercentage instead of CpuTime for high CPU alert metric ([9755189](https://github.com/agenticcodingops/azure-wordpress/commit/97551899ecb5b33e0528873ed6be21d8e8f78f75))

## [1.1.0](https://github.com/agenticcodingops/azure-wordpress/compare/v1.0.0...v1.1.0) (2026-05-17)


### Features

* Add configurable key_vault_name_suffix to avoid soft-delete conflicts ([459b5d4](https://github.com/agenticcodingops/azure-wordpress/commit/459b5d42523c02c2be601702c90eaee567b7999f))
* add release-please automation for semantic versioning ([f2a2068](https://github.com/agenticcodingops/azure-wordpress/commit/f2a206809e32b74ba8aa06031eb87e02d15c3dc9))
* enhance app service and database modules with additional settings and lifecycle management features ([72f3e0e](https://github.com/agenticcodingops/azure-wordpress/commit/72f3e0e65c2fece882fcd046a5e64860503c8dcf))
* **wordpress-site:** expose backup, storage lifecycle, and staging slot variables ([695d5e9](https://github.com/agenticcodingops/azure-wordpress/commit/695d5e96d080628a21bddc025857cd8148c5411d))


### Bug Fixes

* **ci:** use PAT token for release-please PR creation ([5e6e8e3](https://github.com/agenticcodingops/azure-wordpress/commit/5e6e8e3405778cffce8a5b6a6a460a5c240a99ef))
* correct formatting for additional containers and lifecycle management parameters in storage module README ([19b0f9d](https://github.com/agenticcodingops/azure-wordpress/commit/19b0f9dc189557ff806d407e97ccab0f8c5bf476))
* correct terraform formatting in multi-site example ([3146a6b](https://github.com/agenticcodingops/azure-wordpress/commit/3146a6b4f9337f3ce562677d1280537689f45c00))
* pre-launch hardening for WP-Cron, health checks, page rules, and resource locks ([a4039fd](https://github.com/agenticcodingops/azure-wordpress/commit/a4039fd434b7660ac1e53c774898b7d2c3b87ecc))
* update skip_check rules in Checkov job for improved security compliance ([168b188](https://github.com/agenticcodingops/azure-wordpress/commit/168b188a715739d306db842fb30d33b50f97d592))
* use CpuPercentage instead of CpuTime for high CPU alert metric ([9755189](https://github.com/agenticcodingops/azure-wordpress/commit/97551899ecb5b33e0528873ed6be21d8e8f78f75))

## [Unreleased]

## [1.1.0] - 2026-03-29

### Added

#### Backup & Recovery

- **database**: `storage_auto_grow_enabled` variable for MySQL auto-grow storage (default: true)
- **storage**: `versioning_enabled` variable to control blob versioning (default: true)
- **storage**: `blob_delete_retention_days` variable for soft-delete retention (default: 30)
- **storage**: `container_delete_retention_days` variable for container soft-delete (default: 30)
- **storage**: `additional_containers` variable to create extra containers (e.g., wp-backups for UpdraftPlus)
- **storage**: `additional_container_names` output for created container names

#### Storage Lifecycle Management

- **storage**: `lifecycle_policy_enabled` variable to enable/disable lifecycle rules (default: true)
- **storage**: `lifecycle_cool_tier_days` variable for Cool tier tiering threshold (default: 30)
- **storage**: `lifecycle_version_delete_days` variable for version cleanup (default: 90)
- **storage**: `lifecycle_snapshot_delete_days` variable for snapshot cleanup (default: 90)
- **storage**: `lifecycle_prefix_match` variable to scope lifecycle rules to prefixes (default: ["uploads/"])

#### Staging Deployment Slots

- **app-service**: `extra_app_settings` variable for custom app settings merged with built-in WordPress settings
- **app-service**: `extra_sticky_app_setting_names` variable for additional slot-sticky setting names
- **app-service**: `sticky_connection_string_names` variable for sticky connection strings
- **app-service**: `staging_app_settings_override` variable for staging-specific setting overrides
- **app-service**: `staging_always_on` variable to control staging slot always-on (default: false)
- **app-service**: `staging_slot_principal_id` output for staging slot managed identity

#### Composition Module (wordpress-site)

- **wordpress-site**: New `storage` variable object exposing all storage configuration
- **wordpress-site**: Pass-through of all new sub-module variables (database, storage, app-service)
- **wordpress-site**: Key Vault access policy for staging slot managed identity
- **wordpress-site**: `staging_slot_principal_id` output
- **wordpress-site**: `storage_additional_container_names` output

### Changed

- **storage**: Blob properties (versioning, retention) now configurable via variables instead of hardcoded
- **storage**: Lifecycle management policy now configurable via variables instead of hardcoded values
- **storage**: Lifecycle policy is now conditional via `lifecycle_policy_enabled`

### Fixed

- **CI**: Added `CKV_AZURE_34` to Checkov skip list (false positive -- storage account already enforces `allow_nested_items_to_be_public = false`)

## [1.0.0] - 2024-01-15

### Added

- Initial release of azure-wordpress

#### Core Modules
- **wordpress-site** - Complete WordPress deployment composition module
- **shared-infrastructure** - Shared App Service Plan for multi-site deployments
- **app-service** - Azure App Service (Linux) with managed WordPress container
- **database** - Azure MySQL Flexible Server with Private Endpoint
- **storage** - Azure Blob Storage for WordPress media uploads
- **key-vault** - Azure Key Vault for secrets management with managed identity
- **networking** - Virtual Network and subnet configuration
- **dns-zones** - Private DNS zones for internal resolution
- **monitoring** - Application Insights and alerting configuration

#### CDN Modules
- **cloudflare** - Cloudflare DNS, CDN, and WAF integration
- **front-door** - Azure Front Door CDN with WAF (enterprise option)

#### Features
- Multi-site deployment on shared App Service Plans for cost optimization
- Private endpoint connectivity for MySQL database
- Managed identity authentication (no credentials in code)
- Key Vault references for runtime secret injection
- Cloudflare IP restriction for origin protection
- TLS 1.2 minimum enforcement across all services
- Comprehensive monitoring with Application Insights
- Support for custom domains with automated SSL

#### Documentation
- Complete module documentation with examples
- Architecture diagrams (text and Mermaid)
- Cost optimization guide
- CDN comparison matrix

[Unreleased]: https://github.com/agenticcodingops/azure-wordpress/compare/v1.1.0...HEAD
[1.1.0]: https://github.com/agenticcodingops/azure-wordpress/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/agenticcodingops/azure-wordpress/releases/tag/v1.0.0
