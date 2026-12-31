# Understand the Azure cost

In the [price table](#price-table), row 20 is the total for the [first test site](getting-started.md) and row 21 is the total
for a production site that keeps every default. Both leave out row 8, whose cost is not known exactly, and everything that
depends on use, such as logs and stored files.

## Purpose

This page holds the one cost table for this module. The README and the examples link here instead of
carrying their own figures.

- **Prices:** Azure pay-as-you-go list prices, in US dollars, for the **East US** (`eastus`) region.
- **Date:** fetched on **2026-10-03** from the [Azure Retail Prices API](https://learn.microsoft.com/en-us/rest/api/cost-management/retail-prices/azure-retail-prices).
  The MySQL figures were also checked against the
  [Azure Database for MySQL pricing page](https://azure.microsoft.com/en-us/pricing/details/mysql/flexible-server/), which showed East US.
- **Month:** 730 hours, the convention the Azure pricing pages use.
- **Code:** every `file:line` reference is to the same revision of this repository as this page. All were read at commit
  [`c82360b`](https://github.com/agenticcodingops/azure-wordpress/tree/c82360b26a5bb7cd588d0ca8d3bfb638ad86ace2),
  which is release v5.0.0; a change that moves a cited line updates it here.

East US is used because it is the examples' default `location` (`examples/basic-site/variables.tf:24`).
Prices differ by region. Taxes, reservations, savings plans and data transfer out of Azure are not included.

## When to use

- Before a first deployment, to size the bill.
- When you choose between a dedicated App Service plan per site and one shared plan.
- When you choose a CDN provider.

## Prerequisites

None. To re-price for another region or date, you need `curl` and `jq`.

## Price table

"Usage" means the cost depends on traffic or data volume, so no fixed monthly figure is given.

| # | Component | What the module creates by default | Unit price (East US, USD) | Monthly |
|---|---|---|---|---|
| 1 | App Service plan, Linux **B1** | Default SKU of the shared plan (`modules/shared-infrastructure/variables.tf:28-31`) | $0.017 per hour | **$12.41** |
| 2 | App Service plan, Linux **S1** | The SKU used by [the first test site](getting-started.md) | $0.095 per hour, per instance | **$69.35** per instance; up to $346.75 at 5 instances (see note 5) |
| 3 | App Service plan, Linux **P1v3** | Default `app_service.sku_name` for a dedicated plan (`modules/wordpress-site/variables.tf:413`) | $0.155 per hour, per instance | **$113.15** per instance; up to $565.75 at 5 instances (see note 5) |
| 4 | Staging slot | One slot on S\* and P\* plans unless `app_service.staging_slot_enabled = false` (`modules/app-service/main.tf:24`, `:28`, `:472-473`) | No extra charge ([Microsoft Learn](https://learn.microsoft.com/en-us/azure/app-service/deploy-staging-slots)) | $0.00 |
| 5 | MySQL Flexible Server, Burstable **B2s** | Nonprod default `database.sku_name` (`modules/wordpress-site/main.tf:100`) | $0.068 per hour | **$49.64** |
| 6 | MySQL Flexible Server, General Purpose **D2ds_v4** | Production default `database.sku_name` (`modules/wordpress-site/main.tf:100`) | $0.0855 per vCore-hour × 2 vCores | **$124.83** |
| 7 | MySQL storage | 100 GB to start (`modules/wordpress-site/variables.tf:89`); auto-grow is on (`modules/wordpress-site/variables.tf:94`), so it can grow | $0.115 per GB-month | **$11.50** at 100 GB |
| 8 | MySQL pre-provisioned IOPS | 700 IOPS (`modules/wordpress-site/variables.tf:90`) | $0.05 per IOPS-month for additional IOPS | **UNKNOWN**, between $0.00 and $35.00 (see note 1) |
| 9 | MySQL backup storage | 7 days nonprod, 30 days production; geo-redundant in production (`modules/wordpress-site/main.tf:103-104`) | Free up to 100% of provisioned storage, then $0.095 per GB-month; geo-redundant backup is charged at 2× | Usage |
| 10 | Private DNS zone | One per site, for MySQL (`modules/dns-zones/main.tf:7-8`) | $0.50 per zone-month (first 25 zones), plus $0.40 per million queries | **$0.50** + usage |
| 11 | Virtual network and App Service VNet integration | One VNet per site (`modules/wordpress-site/main.tf:333-348`) | Free ([VNet pricing](https://azure.microsoft.com/en-us/pricing/details/virtual-network/), [VNet integration](https://learn.microsoft.com/en-us/azure/app-service/overview-vnet-integration)) | $0.00 |
| 12 | Blob storage, Standard LRS, Hot | One account per site (`modules/storage/variables.tf:88-102`) | $0.0208 per GB-month; writes $0.05 per 10,000; reads $0.004 per 10,000 | Usage |
| 13 | Key Vault, Standard | One vault per site (`modules/key-vault/main.tf:39`) | $0.03 per 10,000 operations | Usage |
| 14 | Log Analytics (also holds Application Insights data) | One workspace per site unless you pass your own (`modules/wordpress-site/main.tf:372-382`) | First 5 GB a month per billing account free, then $2.30 per GB ingested. Retention beyond the included period: $0.10 per GB-month (see note 2) | Usage |
| 15 | Metric alert rules | Three baseline alerts when `alert_recipients` or `extra_action_group_ids` is set (`modules/wordpress-site/main.tf:868-969`) | First 10 time series a month $0.00, then $0.10 per time series | $0.00 to $0.30 |
| 16 | Log search alert, 5xx rate (opt-in) | Evaluates every 5 minutes by default (`modules/wordpress-site/variables.tf:596`) | $1.50 per rule-month at a 5-minute frequency | $1.50 when enabled |
| 17 | Standard availability test (opt-in) | Every 300 s from 5 locations by default (`modules/wordpress-site/variables.tf:902-904`) | $0.0005 per test run | $21.90 per test (43,800 runs) |
| 18 | Azure Front Door **Standard** | **Not usable with this module at v5.0.0** (see note 4) | $35.00 per month base fee, plus requests and data transfer | n/a |
| 19 | Azure Front Door **Premium** | The module's default Front Door SKU (`modules/wordpress-site/variables.tf:526`), and the only one that works (note 4) | $330.00 per month base fee, plus requests and data transfer | **$330.00** + usage |
| 20 | **Total, first test site** (nonprod, S1 dedicated plan at 1 instance, no CDN) | Rows 2 + 5 + 7 + 10 | | **$130.99** + row 8 + usage |
| 21 | **Total, production defaults** (P1v3 dedicated plan at 1 instance, no CDN) | Rows 3 + 6 + 7 + 10 | | **$249.98** + row 8 + usage |
| 22 | App Service backup storage (opt-in) | Blobs in the site's account when `app_service_backup_enabled = true`: one backup per `frequency_interval` (daily by default), each at most 10 GB, kept `retention_period_days` (30 by default), with previous versions expired by a lifecycle rule ([Backup & Recovery](../modules/wordpress-site/README.md#backup--recovery)) | Row 12's storage and operation prices; the backups are ordinary blobs | Usage; at most 30 × 10 GB × $0.0208 = **$6.24** at the defaults (see note 6) |

Notes:

1. **IOPS.** The module provisions 700 IOPS. Microsoft's pages say that pre-provisioned IOPS are "paid for
   regardless of usage", and that additional IOPS cost $0.05 per IOPS-month. They do not say how many IOPS are
   included with the storage. So the IOPS charge is **UNKNOWN**: at most 700 × $0.05 = $35.00 a month.
   Check the first invoice, or the meter in Azure Cost Management.
2. **Log retention.** Analytics Logs include 31 days of retention, and Application Insights data includes 90 days
   ([Azure Monitor pricing](https://azure.microsoft.com/en-us/pricing/details/monitor/)). The workspace keeps
   30 days in nonprod and 90 days in production (`modules/wordpress-site/main.tf:213`). So in production, the
   App Service and MySQL log tables are charged retention for the days beyond 31.
3. **Cloudflare** plan fees are not Azure prices, so they are not in the table. The module's Cloudflare defaults
   fit the Free plan for one site per zone. `cloudflare.enable_page_rules` defaults to `true`
   (`modules/wordpress-site/variables.tf:555`), and every site creates its own three page rules. Their URLs are
   built from the zone's domain, not the site's host name, so they match every host in the zone
   (`modules/cloudflare/page-rules.tf:17-86`). Free allows three page rules per zone
   ([Page Rules](https://developers.cloudflare.com/rules/page-rules/)). A second site or environment in the same
   zone, or a page rule the zone already has, makes the apply fail because Cloudflare rejects the fourth page rule.
   On any plan, keep `enable_page_rules = true` on one long-lived site per
   zone, such as the production apex site, and set it to `false` on the others. The copies would repeat the same
   three URLs and add nothing, and whether a paid zone accepts them has not been tested. If you remove the site
   that holds the rules, every site in the zone loses them.

   `cloudflare.enable_waf` needs Business or higher: its login rate limit matches on the request method, which
   Cloudflare offers in rate-limiting rules from Business up (`modules/cloudflare/waf.tf`, `wp_login_ratelimit`;
   [rate limiting rules](https://developers.cloudflare.com/waf/rate-limiting-rules/)). Business is necessary but not
   sufficient: both rate-limit rules omit the `cf.colo.id` characteristic, so do not rely on `enable_waf` on any plan
   until the module adds it (see the [security model](security-model.md#waf-rules-beyond-what-the-cdn-plan-provides)).
   See [Cloudflare plans](https://www.cloudflare.com/plans/).
4. **Front Door needs Premium.** With `cdn_provider = "azure_front_door"` the module creates a **Premium** profile
   unless you set `front_door.sku_name` (`modules/wordpress-site/main.tf:188`). Do not set it to
   `Standard_AzureFrontDoor`. The module's WAF policy always carries managed rule sets
   (`modules/front-door/main.tf:123-183`), and the azurerm provider accepts managed rules only on the Premium SKU
   ([provider docs](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/cdn_frontdoor_firewall_policy)).
5. **Autoscale.** Every dedicated plan gets an autoscale setting: 1 to 5 instances, scaling out when CPU passes
   70% or memory passes 80% (`modules/app-service/main.tf:614-698`: capacity at `:625-629`, scale-out rules at `:632-672`). Each instance costs
   the row's hourly price. The totals assume one instance. A shared plan has no autoscale setting unless you set
   `enable_autoscale = true` (`modules/shared-infrastructure/variables.tf:50-53`).
6. **v4.3.0 opt-ins.** The staging-slot opt-out (the slot is free, row 4), the `storage-key` secret opt-out and the
   passwordless database access (user-assigned identities you create, a Microsoft Entra administrator and server
   parameters) add or remove no billed resource in this table. The scheduled App Service backup adds blob storage
   (row 22); the `time` resources that schedule its SAS are free. Row 22's bound assumes every backup reaches the
   10 GB cap; a real backup is usually far smaller.
7. **Changes since v4.3.0.** v4.3.5 makes the app and its staging slot each own the profile-specific
   `X-Azure-FDID` restriction and adds a fourth Front Door caching rule for fonts; v5.0.0 removes two inputs that
   nothing read. None of them adds a billed resource in this table; see the [upgrade index](upgrading/README.md).

## Steps

### 1. Estimate a dedicated plan per site

Add one App Service row, one MySQL compute row, row 7 and row 10, for each site. Then add the opt-in rows you
enable. Row 20 is the configuration of the first test site. Row 21 is a production site that keeps every default.

### 2. Estimate a shared plan

A shared plan is paid once. Every site still pays for its own MySQL server, storage, Key Vault and DNS zone,
because the site module creates those per site (`modules/wordpress-site/main.tf:351-363`, `:405-578`).
[Share one plan between sites](operations/share-a-plan.md) explains the shared plan.

Worked example: three nonprod sites, each on Burstable B2s with 100 GB, with every plan at one instance,
excluding row 8 and usage.

| Layout | Plan cost | Per-site cost (rows 5 + 7 + 10) | Total |
|---|---|---|---|
| Three dedicated S1 plans | 3 × $69.35 | 3 × $61.64 | $392.97 |
| One shared S1 plan | $69.35 | 3 × $61.64 | $254.27 |
| One shared B1 plan (no slots) | $12.41 | 3 × $61.64 | $197.33 |

How many sites one plan can carry is **UNKNOWN**: it depends on traffic, plugins and PHP memory. The module
sets `PHP_MEMORY_LIMIT = 256M` on every site and its staging slot, on a dedicated plan as well as a shared one
(`modules/app-service/main.tf:91-98`, `:348`, `:592`). The container's default and maximum is 512M
([Microsoft Learn](https://learn.microsoft.com/en-us/azure/app-service/reference-app-settings#wordpress)), so 256M is
a module choice, not a limit of the shared plan. Watch the plan's CPU and memory metrics after each site you add.

### 3. Re-price for another region or date

Query the Retail Prices API. For example, Linux App Service in West Europe:

```bash
curl -sS "https://prices.azure.com/api/retail/prices?\$filter=serviceName%20eq%20'Azure%20App%20Service'%20and%20armRegionName%20eq%20'westeurope'%20and%20priceType%20eq%20'Consumption'" \
  | jq -r '.Items[] | select(.productName | test("Linux")) | [.productName, .skuName, .meterName, .unitOfMeasure, .retailPrice] | @tsv'
```

The rows above came from these meters. Use the same `serviceName` and match on `productName` and `meterName`. For
other services, change `serviceName`, drop or change the `test("Linux")` filter, and follow `NextPageLink`, because the
API returns at most 1,000 items per page.

| Rows | `serviceName` | `productName` / `meterName` |
|---|---|---|
| 1-3 | Azure App Service | `Azure App Service Basic Plan - Linux` / `B1`; `Azure App Service Standard Plan - Linux` / `S1 App`; `Azure App Service Premium v3 Plan - Linux` / `P1 v3 App` |
| 5 | Azure Database for MySQL | `Azure Database for MySQL Flexible Server Burstable BS Series Compute` / `B2S` |
| 6 | Azure Database for MySQL | `Azure Database for MySQL Flexible Server General Purpose Series Compute` / `vCore` |
| 7-9 | Azure Database for MySQL | `Azure Database for MySQL Flexible Server Storage` / `Storage Data Stored`, `Additional IOPS`; `Azure Database for MySQL Flexible Server Backup Storage` / `Backup Storage LRS Data Stored` |
| 10 | Azure DNS | `Azure DNS` / `Private Zone`, `Private Queries` |
| 12 | Storage | `General Block Blob v2` / `Hot LRS Data Stored`, `Hot LRS Write Operations`, `Hot Read Operations` |
| 13 | Key Vault | `Key Vault` / `Operations` (sku `Standard`) |
| 14 | Log Analytics | `Log Analytics` / `Analytics Logs Data Ingestion`, `Analytics Logs Data Retention` |
| 15-17 | Azure Monitor | `Alerts Metric Monitored`; `Alerts System Log Monitored at 5 Minute Frequency`; `Standard Web Test Execution` |
| 18-19 | Azure Front Door Service | `Standard Base Fees`; `Premium Base Fees` |

## Verify

After a full month, compare the table with **Cost Management → Cost analysis** for the site's resource groups,
grouped by meter. If a figure differs by more than rounding, re-run step 3 and update this page.

## Rollback

Not applicable. This page changes nothing in Azure.

## References

- [Azure Retail Prices API](https://learn.microsoft.com/en-us/rest/api/cost-management/retail-prices/azure-retail-prices)
- [App Service pricing (Linux)](https://azure.microsoft.com/en-us/pricing/details/app-service/linux/)
- [Azure Database for MySQL Flexible Server pricing](https://azure.microsoft.com/en-us/pricing/details/mysql/flexible-server/)
- [Azure Monitor pricing](https://azure.microsoft.com/en-us/pricing/details/monitor/)
- [Azure Front Door pricing](https://azure.microsoft.com/en-us/pricing/details/frontdoor/)
- [Azure DNS pricing](https://azure.microsoft.com/en-us/pricing/details/dns/)
- [Storage IOPS in Azure Database for MySQL Flexible Server](https://learn.microsoft.com/en-us/azure/mysql/flexible-server/concepts-service-tiers-storage)
- [Set up staging environments in Azure App Service](https://learn.microsoft.com/en-us/azure/app-service/deploy-staging-slots)

## Next step

[Set up the pipeline](set-up-the-pipeline.md).
