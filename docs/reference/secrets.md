# Secrets in the site's Key Vault

This page shows how to add your own secrets to a site's Key Vault and give them to WordPress, and how to stop storing the
storage account key there.

## Custom secrets

The composition module stores three secrets of its own in the site's Key Vault
(`db-password`, `storage-key`, `appinsights-connection`; `storage-key` can be switched off, see
[below](#retiring-the-storage-key-secret)). Consumers can add their own
through `extra_secrets`, and surface them to WordPress as Key Vault references through
`extra_secret_app_settings`:

```hcl
module "wordpress_site" {
  source = "github.com/agenticcodingops/azure-wordpress//modules/wordpress-site?ref=v5.1.0"

  # ... other configuration ...

  extra_secrets = {
    "smtp-password" = var.smtp_relay_password
  }

  extra_secret_app_settings = {
    "SMTP_PASSWORD" = "smtp-password"
  }
}
```

The module resolves `smtp-password` to
`@Microsoft.KeyVault(SecretUri=https://<vault>/secrets/smtp-password)` internally and applies
it to both the production app and the staging slot. Both managed identities already hold
`Get`/`List` on secrets at vault scope, so nothing else is needed.

Build the reference inside the module rather than in your own configuration: doing it
consumer-side needs the module's `key_vault_uri` output fed back into that same module's
input, which Terraform rejects as a self-referential cycle. The
`key_vault_secret_versionless_uris` output is available if you need the URIs elsewhere.

Module-owned secret names always win on collision, so `extra_secrets` cannot clobber the
database password. Keys must be known at plan time.

## Retiring the `storage-key` secret

`storage-key` holds the storage account's primary access key. Its only reader in this module is the
`MICROSOFT_AZURE_ACCOUNT_KEY` app setting, which exists so an operator can install a Blob offload plugin;
the image installs none. If you do not use one, set both switches to stop writing the secret and to take the
key out of the app's environment:

```hcl
  app_service_storage_plugin_app_settings_enabled = false
  storage_key_secret_enabled                      = false
```

`storage_key_secret_enabled` defaults to `true`, so an upgrade plans no change. Setting it to `false` while
`app_service_storage_plugin_app_settings_enabled` is still `true` fails at plan, because that setting is a Key
Vault reference to the secret. On an existing site, `false` deletes the secret from the vault. That is a
data-plane delete, which a `CanNotDelete` lock does not block, so no lock change is needed; whether the secret
stays recoverable depends on the vault's purge protection (see the
[upgrade guide](../upgrading/v4.1.1-to-v4.3.0.md)). The account's shared-key access is unchanged, and the scheduled backup SAS is
derived from the account key directly, not from this secret.

## Next step

[Replace passwords and keys](../operations/rotate-secrets.md) shows how to change a secret later.
