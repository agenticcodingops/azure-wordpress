# Send email from WordPress

This page shows how to connect a site to a mail relay, a service that sends email for the site. WordPress can then send
password resets and notifications.

This repository has no record of a test of these steps with a real relay and plugin. Try them on a test site first, and do the
check in step 6.

## Why you need a relay

**WordPress on App Service cannot send mail out of the box.** Azure blocks outbound port 25 on all App Service plans, and the
WordPress container has no mail server. So `wp_mail()`, the function that WordPress uses to send email, fails silently.
Password resets, comment notifications and order confirmations do not arrive.

## Before you start

You need:

- a site that you deployed with the [pipeline](../set-up-the-pipeline.md);
- an account with a mail relay that accepts a user name and a password on port 587. A relay that accepts only port 25 does not
  work;
- the right to change the DNS records of the domain that the email comes from;
- an SMTP plugin for WordPress, for example WP Mail SMTP or Post SMTP. Read in its documentation which settings it can take from
  environment variables, and what their names are.

## Step 1: Declare the password as a variable

Add this to the `main.tf` of the environment, for example `infra/nonprod/main.tf`. Do not write the password in the file:

```hcl
variable "smtp_relay_password" {
  type      = string
  sensitive = true
}
```

## Step 2: Give the pipeline the password

1. In your GitHub repository, open **Settings**, then **Secrets and variables**, then **Actions**. Add a **repository** secret
   named `SMTP_RELAY_PASSWORD`. A secret of the environment `nonprod` is not enough, because the plan job names no environment
   and could not read it.
2. In `.github/workflows/infrastructure.yml`, add this line under `env:` in the jobs `plan-nonprod` and `apply-nonprod`:

   ```yaml
         TF_VAR_smtp_relay_password: ${{ secrets.SMTP_RELAY_PASSWORD }}
   ```

Terraform reads the variable `smtp_relay_password` from the environment variable with the prefix `TF_VAR_`. When you do the same
for production, add the line to the production job too.

Anyone who can change a workflow in the repository can read a repository secret. Use a password that is only for this relay.

## Step 3: Add the settings to the module call

Add these lines to the module call that you have. **Do not add a second `app_service` block, and do not replace yours.** Put the
`SMTP_*` lines inside your own `extra_app_settings`, next to the `WORDPRESS_ADMIN_*` settings:

```hcl
module "wordpress" {
  # Keep your source and your other settings here.

  extra_secrets = {
    "smtp-password" = var.smtp_relay_password
  }

  extra_secret_app_settings = {
    "SMTP_PASSWORD" = "smtp-password"
  }

  app_service = {
    sku_name = "S1" # keep the size that you have

    extra_app_settings = {
      # Keep your three WORDPRESS_ADMIN_* settings here.

      SMTP_HOST      = "smtp-relay.gmail.com" # example: the relay of Google Workspace
      SMTP_PORT      = "587"
      SMTP_SECURE    = "tls"
      SMTP_AUTH      = "true"
      SMTP_USERNAME  = "wordpress@example.com"
      SMTP_FROM      = "wordpress@example.com"
      SMTP_FROM_NAME = "Example Site"
    }
  }
}
```

The names that start with `SMTP_` are examples. Use the names that your plugin expects. The module passes them on and does not
read them. The password goes to the site's Key Vault, and WordPress gets it as the setting `SMTP_PASSWORD`.
[Custom secrets](secrets.md#custom-secrets) explains how.

## Step 4: Open a pull request and merge it

Read the plan. Expect one new secret in the vault, and changes in place to the web app and its staging slot. If the plan destroys
or replaces something, do not merge. After the merge, the pipeline applies the change, and the web app restarts.

## Step 5: Install the plugin

In `/wp-admin`, open **Plugins** and install your SMTP plugin. App Service gives the settings from step 3 to WordPress as
environment variables. Set up the plugin to use them, as its documentation describes. Do not type the password into the plugin's
own page, because the plugin then keeps it in the database.

## Step 6: Check that an email arrives

1. In `/wp-admin`, open **Users** and check that your user has an email address that you can read.
2. Sign out. On the sign-in page, choose **Lost your password?** and enter your user name.
3. Expect an email with a link. Look in the spam folder too.

If nothing arrives, first check in the log of the relay whether it received the email.

## What to know

- **Azure does not open port 25.** Use port 587.
- Add the SPF and DKIM records of the relay to your DNS. Without them, email can land in spam.
- For the Google Workspace relay, an administrator must also authorise the sending domain in the Workspace admin console. Do not
  rely on a list of allowed IP addresses, because the outbound addresses of App Service change when the plan scales.

## Next step

[Look after your sites](../operations/README.md) lists the guides for a site that runs.
