# How it works

1. **[PERSON DECIDES]** An operator selects an environment, globally unique names, an Azure region, a CDN mode, network exposure, SKUs, backup settings, and optional controls ([getting started](../getting-started.md), [deployment guide](../deployment-guide.md)).
2. **[PERSON APPROVES]** An Azure administrator creates remote state and separate OIDC identities and grants their roles; these actions change Azure and require role-assignment authority ([state store](../set-up-the-pipeline.md#step-1-create-the-state-store), [nonprod identity](../set-up-the-pipeline.md#step-2-create-the-sign-in-identity), [production container and identity](../deployment-guide.md#create-the-container-and-the-identity)).
3. A root Terraform configuration calls `modules/wordpress-site` once for each site and may call `shared-infrastructure` when sites share an App Service plan ([module composition](../architecture.md#module-composition)).
4. Terraform creates the resource group, network, private DNS, database, storage, Key Vault, and App Service. It also creates Application Insights, a Log Analytics workspace unless one is passed in, and diagnostic settings for the web app and MySQL. A staging slot is included when the app SKU is S\* or P\* and the slot has not been turned off. A default call does not create a CDN, an alert rule, or an availability test ([architecture](../architecture.md#deployment-order), [overview](overview.md#what-one-call-deploys)).
5. The App Service uses VNet integration to reach MySQL on port 3306, and it reaches Key Vault and Storage through service-enabled subnets ([security model](../security-model.md#trust-boundaries)).
6. The app's managed identity resolves Key Vault references for the database password, storage key when enabled, and Application Insights connection string ([architecture](../architecture.md#secrets)).
7. Terraform creates either Cloudflare resources, Azure Front Door resources, or no edge resources, according to `cdn_provider` and the matching enable switch ([architecture](../architecture.md#at-a-glance)).
8. **[PERSON APPROVES]** A pull request plan is reviewed before merge; the documented production pipeline applies non-production from `main` and waits for a required reviewer before production ([deployment guide](../deployment-guide.md#how-the-pipeline-runs)).
9. **[PERSON DECIDES]** After deployment, an operator verifies the host, health response, firewall settings, closed installer, and administrator list ([getting started](../getting-started.md#step-8-check-the-rest)).
10. **[PERSON DECIDES]** Operators use the runbooks for later deployment, upgrade, backup, restore, alert testing, rotation, image changes, database upgrades, and faults ([operations index](../operations/README.md)).

### Deploy and Platform

What one call creates. The default call follows the "Default call" branch. The "Only when set" branch is empty unless the consumer changes those inputs.

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 460, "padding": 8}}}%%
flowchart LR
    onecall["One call to modules/wordpress-site"]
    onecall --> def["Default call"]
    onecall --> opt["Only when set"]
    def --> rg["Site resource group"]
    def --> net["Virtual network, three subnets, private DNS zone"]
    def --> db["MySQL Flexible Server on the delegated subnet"]
    def --> st["Storage account"]
    def --> kv["Key Vault"]
    def --> app["Linux web app on P1v3"]
    def --> slot["Staging slot, because P1v3 matches S or P"]
    def --> appi["Application Insights"]
    def --> law["Log Analytics workspace"]
    def --> diag["Diagnostic settings for the web app and MySQL"]
    opt --> cdn["Cloudflare if provider is cloudflare and cloudflare.enabled is true. Front Door if provider is azure_front_door and front_door.enabled is true. Default provider direct creates neither."]
    opt --> alerts["Three baseline metric alerts if alert_recipients or extra_action_group_ids is set"]
    opt --> tests["One standard availability test per availability_tests entry. The map is empty by default."]
    opt --> backup["App Service custom backup if app_service_backup_enabled is true"]
```

### Observe

Telemetry after the site exists. Classic URL ping tests are not declared.

```mermaid
flowchart TB
    site["Deployed site"]
    site --> always["On every call"]
    site --> route["Only with an alert route"]
    site --> optin["Only when that input is set"]
    always --> http["Web app diagnostic setting: four App Service log categories by default, plus AllMetrics. AppServiceIPSecAuditLogs and AppServiceAuditLogs only when their inputs are true."]
    always --> mysql["MySQL diagnostic setting: slow logs, audit logs, AllMetrics. Both logs stay empty until their inputs turn them on."]
    always --> appi["Application Insights, workspace-based"]
    route --> base["Baseline alerts: HTTP 5xx, response time, plan CPU"]
    optin --> avail["Standard availability test and one metric alert per map entry. The plan fails if no alert route is set."]
    optin --> extra["Opt-in alert families: MySQL, 5xx rate, health check, resource health. Each is off by default and needs an alert route."]
    optin --> more["Diagnostic settings for Key Vault, the blob service, the staging slot, and Front Door when Front Door is created"]
```

The Deploy diagram is the default composition in [What one call deploys](overview.md#what-one-call-deploys). The Observe diagram is the diagnostic settings, baseline alerts and opt-in tests in `modules/wordpress-site/main.tf` and `modules/wordpress-site/monitoring.tf`. The consumer pipeline, including the production approval, is in the [deployment guide](../deployment-guide.md#how-the-pipeline-runs).
