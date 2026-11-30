# How it works

1. **[PERSON DECIDES]** An operator selects an environment, globally unique names, an Azure region, a CDN mode, network exposure, SKUs, backup settings, and optional controls ([getting started](../getting-started.md#steps), [deployment guide](../deployment-guide.md#steps)).
2. **[PERSON APPROVES]** An Azure administrator creates remote state and separate OIDC identities and grants their roles; these actions change Azure and require role-assignment authority ([deployment guide](../deployment-guide.md#step-1-create-the-state-store), [deployment guide](../deployment-guide.md#step-2-create-the-ci-identities)).
3. A root Terraform configuration calls `modules/wordpress-site` once for each site and may call `shared-infrastructure` when sites share an App Service plan ([repository README](../../README.md#module-composition)).
4. Terraform creates the resource group, network, private DNS, monitoring foundation, database, storage, Key Vault, and App Service in dependency order ([architecture](../architecture.md#deployment-order)).
5. The App Service uses VNet integration to reach MySQL on port 3306, and it reaches Key Vault and Storage through service-enabled subnets ([security model](../security-model.md#trust-boundaries)).
6. The app's managed identity resolves Key Vault references for the database password, storage key when enabled, and Application Insights connection string ([architecture](../architecture.md#secrets)).
7. Terraform creates either Cloudflare resources, Azure Front Door resources, or no edge resources, according to `cdn_provider` and the matching enable switch ([architecture](../architecture.md#at-a-glance)).
8. **[PERSON APPROVES]** A pull request plan is reviewed before merge; the documented production pipeline applies non-production from `main` and waits for a required reviewer before production ([deployment guide](../deployment-guide.md#how-the-pipeline-runs)).
9. **[PERSON DECIDES]** After deployment, an operator verifies the host, health response, firewall settings, closed installer, and administrator list ([getting started](../getting-started.md#verify)).
10. **[PERSON DECIDES]** Operators use the runbooks for later deployment, upgrade, backup, restore, alert testing, rotation, image changes, database upgrades, and faults ([operations index](../operations/README.md)).

```mermaid
flowchart LR
    Person["Person: choose configuration"] --> PR["Pull request"]
    PR --> ApprovePlan{"Person: approve plan and merge"}
    ApprovePlan --> CI["CI: Terraform plan/apply"]
    CI --> Site["wordpress-site module"]
    Site --> Net["Network and private DNS"]
    Site --> Data["MySQL, Storage, Key Vault"]
    Site --> App["App Service and staging slot"]
    Site --> Edge["Cloudflare, Front Door, or direct"]
    Site --> Monitor["Logs, insights, diagnostics, alerts"]
    Edge --> App
    App --> Data
    CI --> ProdApproval{"Person: approve production"}
    ProdApproval --> Prod["Production apply"]
```

The diagram condenses the repository's module composition and documented CI sequence ([repository README](../../README.md#module-composition), [deployment guide](../deployment-guide.md#how-the-pipeline-runs)).
