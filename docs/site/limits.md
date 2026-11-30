# Limits

- Direct mode is the default and admits traffic from anywhere, so the getting-started direct configuration is not a production configuration ([security model](../security-model.md#origin-restricted-to-the-cdn), [getting started](../getting-started.md#when-to-use)).
- The module does not create its Terraform backend, CI identities, role assignments for those identities, a private endpoint, an App Service custom-domain certificate, an SMTP relay, or a media-offload plugin ([architecture](../architecture.md#what-the-composition-does-not-create)).
- Terraform state contains generated and supplied secrets in plain text, while backend protection remains the consumer's responsibility ([security model](../security-model.md#terraform-state-holds-generated-secrets)).
- SCM/Kudu allows all addresses and basic-auth publishing is enabled by default unless the consumer changes those inputs ([security model](../security-model.md#scm-plane)).
- MySQL secure transport is off by default, and WordPress logs in as the server administrator with a password by default. The staged path (`mysql_entra_stage_*`) moves the production app to a token login, but Layout B keeps it an administrator identity and an enabled staging slot keeps its password login ([security model](../security-model.md#wordpress-connects-as-the-server-administrator)).
- Cloudflare address restrictions cover ranges shared by every Cloudflare account unless the optional origin header is configured ([security model](../security-model.md#binding-the-origin-to-one-cdn-account)).
- Blob media does not work merely by opening the storage firewall because anonymous blob access is disabled and the uploads container is private ([security model](../security-model.md#key-vault-and-storage-deny-public-access-by-default)).
- The database-password rotation procedure is an untested outline, and the backup-and-restore runbook marks some restore paths as not measured end to end ([rotation runbook](../operations/rotate-secrets.md#database-password-untested), [backup runbook](../operations/backup-and-restore.md)).
- A `CanNotDelete` lock makes replacement or removal fail until an operator removes the lock in an earlier apply ([operations conventions](../operations/README.md#conventions)).
- The changelog records past faults including an unattached Front Door cache rule set, an ineffective Cloudflare ruleset, and an incorrect 5xx-rate alert scope ([changelog](../../CHANGELOG.md#432-2026-10-31), [changelog](../../CHANGELOG.md#434-2026-11-12), [changelog](../../CHANGELOG.md#411-2026-10-02)).
- The repository's security model retains a numbered list of unresolved technical unknowns that can affect deployment choices ([security unknowns](../security-model.md#unknowns)).

License: Apache License 2.0 ([LICENSE](../../LICENSE)).
