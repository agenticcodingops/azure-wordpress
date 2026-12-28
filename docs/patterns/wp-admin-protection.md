# Build a sign-in check for the administration pages

This page describes a design. The repository does not include the plugin, the Cloudflare settings or the workflow. You must write and
test the plugin yourself. The design works only with `cdn_provider = "cloudflare"`.

It is optional. Without it, only the WordPress password protects `/wp-admin` and `/wp-login.php`
([Security model](../security-model.md#protecting-wp-admin)). With it, a person must first sign in to Cloudflare Access, and the site
itself then checks that they did. You need no change in the modules and no new release.

## How it works

The design has two parts, and you need both:

- **Cloudflare Access** stands in front of the administration pages and asks each visitor to sign in. It then adds a signed token to
  the request.
- **Your check** runs in WordPress. It reads the token and refuses a request without a valid one.

> [!WARNING]
> **Never turn on Cloudflare Access without the check.** There are ways round Cloudflare Access, and only the check closes them.

There are two ways round it:

- **From another Cloudflare account.** By default, the web app accepts traffic from every address of Cloudflare, not only from your
  account. A request from another account never meets your Access settings. Two settings of the module close this way:
  `app_service.cdn_origin_header_name` and `cdn_origin_header_values`
  ([Security model](../security-model.md#binding-the-origin-to-one-cdn-account)).
- **With an unusual address.** Access compares the domain and the path of the address
  ([Cloudflare](https://developers.cloudflare.com/cloudflare-one/access-controls/policies/app-paths/)). The web server reads the same
  address in its own way. In a test in October 2026, Access did not recognise `/wp-admin%2Findex.php` or
  `/wp-admin/admin-ajax.php/..%2F..%2Fwp-login.php`, and the web server opened the real administration page.

Your check looks at the PHP file that runs, not at the address, so neither way gets past it. Cloudflare gives the same advice: "Token
validation ensures that any requests which bypass Cloudflare Access (for example, due to a network misconfiguration) are rejected"
([Cloudflare](https://developers.cloudflare.com/cloudflare-one/access-controls/applications/http-apps/self-hosted-public-app/)).

```mermaid
sequenceDiagram
    autonumber
    actor V as Visitor
    participant A as Cloudflare Access
    participant I as Sign-in service
    participant S as Web server
    participant C as Your check
    participant W as WordPress
    V->>A: Open /wp-admin/
    opt Not signed in to Access
        A-->>V: Go to the sign-in service
        V->>I: Sign in
        I-->>A: Signed in
    end
    A->>S: Request with a signed token
    S->>C: The check runs first
    alt The token is valid
        C->>W: Continue
        W-->>V: Administration page
    else No valid token, mode report
        C->>W: Continue, and write a log line
        W-->>V: Administration page
    else No valid token, mode enforce
        C-->>V: 403, refused
    end
```

## Before you start

You need:

- **A site with `cdn_provider = "cloudflare"`**, and a nonprod site to test on.
- **The first way round Cloudflare closed.** Set the two header settings above. Send a request from a Cloudflare address without the
  header, and check that the site refuses it. Do this before you create a web app that will hold content. A new app has no plugin yet, so
  your check cannot protect its installer.
- **Two sign-in methods from different providers.** For example, your normal identity provider, and a one-time PIN that goes to a
  mailbox somewhere else. One failure then cannot lock you out of both.
- **SSH access to the web app**, tested. It is your way back in if something goes wrong.
- **A list of the anonymous handlers of your plugins.** Search their code for `wp_ajax_nopriv_` and `admin_post_nopriv_`, and for
  requests that the site sends to itself. Decide for each one whether it still works behind the check.
- **Your plugin**, written to the [specification](#what-the-check-must-do) below.

Then check the cache rules of your Cloudflare zone:

- A rule must keep `*/wp-admin/*` and `*/wp-login.php*` out of the cache. The module adds it while `cloudflare.enable_page_rules` is on, which
  is the default. If your site owns no page rules, add such a rule yourself.
- No other page rule or cache rule may store these two paths. Check this also if the module adds its rule. A page rule with **Cache Everything**
  follows the cache headers of the site, "unless Edge Cache TTL is also set"
  ([Cloudflare](https://developers.cloudflare.com/rules/page-rules/reference/settings/)).

Do every step in nonprod first. Go to the next step only when the checks of the last one pass.

## Step 1: Create the two Access applications

**This changes Cloudflare.** Keep the Access settings in a Terraform configuration of their own, with a token that can change only Access
applications and policies. A mistake here locks you out, so you want to read and undo it separately. The Zero Trust organisation and
the sign-in services can stay manual. Use their IDs as variables.

Use `cloudflare_zero_trust_access_application`, with the type `self_hosted` and `destinations` of the type `public`, and
`cloudflare_zero_trust_access_policy`. The arguments were checked against version 5.25.0 of the Cloudflare provider.

| Application | Covers | Policy |
| --- | --- | --- |
| `wp-admin-<env>` | `<host>/wp-admin` and `<host>/wp-login.php` | Allow, one policy for each address and sign-in method |
| `wp-admin-ajax-bypass-<env>` | `<host>/wp-admin/admin-ajax.php` | Bypass, for everyone |

Set them up like this:

- Write `/wp-admin` without a wildcard. "Using a wildcard in the Path field does not cover the parent path", so `/wp-admin/*` would leave
  `/wp-admin` open. Access ignores the query string, so every `wp-login.php?action=...` gets the same decision
  ([Cloudflare](https://developers.cloudflare.com/cloudflare-one/access-controls/policies/app-paths/)).
- Make one Allow policy for each pair of address and sign-in method. In it, include the one address and require the one `login_method`. So an
  administrator with two methods has two policies, for example the work address with your identity provider, and the address of the other mailbox
  with the one-time PIN. A person needs to match only one of the policies.
- Never put two sign-in methods into the Require rules of one policy. Cloudflare combines Require rules with AND, so nobody could sign in. Never put
  two addresses into one policy either. Include rules are combined with OR, so each address could use the method of the other
  ([Cloudflare](https://developers.cloudflare.com/cloudflare-one/access-controls/policies/)).
- Let a session last one working day, for example 12 hours. Leave the global session at its default. While that one is valid, Cloudflare
  renews the application's token by itself
  ([Cloudflare](https://developers.cloudflare.com/cloudflare-one/access-controls/access-settings/session-management/)).
- Set `prevent_destroy` on both applications. Each has an ID, called the AUD tag, and your check compares it. The ID changes if you delete
  an application and create it again
  ([Cloudflare](https://developers.cloudflare.com/cloudflare-one/access-controls/applications/http-apps/authorization-cookie/validating-json/)).
  Your check would then refuse you.
- You need no application for a `www` address that only redirects. Cloudflare redirects before it checks Access
  ([Cloudflare](https://developers.cloudflare.com/ruleset-engine/reference/phases-list/)).

Then sign in once through each policy, and run the first column of the [test table](#test-table).

From now until step 5, only Cloudflare Access protects these pages, and the ways round it are open. Keep that time short.

### Why one address stays open

`/wp-admin/admin-ajax.php` has a Bypass because WordPress and its plugins use it for visitors who are not signed in, and some plugins call
it from the server itself. The block editor also sends its regular signal there. If the Access session expires, Access answers such a request
with a 401 only when it carries `X-Requested-With: XMLHttpRequest`, so protecting it would disturb somebody who is editing. The more
specific path wins over `/wp-admin`, and Bypass "disables any Access enforcement"
([Cloudflare](https://developers.cloudflare.com/cloudflare-one/access-controls/policies/)).

This leaves something open. A stolen WordPress session cookie still works on `admin-ajax.php` and on `/wp-json/`. Through
`admin-ajax.php`, a signed-in administrator can install and delete plugins and edit files. Only WordPress protects those actions there. Keep
few plugins and keep a second factor on in WordPress. Later, you can let your check require a token for every request that carries a
WordPress session cookie. Do not expect these requests in the Access log. Cloudflare does not say whether it records them.

`admin-post.php` has no Bypass.

## Step 2: Install the check, switched off

Install the plugin file on the web app and on its staging slot, with the mode `off`. Nothing changes. Run the same test column again and
expect the same results.

## Step 3: Report for one day

1. Set the team domain, the AUD and the mode `report` in `app_service.extra_app_settings`. **This restarts the site.**
2. Empty the page cache of the site, over SSH. With W3 Total Cache:

   ```sh
   wp --allow-root --path=/home/site/wwwroot w3-total-cache flush all
   ```

3. Work normally for at least a day. Sign in with each method, edit, upload an image, and leave the editor open until the Access session
   has expired.
4. Read the log. Each of your own requests must say `decision=allow`. Read it before any restart. App Service does not keep this log
   across a restart. If the site restarted during the day, start the day again.

## Step 4: Prove the check

Most requests from outside stop at Cloudflare or at the firewall of the web app. They cannot show whether your check works. So send one
request from inside the container, over SSH:

```sh
curl -sS -H 'Host: <host>' -H 'X-Forwarded-Proto: https' http://127.0.0.1/wp-login.php
```

Without the second header, WordPress answers 302 and not the form. In the mode `report`, expect the sign-in form and a log line with
`would-refuse`. If you see the form but no log line, the check does not run. Stop and correct that.

## Step 5: Enforce

1. Set the mode `enforce`. **This restarts the site.**
2. Empty the page cache again, with the command of step 3.
3. Send the request of step 4 again. Expect the 403 of your check.
4. Run the whole [test table](#test-table).

## Step 6: Repeat in production

Do steps 1 to 5 for the production host, in the same order. Each one is a production change and needs your normal approval. If nobody uses
the site yet, the day in `report` can be shorter.

## Step 7: Test it on a schedule

Run the read-only rows of the test table every day and after each deployment. Such a test sends no token, so it does not see if the check
starts to refuse a real administrator, for example after somebody created the application again. Only a real sign-in shows that.

## If you cannot sign in

SSH through the SCM site (`az webapp ssh`) always goes round Access and round your check. `wp` commands work there. Never close that way.

| What happened | What to do |
| --- | --- |
| Your sign-in service is down | Sign in with the second method |
| Access is down, or a policy refuses you | The request never reaches the site, so the off switch does not help. Use `wp` over SSH for urgent work. Correct the policy, or wait |
| Access lets you in, but the check refuses you | Look for old signing keys, or for a wrong team domain or AUD. Make sure that the Access application still covers the host. Then use the [off switch](#the-off-switch), correct the setting or refresh the keys, and remove the off switch |
| The Access application is gone | Create it again first. It gets a new AUD. Then use the off switch, change the AUD setting, and remove the off switch when the setting works |
| SSH does not work while the check enforces | Set the mode to `off` or `report` through Terraform. The site restarts. Send the request of step 4 when SSH works again |
| WordPress refuses your password | See below |

If WordPress refuses your password:

1. Try the first password of the site, from the vault or the Terraform state. If somebody restored an old database, the old password is back.
   If it works, change it at once.
2. If not, set a new one over SSH. The command asks for the password, so it does not stay in the history:

   ```sh
   . /etc/profile
   wp user update <login> --prompt=user_pass --path=/home/site/wwwroot --allow-root
   ```

3. Do not wait for the "Lost your password" email. It arrives only if the site has [a mail service](../../README.md#outbound-email-smtp-relay).
   Without one, WordPress says "Check your email" and sends nothing.

## The off switch

The off switch is a file on the web app, for example `/home/site/access-gate.disabled`. While it exists, your check lets everything through in
the modes `report` and `enforce`, and logs `decision=kill-switch`. It works at once, without a deployment. Create it over SSH with `touch`, and
delete it with `rm -f`.

- **Use it only while an Access application still covers the host,** and no wide Bypass policy opens it. Otherwise only the WordPress
  password is left.
- Delete it as soon as you have solved the problem.
- Do not leave it there in the mode `off`. It does nothing then, but it would silently switch off the next `report` or `enforce`.
- The file is outside the public folder, so that restoring the site neither removes it nor brings it back.

The off switch must not be easier to use than removing the check. On this image, the PHP user can write in `/home/site`, so an attacker who
controls the site could create the file. The same user can also delete the plugin itself, so the file makes nothing worse. Check this on your
own image.

## Turn it off, or remove it

To turn it off for longer, set the mode to `report` or `off` and deploy. The site restarts. Take the host off the list of your scheduled test, or
that test fails.

To remove it, keep this order:

1. Set the mode to `off`. Prove it with the request of step 4: you see the form, and there is no log line.
2. Delete the off switch, if it exists.
3. Remove the Access applications in a change of their own. First remove `prevent_destroy`.
4. Delete the plugin file, if you want.

> [!WARNING]
> **Never remove an Access application while the check enforces.** Requests then arrive without a token, and the check refuses you.

## Test table

Send each request with no cookie and no token. Do not follow redirects, and send the address exactly as written, with
`curl --path-as-is`. **Access** means a 302 to the team domain. **Check** means the 403 of your check.

| Request | After step 1 | After step 5 | It fails if you see |
| --- | --- | --- | --- |
| `/wp-login.php`, `/wp-login.php?action=lostpassword` | Access | Access | The sign-in form |
| `/wp-admin`, `/wp-admin/`, `/wp-admin/admin-post.php` | Access | Access | A 301 or 302 from the site. For `admin-post.php`, an empty page with 200 |
| `/WP-LOGIN.php`, `/Wp-Admin/index.php` | Access | Access or Check | The form, or a 302 from WordPress |
| `/wp-admin%2Findex.php`, `/x%2F..%2Fwp-login.php` | The answer of WordPress | Check | The form |
| `/wp-admin/admin-ajax.php/..%2F..%2Fwp-login.php` | The form | Check | The form |
| `/wp-admin/admin-ajax.php` | `400 0` | `400 0` | Access or Check |
| `/wp-admin/admin-ajax.php?action=heartbeat` | 200 with JSON | 200 with JSON | Access or Check |
| `/wp-cron.php`, `/`, `/wp-json/` | 200 | 200 | Anything else |
| `/wp-admin/install.php`, if you block it in Cloudflare | The block page | The block page | Anything else |
| `/wp-admin/upgrade.php`, `/wp-admin/maint/repair.php` | Access | Access or Check | The Update or Repair page |
| `/WP-LOGIN.php` with `-H 'Cf-Access-Jwt-Assertion: a.b.c'` | Access | Access or Check | The form |
| The request from inside the container (step 4) | The form | Check. In `report`: the form and a `would-refuse` line | The form with no log line |

Then do this in a browser, after step 1 and after step 5: sign in with each method, then with the WordPress password and the second factor. Save a
draft and upload an image. Sign out of Access at `/cdn-cgi/access/logout` while the editor is open, and go on editing. Let WordPress ask you to
sign in again while you edit. Every action must work.

## What the check must do

Write it as a must-use plugin. WordPress loads those before all other plugins, and before `wp-login.php` reads a password.

**Which requests it checks**

- It decides on the PHP file that runs (on this image, `SCRIPT_FILENAME`), never on the address. It turns the path into lower case once.
- It checks a path that ends in `/wp-login.php`, and every path under the resolved `wp-admin` folder. It lets exactly
  `wp-admin/admin-ajax.php` through, and `wp` commands. To detect those, use a constant that only WP-CLI defines.
- It must not use the constant `WP_ADMIN`. The files `install.php`, `upgrade.php`, `setup-config.php` and `maint/repair.php` do not define it.

**How it checks the token**

- It reads the header `Cf-Access-Jwt-Assertion`, not the cookie `CF_Authorization`. The cookie "is not guaranteed to be passed"
  ([Cloudflare](https://developers.cloudflare.com/cloudflare-one/access-controls/applications/http-apps/authorization-cookie/validating-json/)).
- It accepts only RS256, and never takes the algorithm from the token.
- It chooses the key by `kid` from `https://<team>.cloudflareaccess.com/cdn-cgi/access/certs`. The keys are in `keys` as JWK and in
  `public_certs` as PEM.
- It then checks the signature, `iss` (the team domain), `aud` (the application's ID), and `exp` and `nbf` with a small tolerance
  ([Cloudflare](https://developers.cloudflare.com/cloudflare-one/access-controls/applications/http-apps/authorization-cookie/application-token/)).

**How it keeps the keys**

- It stores the keys on `/home` and refreshes them every day. Cloudflare changes the key every 6 weeks, and the old one stays valid for 7 days.
- It never trusts stored keys for longer than 7 days after it fetched them. After that it refuses every token until a refresh works.
- WordPress runs scheduled tasks only when somebody visits the site. If your site has few visitors, call `wp-cron.php` from outside.
- An unknown `kid` starts a refresh, but only one at a time and at most one in five minutes, over all PHP processes. Use an exclusive lock that does
  not wait, on a file beside the keys. It must cover reading the time of the last attempt, the fetch, and writing the new time. Otherwise an attacker
  can send a new `kid` each time and make every request wait for Cloudflare.
- If the keys are too old, refresh them by hand from inside the container. First check that the address of the keys answers 200. Run the refresh **as the
  user of the web server, never as root**. That user can place a link in the folder, and root would write through it. Check that the time of the
  file changed.

**Settings**

- It has three settings: the mode, the team domain and the AUD. None is a secret. `extra_app_settings` gives them to the slot too. If
  `extra_secret_app_settings` has the same name, that one wins.
- No setting name may start with `HTTP_`. A visitor could set such a value with a request header.
- `off`, or an empty value: nothing runs. `report`: it checks and logs, but refuses nothing. `enforce`: it refuses with 403, a fixed text and
  `Cache-Control: no-store`. **Every other value enforces**, so a typing mistake does not open the site. If the team domain or the AUD is missing or wrong,
  `enforce` refuses every request that it checks.

**Log and cache**

- A log line holds the decision and the reason, for example `mode=report decision=would-refuse reason=no-token script=<path>`. It never holds the
  token, a claim or the value of a setting. On this image, `error_log()` writes under `/var/log`, which a restart empties.
- It sets `DONOTCACHEPAGE` on every request that it checks, also when it lets the request through.

**How you deliver it**

Replace the file in one move, compare its checksum, wait until PHP has loaded the new file, and read the result back.

## Caches

A cache can answer before your check runs.

**The page cache of WordPress.** A cache plugin answers from its own store, before must-use plugins load. In a test with W3 Total Cache 2.8.2 and
2.10.6 in September 2026, its list of excluded addresses did not recognise `/%77p-login.php`, and stored pages lived for an hour. That is why the check sets
`DONOTCACHEPAGE` and why you empty the cache twice, in steps 3 and 5. You can also wait until the stored pages have expired. You do not need to
empty the cache when you use the off switch.

**Cloudflare.** The module's page rules exclude the two paths. It is not known whether Cloudflare ever caches a page behind Access.

**Front Door.** This design does not cover it. For any site with Front Door, use release 4.3.2 or later. Before that, the route could also cache
`wp-admin/` and `wp-login.php`, unless the site sent `private`, `no-cache` or `no-store`
([Microsoft Learn](https://learn.microsoft.com/azure/frontdoor/front-door-caching)). If you cannot upgrade, write a rule of your own. Do not attach
the rule set of those older releases. Its first rule has order 0, applies to every request and would turn caching off for the whole site.

## Addresses that behave in a surprising way

| Address | Cloudflare Access | Web server | What to do |
| --- | --- | --- | --- |
| `/wp-admin` without a slash | Covered by `<host>/wp-admin`, not by `/wp-admin/*` | Redirects to `/wp-admin/` | Leave out the wildcard |
| `/wp-login.php` with any query | One decision for all | The pages for a lost password and for a new sign-in are protected too. So are the pages for visitors (`postpass`, `confirmaction`) | Accept that, or do not protect `wp-login.php` on a site whose visitors need them |
| `/WP-LOGIN.php`, `/Wp-Admin/index.php` | Recognised in the test. Cloudflare does not document it | Opens the real page. `/home` ignores upper and lower case | The check uses lower case |
| `/wp-admin%2Findex.php`, `/x%2F..%2Fwp-login.php` | Not recognised in the test | Opens the real page | The check looks at the file |
| `//wp-admin/`, `/x/../wp-admin/`, `/%77p-login.php` | Recognised. Cloudflare [normalises the address](https://developers.cloudflare.com/rules/normalization/) first | Opens the real page | Leave URL normalisation on |
| `/wp-admin/admin-ajax.php/..%2F..%2Fwp-login.php` | Not recognised. It starts with the open path | Runs `wp-login.php` | The check never compares the start of the address |
| `/wp-admin/upgrade.php`, `/wp-admin/maint/repair.php` | Covered | They do not define `WP_ADMIN`. `upgrade.php?step=upgrade_db` runs without asking who you are | The check uses the folder |
| `/wp-admin/install.php`, `/wp-admin/setup-config.php` | Covered | Open on a new app that has no plugin yet | Block both in Cloudflare with a custom rule on `http.request.uri.path`. The module has no such rule. Close the way from other accounts first, and let the container install WordPress, as [the first guide](../getting-started.md#the-administrator-account) does |
| `/wp-cron.php`, `/wp-json/...`, `/xmlrpc.php` | Not covered | Public. The image closes `xmlrpc.php` | This design does not protect them |

Access also ignores port numbers and everything after `#`.

## What this does not cover

- **Public addresses,** such as `/wp-json/` and `/wp-cron.php`. Another Cloudflare account can reach them until you set the two header settings.
- **`load-scripts.php` and `load-styles.php`.** They do not load WordPress, so no plugin runs for them (read in WordPress 7.1.2). Access covers them, but the
  way from other accounts stays open until you close it.
- **Sites whose visitors use `wp-login.php`,** for example for protected posts, registration or privacy requests.
- **Azure Front Door.** A sign-in service for Front Door needs another design.

### The staging slot

Access cannot cover a slot, because the slot has no host name in your zone. The slot gets the same three settings as production.

- **Install the plugin file in every deployment that can be swapped, slot included.** A swap moves the files of the slot to production. Without the file,
  production would have no check, although its mode says `enforce`
  ([Microsoft Learn](https://learn.microsoft.com/azure/app-service/deploy-staging-slots#swap-operation-steps)).
- You can keep `enforce` on the slot. You then reach its administration only with `wp` over SSH. Do not use the off switch there, because no Access
  application protects the slot.
- You can also set the slot's mode to `off` in `app_service.staging_app_settings_override`. Then **add the name of the mode setting to
  `app_service.extra_sticky_app_setting_names`.** Otherwise the next swap moves `off` to production
  ([Microsoft Learn](https://learn.microsoft.com/azure/app-service/deploy-staging-slots#which-settings-are-swapped)).
- After every swap, send the request of step 4 to the production host name.

## What was tested

One check was built to this design. These parts were tested with it:

- in nonprod and in production, `report` and `enforce`, with the test table after each change;
- in nonprod only, the off switch in the mode `enforce`: refused before, open while the file existed, refused again after;
- in nonprod only, the second sign-in method, and `wp` commands over SSH.

Two parts were **not** tested: turning the check off with a change of the setting, and removing an Access application past `prevent_destroy`. Treat them
as a design, and try them in nonprod first.

The plugin is not published. It is part of how people sign in, so publishing it would mean maintaining its security fixes, tests and releases, and that is
outside the scope of a repository of Terraform modules.

## Sources

Cloudflare: [application paths](https://developers.cloudflare.com/cloudflare-one/access-controls/policies/app-paths/),
[Access policies](https://developers.cloudflare.com/cloudflare-one/access-controls/policies/),
[session management](https://developers.cloudflare.com/cloudflare-one/access-controls/access-settings/session-management/),
[publish a self-hosted application](https://developers.cloudflare.com/cloudflare-one/access-controls/applications/http-apps/self-hosted-public-app/),
[validate JWTs](https://developers.cloudflare.com/cloudflare-one/access-controls/applications/http-apps/authorization-cookie/validating-json/),
[application token](https://developers.cloudflare.com/cloudflare-one/access-controls/applications/http-apps/authorization-cookie/application-token/),
[phases list](https://developers.cloudflare.com/ruleset-engine/reference/phases-list/),
[URL normalisation](https://developers.cloudflare.com/rules/normalization/).

Microsoft: [Front Door caching](https://learn.microsoft.com/azure/frontdoor/front-door-caching),
[deployment slots](https://learn.microsoft.com/azure/app-service/deploy-staging-slots).

The repository: `modules/cloudflare/page-rules.tf`, `modules/front-door/main.tf` and `modules/app-service/main.tf`.

## Next step

Go back to [Check the security settings](../security-model.md) for the other settings that are open by default.
