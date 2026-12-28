# Questions the repository cannot answer

- Has the documented v5.1.0 getting-started deployment completed successfully against live Azure, rather than only a mocked provider ([test record](../getting-started.md#how-this-configuration-was-tested))?
- Has anyone deployed a site with OpenTofu? CI runs only `init` and `validate` with it ([repository README](../../README.md#limits)).
- Which Azure CLI, GitHub CLI, Git, and operating-system versions are supported on a clean operator machine ([getting started prerequisites](../getting-started.md#before-you-start))?
- What are the production uptime, request latency, error rate, recovery time, recovery point, traffic volume, and resource-utilization measurements for deployed sites ([operations alerting](../operations/alerting.md), [backup runbook](../operations/backup-and-restore.md))?
- How many real production sites or organizations use the modules, and what configurations do they run ([repository README](../../README.md))?
- What were the start time, end time, run URL, result, and artifacts for each CI validation cited by the repository ([validation workflow](../../.github/workflows/validate.yml))?
- Which currently open GitHub issues affect users, and which releases are planned to resolve them ([changelog](../../CHANGELOG.md))?
- Does Azure accept the dedicated B1 autoscale configuration that the getting-started guide deliberately avoids ([getting started choices](../getting-started.md#the-other-choices))?
- Which Blob offload plugin, if any, produces signed URLs that work with the module's private uploads container ([architecture media](../architecture.md#media))?
- What is the tested end-to-end procedure for rotating the database password, storage key, and backup SAS without an outage ([rotation runbook](../operations/rotate-secrets.md), [security unknowns](../security-model.md#unknowns))?
- What is the tested end-to-end result of MySQL point-in-time restore and App Service restore with a site that contains production-like data ([backup runbook](../operations/backup-and-restore.md))?
- What happens to WordPress with `mysql_require_secure_transport = true` and the container's default database SSL setting ([security unknowns](../security-model.md#unknowns))?
- Which security, privacy, compliance, data-residency, accessibility, and service-level requirements are intended for deployments ([security model](../security-model.md))?
- What operating ownership, on-call coverage, escalation route, maintenance window, and incident process should a consuming team use ([operations index](../operations/README.md))?
- What are the measured monthly costs for real deployments, including traffic, logs, backups, DNS, support, and taxes rather than dated list-price estimates ([cost guide](../cost.md))?
- Is the repository's documented SMTP approach tested with any relay and plugin combination, and what delivery results were observed ([README SMTP section](../../README.md#outbound-email-smtp-relay))?
