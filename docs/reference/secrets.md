# Secrets in the site's Key Vault

This page shows how to add your own secrets to a site's Key Vault and give them to WordPress, and how to stop storing the
storage account key there.

## Custom secrets

The module stores three secrets of its own in the vault: `db-password`, `storage-key` and `appinsights-connection`. You can
[switch off `storage-key`](#retiring-the-storage-key-secret). To add your own secrets, use `extra_secrets`. To give one to
WordPress as a setting, use `extra_secret_app_settings`.

This example stores the password of a mail relay. Add the two blocks to the module call that you have:

```hcl
module "wordpress" {
  # Keep your source and your other settings here.

  extra_secrets = {
    "smtp-password" = var.smtp_relay_password
  }

  extra_secret_app_settings = {
    "SMTP_PASSWORD" = "smtp-password"
  }
}
```

You must also declare the variable, and your pipeline must give it a value. [Send email from WordPress](outbound-email.md)
shows both, in steps 1 and 2. Do the same for any other secret.

The module turns `smtp-password` into a Key Vault reference,
`@Microsoft.KeyVault(SecretUri=https://<vault>/secrets/smtp-password)`. It adds the setting to the web app and to the staging
slot. Both can already read the vault, so you need to do nothing else.

What to know:

- Do not build the reference yourself from the module's output `key_vault_uri`. The module would then need its own output as an
  input, and Terraform refuses such a cycle. If you need the addresses of the secrets somewhere else, use the output
  `key_vault_secret_versionless_uris`.
- You cannot replace a secret that the module stores. If the name is the same, the module's value is used.
- Terraform must know the names of your secrets when it makes the plan.

## Retiring the `storage-key` secret

`storage-key` holds the primary access key of the storage account. In this module, only the app setting
`MICROSOFT_AZURE_ACCOUNT_KEY` reads it. That setting is there for a plugin that keeps uploads in Blob Storage, and the
WordPress image installs no such plugin. If you do not use one, you can stop storing the secret and take the key out of the
app's environment.

First remove every entry of `extra_secret_app_settings` that points at `"storage-key"`, and every use of
`key_vault_secret_versionless_uris["storage-key"]`. Otherwise the plan fails. Then set both of these:

```hcl
  app_service_storage_plugin_app_settings_enabled = false
  storage_key_secret_enabled                      = false
```

[Remove the storage key from the vault](../operations/optional-features.md#remove-the-storage-key-from-the-vault) has the steps
in order.

What to know:

- `storage_key_secret_enabled` is `true` by default, so an upgrade changes nothing.
- If only `storage_key_secret_enabled` is `false`, the plan fails, because the app setting still points at the secret.
- **On an existing site, the apply deletes the secret from the vault.** A `CanNotDelete` lock does not stop that. Whether you can
  get the secret back depends on the vault's purge protection ([upgrade note](../upgrading/v4.1.1-to-v4.3.0.md)).
- The key of the storage account itself still works. The scheduled backup uses that key directly, not this secret.

## Next step

[Replace passwords and keys](../operations/rotate-secrets.md) shows how to change a secret later.
