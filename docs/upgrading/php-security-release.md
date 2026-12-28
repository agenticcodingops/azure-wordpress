# Take a PHP security release

Use this page when the PHP project publishes a security fix and the image of your site does not have it. When you finish, your site runs an image
with the fix, and you have proof of it.

The PHP version is part of the container image. The setting `wordpress_version` chooses the image by its tag. There are two kinds of tag:

- A **floating tag**, such as `8.3`. Azure decides when it moves to a newer image. You cannot choose the date or read the version in advance.
- A **dated tag**, such as `8.4_20261022.4.tuxprod`. It names one build, and it stays the same until you change it.

To take a fix on a day that you choose, set a dated tag. From then on, updating the image is your job.

```mermaid
flowchart TD
    A["1 Find an image with the fix"] --> B["2 Set its tag in nonprod"]
    B --> C{"3 and 4 Does the site run that image and that PHP?"}
    C -- Yes --> D["5 Watch the site for some hours"]
    C -- No --> R["Go back"]
    D -- "All checks pass" --> E["6 Set the same tag in production"]
    D -- "A check fails" --> R
```

## Before you start

You need:

- **The version with the fix**, from the [PHP news archive](https://www.php.net/archive/2026.php), for the PHP series that you run. Stay in that series. A move
  from 8.3 to 8.4 is an upgrade for WordPress and every plugin, and needs a longer test.
- **`curl`, `jq` and a Bash shell.** On Windows, use Git Bash. PowerShell does not run these commands as written.
- **The Azure CLI**, and access to the Log Analytics workspace of the site.
- **Logs from the staging slot, if your site has one.** Set `staging_slot_diagnostic_settings = { default = {} }` before you change the image. Without it, you
  cannot prove which image the slot runs. The setting exists from release 4.1.0. On an older release, or if you call `modules/app-service` directly, create a
  diagnostic setting for the slot with the category `AppServicePlatformLogs`. If you cannot do this quickly, do not delay the fix. Step 3 says how to go on
  without these logs.

## Step 1: Find an image with the fix

You read the version from Microsoft's public registry. You need no sign-in and no Azure. Start the shell with `set -euo pipefail`, so that an error stops you.

1. List the tags. A dated tag has the form `<php>_<YYYYMMDD>.<n>.tuxprod`:

   ```bash
   REPO=appsvc/wordpress-debian-php
   curl -sSf "https://mcr.microsoft.com/v2/$REPO/tags/list" | jq -r '.tags[]' | sort
   ```

2. Read the manifest of the tag that you want to check:

   ```bash
   TAG=8.4_20261022.4.tuxprod   # example: pick one from the list
   ACCEPT='application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json'
   curl -sSf -H "Accept: $ACCEPT" -D manifest.headers -o manifest.json "https://mcr.microsoft.com/v2/$REPO/manifests/$TAG"
   grep -i '^docker-content-digest' manifest.headers
   jq -r '.mediaType' manifest.json
   ```

   The first line of the output is the digest, the exact fingerprint of this image. Always send the same `Accept` header. Without it, the registry answers with 404 or
   with another digest.

3. Only if the second line ends in `image.index.v1+json` or `manifest.list.v2+json`, the tag covers several platforms. Then read the manifest for Linux on `amd64`:

   ```bash
   DIGEST=$(jq -r '.manifests[] | select(.platform.os == "linux" and .platform.architecture == "amd64") | .digest' manifest.json)
   curl -sSf -H "Accept: $ACCEPT" -D manifest.headers -o manifest.json "https://mcr.microsoft.com/v2/$REPO/manifests/$DIGEST"
   ```

   On 30 October 2026, no tag that was checked needed this.

4. Read the PHP version:

   ```bash
   CONFIG=$(jq -r '.config.digest' manifest.json)
   curl -sSfL -o config.json "https://mcr.microsoft.com/v2/$REPO/blobs/$CONFIG"
   echo "${CONFIG#sha256:}  config.json" | sha256sum -c -
   jq -r '.created, (.config.Env[] | select(startswith("PHP_VERSION=")))' config.json
   ```

   Expect `config.json: OK`, the time when the image was built, and `PHP_VERSION=8.4.27` for the example.

Compare `PHP_VERSION` with the version in the PHP announcement. **Do not trust the date in the tag.** It is not the date of the build. In October 2026, builds with a tag
dated one day before the PHP release already had the fix.

Write down the tag, the digest and `PHP_VERSION`. You need them for the proof.

## Step 2: Set the tag in nonprod

```hcl
wordpress_version = "8.4_20261022.4.tuxprod" # the build whose PHP_VERSION you read above
```

If you call `modules/app-service` directly, the input is `docker_image_tag`.

Open a pull request and read the plan. It must update `docker_image_name` in place on the web app, and on the staging slot if there is one. It must change nothing else.
**Merging it restarts the site.** Write down the time in UTC when the apply starts. You need it in steps 3 and 5.

## Step 3: Prove which image runs

Wait some minutes for the logs. Put the time of your change into this query, and run it in the Log Analytics workspace. It shows the newest start of each server:

```kusto
let change = datetime(2026-10-24T10:00:00Z); // the time when your apply started, in UTC
AppServicePlatformLogs
| where TimeGenerated > change
| where _ResourceId contains "<app-name>"
| where Message has "Creating container with image"
| summarize arg_max(TimeGenerated, ContainerId, Message) by _ResourceId, Host
| order by _ResourceId asc, Host asc
```

Each server of the plan starts its own container, and autoscale can start up to five. One server can run the new image while another still runs the old one. So check each
server, not only the newest line of all:

- **Every line** must name `appsvc/wordpress-debian-php` with exactly your tag. If one names anything else, Azure did not run what you asked for on that server.
  [Go back](#go-back).
- **Every server that the plan runs now** must have a line. If there are fewer lines than servers, a server has not started your image yet. Wait and run the query again. Until its
  line is there, this server is not proven, and you do not go on.
- **The staging slot** has lines of its own. Their `_ResourceId` ends in `/slots/staging`. Count the web app and the slot separately.

**If you collect no logs from the slot,** you cannot prove its image. Do not wait for it. Check its PHP version in step 4, write down that the image of the slot is not proven, and go
on when the web app is proven. Several builds have the same PHP version, so that check does not replace the log. Turn the logs on afterwards.

A line with `Pulling image:` proves nothing. Azure can fetch an image and not start it. If the table is empty for the web app, [Choose the container
image](../operations/image-tag-policy.md) has a query for the older table.

## Step 4: Prove which PHP serves the site

```bash
curl -sSI "https://<custom-domain>/?check=$(date +%s)" | grep -i -e '^x-powered-by' -e '^cf-cache-status' -e '^x-cache'
```

Expect `x-powered-by: PHP/` with the version from step 1, to the last digit. The answer comes from one server only, so it does not replace step 3. The other two headers tell you whether a CDN answered from its cache. If you see
`cf-cache-status: HIT`, `x-cache: TCP_HIT` or `x-cache: TCP_REMOTE_HIT`, the answer is old. Send the request again.

If the header `x-powered-by` is missing on a healthy site, PHP does not send it (`expose_php` is off). Read the version over SSH with `php -v`.

Then check the rest:

- The front page and the health check path answer 200.
- SSH works.
- The staging slot runs the same PHP version. Your browser probably cannot reach the slot, because it accepts only the addresses of your CDN. Use SSH, then run `php -v`:

  ```bash
  az webapp ssh --resource-group <app-resource-group> --name <app-name> --slot staging
  ```

## Step 5: Watch the site for some hours

For a security fix in the same series, some hours are enough. For a new series, plan some days. At the end, all six must be true:

- Steps 3 and 4 still give the same results. Use the same time of the change in the query, so that it covers all the hours since then.
- The front page, a page in `/wp-admin` after sign-in, and the health check path answer 200.
- Every scheduled job in that time succeeded: WordPress tasks, backups and your own tests.
- `AppServiceHTTPLogs` shows no more 5xx answers than on the days before.
- `AppServiceConsoleLogs` shows no fatal PHP error. Compare it with the last start of the old image. This image writes some harmless notices at every start.
- SSH still works, so that you can go back.

## Step 6: Use the same tag in production

Set the same tag in production, read the plan, and let it be approved. Repeat steps 3 and 4 there, with the time of the production apply. Use the tag and digest that you tested, not a newer build. The registry gets
several builds a week, and each is a different image.

Record for each site the tag, the digest, `PHP_VERSION` and the date.

## Go back

Set the last dated tag that you ran, apply, and repeat steps 3 and 4 with that tag and the time of this new apply.

- **The old image does not have the fix.** The site is then open to the attack again. If the new image causes a problem, first try another build of the same series with the
  fix. If only the old image works, keep visitors away from the site, or put it behind the firewall rules of your CDN, until a fixed image works.
- **Never go back to an older PHP series,** for example from 8.4 to 8.3. WordPress and its plugins already ran on the newer one.
- **Do not go back to a floating tag.** You cannot know which image you get. If the site had a floating tag before, find the last `Creating container with image:` line from before
  your change, and set that build as a dated tag.
- If steps 3 and 4 fail again, stop changing tags. Azure runs an image that you did not choose. Read the whole platform log since your first change, and ask Azure support.

A tag changes only the container image. It backs nothing up. Before you change the PHP series, [take a backup](../operations/backup-and-restore.md).

## Watch for the next fix

With a dated tag, nobody updates the image for you. Watch these:

- the [PHP news archive](https://www.php.net/archive/2026.php) and the mailing list `php.announce`;
- the list of tags in the registry, with step 1. Read `PHP_VERSION`, not the date in the tag;
- the [blog of the App Service team](https://azure.github.io/AppService/);
- the [end of support](https://www.php.net/supported-versions.php) of your PHP series. After that date there is no fixed image, so change the series before.

## Why you must prove it each time

A successful apply proves only what you asked Azure for. Azure decides what runs when the container starts. Microsoft does not document where it takes a tag of this image from. Two
measurements on real sites show both results:

- On 27 September 2026, a nonprod site was set to `8.3_20260922.3.tuxprod`, a tag that exists. Azure started
  `appsvc/wordpress-alpine-php:8.0_20241014.2.tuxprod` instead, from a registry inside Azure, and logged no error. The site ran PHP 8.0.30 and SSH stopped working. The cause is not known.
- On 24 October 2026, a site was set to `8.4_20261022.4.tuxprod`. Azure started exactly that image, first in nonprod and then in production.

Microsoft documents a [release channel](https://learn.microsoft.com/azure/app-service/overview-patch-os-runtime#control-runtime-patch-update-timing-with-platform-release-channel)
for its built-in runtimes. It does not say whether the tags of this image follow it.

## What happened on 21 October 2026

| What | Source |
| --- | --- |
| PHP released 8.4.27, 8.3.36, 8.2.35 and 8.5.12, "a security release fixing two critical vulnerabilities (CVE-2026-109618, CVE-2026-109619) that can allow unauthenticated remote code execution". It added: "there are no complete mitigations, updating is the only safe choice". It had announced the release one day before | php.net: [8.4.27](https://www.php.net/archive/2026.php#2026-10-21-4), [8.3.36](https://www.php.net/archive/2026.php#2026-10-21-3), [8.2.35](https://www.php.net/archive/2026.php#2026-10-21-2), [advisory](https://www.php.net/archive/2026.php#2026-10-21-5), [announcement](https://www.php.net/archive/2026.php#2026-10-21-1) |
| CISA asked everyone to update at once. On 26 October it added both to its list of vulnerabilities that attackers use | [CISA](https://www.cisa.gov/news-events/alerts/2026/10/21/critical-vulnerabilities-php-require-immediate-patching) |
| The App Service team wrote that WordPress apps from its marketplace "have been updated to patched PHP versions, except for apps still using the older Alpine-based images". It named no tag. Azure does not update custom containers | [App Service blog](https://azure.github.io/AppService/2026/10/21/php-critical-security-release-app-service-linux.html) |
| Builds with the fix existed within an hour, with the tag date `20261021.5` for each series. The last build before, `8.3_20261016.7.tuxprod`, has 8.3.35 | Measured on 30 October 2026 |
| The floating tags of the public registry had not moved nine days later. `8.3` still had PHP 8.3.26, and `8.2` had 8.2.27 | Measured on 30 October 2026 |
| Azure does not always run the registry's floating image. A site with the tag `8.3` ran the build `8.3_20260113.8.tuxprod`, with PHP 8.3.29. That was newer than the registry's `8.3` | Measured on 27 September 2026 |

## Sources

- `modules/wordpress-site/variables.tf`, `modules/app-service/variables.tf` and `modules/app-service/main.tf`
- [How to read an image from a registry](https://specs.opencontainers.org/distribution-spec/?v=v1.0.0#pull), in the OCI specification
- [`AppServicePlatformLogs`](https://learn.microsoft.com/azure/azure-monitor/reference/tables/appserviceplatformlogs)
- [`expose_php`](https://www.php.net/manual/en/ini.core.php#ini.expose-php)
- [Front Door caching](https://learn.microsoft.com/azure/frontdoor/front-door-caching)

## Next step

[Choose the container image](../operations/image-tag-policy.md) helps you decide between a floating and a dated tag for the long term.
