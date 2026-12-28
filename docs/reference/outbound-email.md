# Send email from WordPress

This page shows how to connect a site to a mail relay, so that WordPress can send password resets and notifications.

## Why you need a relay

**WordPress on App Service cannot send mail out of the box.** Azure blocks outbound port 25
on all App Service plans, and the Linux WordPress container has no mail server, so `wp_mail()` fails
silently, taking password resets, comment notifications and order confirmations with it.

## Set up the relay

Use an authenticated relay on port 587 and an SMTP plugin (WP Mail SMTP, Post SMTP, or
`WP_MAIL_SMTP` constants). Keep the password in Key Vault rather than in `wp-config.php` or
the plugin's database row:

```hcl
extra_secrets = {
  "smtp-password" = var.smtp_relay_password # e.g. a Google Workspace relay credential
}

app_service = {
  extra_app_settings = {
    "SMTP_HOST"       = "smtp-relay.gmail.com"
    "SMTP_PORT"       = "587"
    "SMTP_SECURE"     = "tls"
    "SMTP_AUTH"       = "true"
    "SMTP_USERNAME"   = "wordpress@example.com"
    "SMTP_FROM"       = "wordpress@example.com"
    "SMTP_FROM_NAME"  = "Example Site"
  }
}

extra_secret_app_settings = {
  "SMTP_PASSWORD" = "smtp-password"
}
```

## What to know

- **Port 25 is blocked and will not be unblocked.** Relays that only accept 25 will not work.
- The exact setting names depend on which SMTP plugin you use. The module passes them
  through unchanged and does not interpret them.
- Google Workspace SMTP relay additionally requires the sending domain to be authorised in
  the Workspace admin console; allow-listing by IP is impractical because App Service
  outbound IPs change when the plan scales.
- Add SPF/DKIM records for the relay to your DNS or mail will land in spam.

`extra_secrets` and `extra_secret_app_settings` are explained in [Custom secrets](secrets.md#custom-secrets).

## Next step

[Look after your sites](../operations/README.md) lists the guides for a site that runs.
