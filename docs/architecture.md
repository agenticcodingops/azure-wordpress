# How it fits together

This page shows what one call to `modules/wordpress-site` deploys, the order Terraform creates it in, and how
requests, secrets and telemetry move between the parts. Read it before you choose a `cdn_provider` or change
network settings.

It describes release **v5.0.0**, plus `custom_hostname_binding_enabled`, `custom_domain_verification_id`, `app_service_audit_logs_enabled` and `mysql_audit_log_enabled`, which need v5.1.0 or later. Every section ends with its sources: file paths and line ranges in the same revision of this repository as this page, relative to its root.
All were read at tag `v5.0.0` (commit [`c82360b`](https://github.com/agenticcodingops/azure-wordpress/tree/c82360b26a5bb7cd588d0ca8d3bfb638ad86ace2)); a change that moves a cited line updates it here. Where neither the
code nor Microsoft's documentation settles a question, the text says **UNKNOWN**.

- [At a glance](#at-a-glance)
- [Container view](#container-view)
- [Modules](#modules)
- [Deployment order](#deployment-order)
- [Request flow: Cloudflare](#request-flow-cloudflare)
- [Request flow: Azure Front Door](#request-flow-azure-front-door)
- [Request flow: direct](#request-flow-direct)
- [Media](#media)
- [Secrets](#secrets)
- [Network](#network)
- [Monitoring](#monitoring)
- [Shared App Service plan](#shared-app-service-plan)
- [What the composition does not create](#what-the-composition-does-not-create)

## At a glance

One site, and the way a request reaches WordPress. Dashed lines lead to or from parts that work only when you set them
up. The [repository README](../README.md#architecture) shows the same diagram. Change both together:
`scripts/check-doc-anchors.py` fails when they differ. The sections below give the detail.

```mermaid
%%{init: {"themeVariables": {"fontSize": "20px"}, "flowchart": {"nodeSpacing": 16, "rankSpacing": 30, "padding": 10, "wrappingWidth": 300, "subGraphTitleMargin": {"top": 4, "bottom": 10}}}}%%
flowchart TB
    people(["Visitors and administrators"])

    direct["No CDN (default)<br/>cdn_provider = direct<br/>admits any address"]
    cf["Cloudflare (optional)<br/>cdn_provider = cloudflare<br/>admits Cloudflare only"]
    afd["Azure Front Door (optional)<br/>cdn_provider = azure_front_door<br/>admits your profile only"]

    subgraph rg["Site resource group"]
        subgraph web["App Service plan (own or shared)"]
            direction LR
            app["Web app<br/>WordPress container"]
            slot["Staging slot<br/>S and P plans"]
            slot -->|"swap"| app
        end
        subgraph vnet["Virtual network"]
            direction LR
            subgraph snetapp["App subnet"]
                vi["Outbound traffic"]
            end
            subgraph snetdb["Database subnet"]
                mysql[("MySQL")]
            end
            snetapp -->|"TCP 3306"| snetdb
        end
        kv["Key Vault<br/>secrets"]
        st[("Storage<br/>account")]
        appi["Application<br/>Insights"]
        law["Log Analytics<br/>workspace"]
        dns["Private DNS zone"]
    end

    people -->|"HTTPS"| direct --> web
    people -.->|"HTTPS"| cf -.-> web
    people -.->|"HTTPS"| afd -.-> web
    web -->|"VNet integration"| vnet
    web -->|"managed identity"| kv
    web -->|"web app logs"| law
    web -.->|"telemetry<br/>(optional)"| appi
    web -.->|"backups<br/>(optional)"| st
    appi -->|"stored in"| law
    vnet ---|"name lookup"| dns

    classDef person fill:#57606a,stroke:#8c959f,color:#ffffff
    classDef entry fill:#8a4600,stroke:#d4872c,color:#ffffff
    classDef compute fill:#0a5a9c,stroke:#4493f8,color:#ffffff
    classDef data fill:#1a6b3c,stroke:#3fb950,color:#ffffff
    classDef support fill:#6639a6,stroke:#a371f7,color:#ffffff
    classDef optional stroke-dasharray:6 4
    classDef group fill:none,stroke:#8c959f
    class people person
    class direct,cf,afd entry
    class app,slot,vi compute
    class mysql,st,dns data
    class kv,law,appi support
    class cf,afd optional
    class rg,web,vnet,snetapp,snetdb group
```

What each part is for:

- **`cdn_provider`:** you choose one of the three ways in. `direct`, the default, admits every address. `cloudflare`
  admits only Cloudflare's addresses, which every Cloudflare account shares. The module creates the Cloudflare DNS records
  only if you also set `cloudflare.enabled = true`. `azure_front_door` admits only your own Front Door
  profile, which is created in the site resource group although it is drawn outside.
- **App Service plan:** the servers. The web app keeps uploads on its own `/home` storage. The staging slot is a second
  copy with its own address, for testing a change before you swap it into production. It uses the same network, database
  and vault as the web app, and it needs a Standard (S) or Premium (P) plan, as the default is.
- **Shared plan:** several sites can share one plan. The plan, the web apps and their slots are then in a shared resource
  group, and everything else stays in each site's own group.
- **Virtual network:** MySQL has no public address and accepts connections only from the app subnet. A third subnet, for
  private endpoints, is created but empty. The private DNS zone lets the web app find MySQL by name.
- **Key Vault:** holds the database password and the other secrets. The web app and the slot each have their own managed
  identity, which is an Azure login without a password.
- **Monitoring:** Log Analytics keeps the logs and metrics of the web app and the metrics of MySQL. Application Insights
  gets no request data until WordPress runs a plugin or code that sends it.
- **Storage:** a private container. Nothing is written to it until you turn on backups of the web app or set up an upload
  plugin. The slot is not backed up.

Not drawn: the web app and the slot each have a deployment endpoint (SCM or Kudu). It skips the CDN and is
[open to every address by default](security-model.md#scm-is-open-by-default).

More facts about the design:

- One call to `modules/wordpress-site` deploys one site, with at most one CDN.
- WordPress runs from the image `mcr.microsoft.com/appsvc/wordpress-debian-php`.
- `app_service.staging_slot_enabled = false` leaves out the slot.
- No module in this repository creates a private endpoint. MySQL uses a delegated subnet instead.
- Key Vault holds three secrets: the database password, the storage account key (unless
  `storage_key_secret_enabled = false`) and the Application Insights connection string. The web app reads them through
  Key Vault references. By default WordPress logs in to MySQL as `wpadmin` with that password. You can
  [replace the password with an identity](operations/optional-features.md#use-the-database-without-a-password).
- Key Vault and Storage deny public data-plane access by default. The app subnet reaches both through service endpoints.
- `app_service_backup_enabled` turns on the backup of the production app. The module makes the signed address (SAS) that the
  backup uses. [A later plan renews it](operations/optional-features.md#renew-the-access-in-time), and you must apply that plan.
- The module installs no plugin for uploads. If you install one that points media at the storage account, browsers must pass
  the storage firewall and have a signed address. The plugin Microsoft Azure Storage for WordPress writes addresses with no
  signature, so media does not load with it. See [Media](#media).
- `wordpress-site` creates Log Analytics and Application Insights itself. It never calls `modules/monitoring`.

Sources: `modules/wordpress-site/variables.tf:535-544` (`cdn_provider`), `modules/app-service/main.tf:24`,
`:242-245`, `:472-473`, `modules/database/main.tf:65-67`, `modules/wordpress-site/main.tf:372-396`, `:516-522`. For the
diagram also: `modules/wordpress-site/main.tf:162-181`, `:186-208`, `:230-231`, `:333-363`, `:455-506`, `:528-578`,
`:593-732`, `:764-829`, `:972-994`, `:1030-1064`; `modules/app-service/main.tf:178-215`, `:261-319`,
`:358-373`, `:487`; `modules/networking/main.tf:14-72`, `:137-183`; `modules/dns-zones/main.tf:7-27`;
`modules/shared-infrastructure/main.tf:43-66`.

## Container view

```mermaid
flowchart TB
    browser(["Browser"])

    subgraph edge["Edge: one of these, chosen by cdn_provider"]
        cf["Cloudflare proxy<br/>cdn_provider = cloudflare"]
        afd["Azure Front Door profile and WAF policy<br/>cdn_provider = azure_front_door"]
    end

    subgraph site["Site resources"]
        subgraph web["App Service"]
            plan["App Service plan<br/>the site's own, or a shared plan"]
            app["Linux web app<br/>WordPress container"]
            slot["Staging slot<br/>S* and P* SKUs, opt-out"]
        end
        mysql[("MySQL Flexible Server<br/>delegated subnet and private DNS zone")]
        kv["Key Vault"]
        st[("Storage account<br/>private blob container for media")]
        subgraph mon["Monitoring, created inline"]
            law[("Log Analytics workspace<br/>created, or one you pass in")]
            appi["Application Insights"]
            alerts["Alert rules<br/>when an alert route is set"]
            ag["Action group<br/>when alert_recipients is set"]
        end
    end

    browser -->|"HTTPS"| cf
    browser -->|"HTTPS"| afd
    browser -.->|"HTTPS, cdn_provider = direct"| app
    cf -->|"to the origin"| app
    afd -->|"HTTPS to the origin"| app
    browser -.->|"media, only with a Blob offload plugin you install"| st
    plan --- app
    app --- slot
    app -->|"MySQL over the virtual network"| mysql
    app -->|"Key Vault references"| kv
    app -.->|"backups or plugin uploads, when set up"| st
    slot -->|"same database settings"| mysql
    slot -->|"own identity"| kv
    appi --> law
    app -.->|"diagnostic setting"| law
    mysql -.->|"diagnostic setting"| law
    alerts --> ag
```

The slot's "same database settings" edge holds until the passwordless database path reaches stage 2. From
stage 2 the production app logs in with its Entra identity and the settings that stage sets, while the slot keeps its
password settings; stage 3 removes `DATABASE_PASSWORD` from the app only. See the composition README's
[Passwordless database access (managed identity)](../modules/wordpress-site/README.md#passwordless-database-access-managed-identity).

What each part is:

| Part | Created by | Notes |
| --- | --- | --- |
| Cloudflare proxy | `modules/cloudflare`, only when `cdn_provider = "cloudflare"` and `cloudflare.enabled = true` | Reads an existing zone. It does not create one. |
| Front Door | `modules/front-door`, only when `cdn_provider = "azure_front_door"` and `front_door.enabled` is true (the default) | Premium SKU by default. |
| App Service plan | `modules/app-service`, unless you pass `plan_id` or `use_shared_plan = true` | Its own plan gets an autoscale setting of 1 to 5 instances. |
| Linux web app | `modules/app-service` | System-assigned managed identity. Outbound virtual network integration. |
| Staging slot | `modules/app-service`, on S\* and P\* SKUs unless `app_service.staging_slot_enabled = false` | Its own managed identity. The same database and storage settings as the web app, until passwordless stage 2: from then the app logs in with its Entra identity while the slot keeps its password settings. |
| MySQL Flexible Server | `modules/database` | One `wordpress` database. Administrator login `wpadmin`. |
| Key Vault | `modules/key-vault` | Access policies, not Azure RBAC. |
| Storage account | `modules/storage` | StorageV2 with a private `wp-uploads` container by default. |
| Scheduled App Service backup | `modules/app-service`, only when `app_service_backup_enabled = true` | Production app only, never the slot. Writes to a private container you declare in `storage.additional_containers`; the module signs the container SAS from the account key and re-issues it on the cadence `app_service_backup` sets. See [Backup & Recovery](../modules/wordpress-site/README.md#backup--recovery). |
| Log Analytics, Application Insights | `modules/wordpress-site` itself | The workspace is skipped when you pass `monitoring.log_analytics_workspace_id`. |
| Alert rules, action group | `modules/wordpress-site` itself | See [Monitoring](#monitoring). |

Everything lives in the site resource group `rg-PROJECT-SITE-SUFFIX`, where `SUFFIX` is `np` or `prod`, except in
one case. With
`use_shared_plan = true`, the web app and its slot live in the shared plan's resource group, because Azure needs a
web app and its plan in the same group.

Sources: `modules/wordpress-site/main.tf:81`, `:181`, `:187-188`, `:199`, `:230-233`, `:372-396`, `:405-452`, `:455-506`,
`:528-578`, `:593-692`, `:849-865`, `:972-994`, `:1030-1064`; `modules/app-service/main.tf:16`, `:178-191`,
`:194-229`, `:472-498`, `:592-596`, `:614-629`; `modules/database/main.tf:35-111`, `:211-217`;
`modules/key-vault/main.tf:29-68`; `modules/storage/main.tf:15-24`, `:95-99`; `modules/storage/variables.tf:110-114`;
`modules/front-door/main.tf:17-25`; `modules/cloudflare/main.tf:16-18`.

## Modules

The repository has these modules. They are versioned together.

| Module | Description |
|--------|-------------|
| [wordpress-site](../modules/wordpress-site/) | Complete WordPress deployment composition |
| [shared-infrastructure](../modules/shared-infrastructure/) | Shared App Service Plan for multi-site |
| [app-service](../modules/app-service/) | Azure App Service for WordPress |
| [database](../modules/database/) | Azure MySQL Flexible Server |
| [storage](../modules/storage/) | Storage account: private uploads container, backup target |
| [key-vault](../modules/key-vault/) | Azure Key Vault for secrets |
| [networking](../modules/networking/) | VNet and subnets |
| [dns-zones](../modules/dns-zones/) | Private DNS zones |
| [cloudflare](../modules/cloudflare/) | Cloudflare DNS and CDN |
| [front-door](../modules/front-door/) | Azure Front Door CDN + WAF |
| [monitoring](../modules/monitoring/) | Standalone Application Insights and alerts. `wordpress-site` does not call it |

### Module composition

- Your configuration calls `wordpress-site` once per site, and `shared-infrastructure` once if sites share a plan.
- `wordpress-site` calls `networking` and `dns-zones` (Layer 1), then `database`, `storage`, `key-vault` and
  `app-service` (Layer 2). It also calls `front-door` (with `cdn_provider = "azure_front_door"` and
  `front_door.enabled`, default true) or `cloudflare` (with `cdn_provider = "cloudflare"` and
  `cloudflare.enabled = true`; the default is false). Front Door and the Cloudflare DNS records wait for the web app.
- `wordpress-site` creates Log Analytics, Application Insights, diagnostic settings, alerts and the action group
  itself. `monitoring` is a standalone module that it does not call.

The order, and the reason for it, is in [Deployment order](#deployment-order).

Sources: `modules/wordpress-site/main.tf:333-334`, `:351-352`, `:405-406`, `:455-456`, `:528-529`, `:593-594` (the calls),
`:187` (`front_door.enabled`), `:199` (`cloudflare.enabled`), `:972-974` (`front_door`), `:1030-1032` (`cloudflare`).

## Deployment order

The composition deploys in two layers, with explicit `depends_on` between them. Application Insights sits between
the layers.

```mermaid
flowchart TB
    rg["Site resource group<br/>random_password.db"]

    subgraph l1["Layer 1: foundation"]
        net["module.networking<br/>virtual network, three subnets, two NSGs"]
        dns["module.dns_zones<br/>MySQL private DNS zone and VNet link"]
    end

    subgraph early["Early resources, parallel to Layer 1"]
        law["Log Analytics workspace<br/>skipped if you pass one in"]
        appi["Application Insights"]
        fdp["Front Door profile<br/>azure_front_door only"]
    end

    subgraph l2["Layer 2: application"]
        db["module.database"]
        st["module.storage"]
        kv["module.key_vault<br/>stores the secrets"]
        app["module.app_service<br/>web app, staging slot, plan"]
        pol["Key Vault access policies<br/>web app and slot identities"]
    end

    subgraph after["After the web app"]
        fd["Front Door origin and route<br/>azure_front_door only"]
        cfm["module.cloudflare DNS records<br/>cloudflare only"]
        wait["time_sleep 120 s<br/>cloudflare only"]
        bind["Custom hostname binding"]
    end

    rg --> net --> dns --> db
    rg --> law --> appi
    net --> st
    appi ==>|"connection string, secret appinsights-connection"| kv
    st -->|"account key, secret storage-key"| kv
    kv ==>|"versionless secret URIs"| app
    db -->|"server FQDN"| app
    app -->|"principal IDs"| pol
    rg --> fdp
    fdp -->|"profile resource_guid"| app
    app -->|"default hostname"| fd
    fdp --> fd
    app --> cfm --> wait --> bind
    app --> bind
```

**Why Application Insights comes first** (the bold arrows). The web app's `APPLICATIONINSIGHTS_CONNECTION_STRING`
setting is a Key Vault reference to the `appinsights-connection` secret. So the order is fixed:

1. Application Insights is created, and its connection string exists.
2. `module.key_vault` stores that connection string as a secret. It depends on `azurerm_application_insights.main`.
3. `module.app_service` gets the secret's URI. It depends on `module.key_vault`.

The composition creates the workspace and Application Insights itself, early, and its comments describe this as
breaking a circular dependency. It never calls the standalone `modules/monitoring`, which bundles Application
Insights with diagnostic settings and alerts that take the web app's ID as an input. The workspace and
Application Insights depend only on the resource group, so Terraform creates them in parallel with Layer 1.

**Why the Key Vault access policies come last.** The web app's managed identity exists only once the web app does.
`module.key_vault` therefore receives an all-zero placeholder principal, which skips its own app policy. The
composition then grants `Get` and `List` to the web app identity, and on S\* and P\* SKUs to the slot identity,
after `module.app_service` completes.

Other ordering facts, left out of the diagram:

- The app, database, storage and Key Vault wait for `module.networking`. The password from `random_password.db` goes to both
  `module.database` and `module.key_vault`.
- Diagnostic settings and alerts follow the resource they watch. Availability tests wait for the hostname binding
  and, with Front Door, for `module.front_door`.
- `module.cloudflare` has no `depends_on`. Its DNS records wait for the web app through the default host name and
  domain verification ID they receive. Its zone lookup and rules do not wait.
- `module.front_door` has no module-wide `depends_on`. Its profile output depends only on the profile, so the app
  and slot receive the profile GUID before their restriction lists are written. The origin waits for the app hostname.
- The hostname binding always waits for the web app. With Cloudflare it also waits for the DNS records and the
  120-second wait.
- The 120-second wait gives the `asuid` TXT record time to propagate before the hostname binding is created. It
  exists only with Cloudflare and a custom domain that is not an `azurewebsites.net` name.
- The management lock depends only on the resource group. A `CanNotDelete` lock makes Azure refuse every resource
  delete in the group, so remove it in an earlier apply before any change that replaces or removes a resource. It does not
  protect data inside a resource, such as a Key Vault secret. See [Resource locks](../modules/wordpress-site/README.md#resource-locks).
- With `app_service_backup_enabled = true`, the web app's backup block takes a container SAS that the module reads
  from the storage account at plan time. The plan that turns the backup on, and each plan that rotates the SAS, defers
  that read to apply, so the app's `storage_account_url` is known after apply that once; it is an in-place update, not
  a replacement. See
  [The SAS: source, rotation and trade-off](../modules/wordpress-site/README.md#the-sas-source-rotation-and-trade-off).

Sources: `modules/wordpress-site/main.tf:1-12`, `:230-325`, `:333-363`, `:372-396`, `:405-452`, `:455-506`,
`:516-522`, `:528-578` (placeholder `:544`, `depends_on` `:573-577`), `:593-692` (`depends_on` `:686-691`),
`:695-751`, `:764-829`, `:972-994`, `:1030-1064`, `:1075-1120`, `:1154-1167`;
`modules/wordpress-site/monitoring.tf:117`; `modules/app-service/main.tf:82`; `modules/key-vault/main.tf:72-84`;
`modules/monitoring/main.tf:43-56`, `:59-61`; `modules/monitoring/variables.tf:63-66`; `modules/wordpress-site/main.tf:365-369`, `:377`,
`:389`, `:1098`, `:1107-1111`; site module README, [Resource locks](../modules/wordpress-site/README.md#resource-locks).

## Request flow: Cloudflare

With `cdn_provider = "cloudflare"`, `cloudflare.enabled = true` and `cloudflare.proxied = true` (the default), the
composition creates a proxied CNAME for the site that points at the web app's default host name.

```mermaid
sequenceDiagram
    autonumber
    participant B as Browser
    participant CF as Cloudflare edge
    participant App as Web app
    participant DB as MySQL Flexible Server
    participant Blob as Blob endpoint

    Note over B,App: DNS - a proxied CNAME for the site points at the web app's default host name
    B->>CF: HTTPS request for the custom domain
    CF->>CF: Page rules (on by default), cache rules and WAF rulesets (opt-in)
    alt Served from the Cloudflare cache
        CF-->>B: Cached response
    else Forwarded to the origin
        CF->>App: Request to the web app, protocol set by the zone SSL/TLS mode
        App->>App: Access restrictions allow Cloudflare ranges and 168.63.129.16, deny the rest
        App->>DB: SQL over the virtual network
        DB-->>App: Rows
        App-->>CF: Response
        CF-->>B: Response
    end
    opt Only with a Blob offload plugin that you install
        B->>Blob: GET each media file directly, not through Cloudflare
        Blob-->>B: Media file, or an error - see the Media section
    end
```

What the code sets up for this flow:

- **DNS.** A `CNAME` for the subdomain (or `@` for the apex) points at the web app's default host name, proxied when
  `cloudflare.proxied` is true (the default). An apex site also gets a `www` CNAME. A TXT record `asuid.SUBDOMAIN`
  (or `asuid` for the apex) holds the web app's domain verification ID.
- **Hostname binding.** Unless `custom_hostname_binding_enabled = false`, the composition binds the custom domain to
  the web app after the 120-second wait. It binds no certificate: `ssl_state` and `thumbprint` are ignored.
- **Origin lock-down.** The web app and the slot allow Cloudflare's IPv4 and IPv6 ranges and `168.63.129.16/32`, and
  deny everything else. The composition reads the ranges live from `data.cloudflare_ip_ranges` on every run. The
  app-service module falls back to a built-in list only when it is called without them. These ranges are
  Cloudflare's shared egress pool, used by every Cloudflare account, so the rules admit Cloudflare, not your zone. A
  request sent through another Cloudflare account reaches the web app and the slot without passing your zone's WAF,
  rate-limit or page rules. One example is a Worker's `fetch()` to the app's `*.azurewebsites.net` name. By default
  the module adds no header check; `app_service.cdn_origin_header_name` with `cdn_origin_header_values` opts into
  one (`modules/app-service/main.tf:276-281`); see
  [Binding the origin to one CDN account](security-model.md#binding-the-origin-to-one-cdn-account).
- **Origin protocol.** Cloudflare connects to the origin over HTTP or HTTPS, as the zone's SSL/TLS mode says. The
  module sets that mode only when `enable_zone_setting_overrides` is true (off by default), and the three page
  rules set `ssl = "strict"` for their own paths. The web app has `https_only = true`. Which mode an unmanaged zone
  uses, and whether strict mode validates against the web app with no custom-domain certificate bound, is UNKNOWN.
- **Edge rules.** Three page rules are on by default: bypass the cache for `wp-admin` and `wp-login.php`, and cache
  `wp-content`. Cache rules (`enable_cache_rules`), WAF rulesets (`enable_waf`, which needs the Business plan or
  higher and, until the rate-limit rules add the mandatory `cf.colo.id` characteristic, cannot be relied on on any
  plan; see [Security model](security-model.md#waf-rules-beyond-what-the-cdn-plan-provides)) and zone setting
  overrides are off by default.
- **`cloudflare.proxied = false` makes the site unreachable.** The CNAME becomes DNS-only, so browsers go straight
  to the web app. The web app's restrictions depend only on `cdn_provider`, so it still admits only Cloudflare's
  ranges and denies them.
- **`cloudflare.enabled` defaults to `false`.** With `cdn_provider = "cloudflare"` but `enabled = false`, the
  origin lock-down and the storage allow-list still apply, but no DNS record, wait or Cloudflare rule is created.
  The hostname binding is still created, unless `custom_hostname_binding_enabled = false`, so you must create the
  DNS records yourself.

Sources: `modules/wordpress-site/main.tf:54-56`, `:198-208`, `:658-662`, `:1030-1064`, `:1075-1120`;
`modules/wordpress-site/variables.tf:547-561`; `modules/cloudflare/main.tf:37-40`, `:48-87`, `:111-126`,
`:134-140`; `modules/cloudflare/variables.tf:62-66`; `modules/cloudflare/page-rules.tf:17-86` (`ssl` `:30`, `:57`, `:79`), `:97`; `modules/cloudflare/waf.tf` (`wordpress_rate_limit`, `wordpress_security`);
`modules/wordpress-site/main.tf:206`; `modules/app-service/main.tf:32-65`, `:204`, `:261-302`, `:319`, `:515-554`, `:570`.

## Request flow: Azure Front Door

With `cdn_provider = "azure_front_door"` (and `front_door.enabled`, which defaults to `true`), the composition
creates the Front Door profile before the web app. Its `resource_guid` is passed to the app-service module, where
one resource owns each origin access-restriction list: the production app and its staging slot each include the
same profile ID check from creation. Only the Front Door origin needs the app's hostname; the profile does not.

```mermaid
sequenceDiagram
    autonumber
    participant TF as Terraform apply
    participant App as Web app
    participant AFD as Front Door profile
    participant B as Browser
    participant Blob as Blob endpoint

    Note over TF,AFD: At deploy time
    TF->>AFD: Create the profile
    AFD-->>TF: Profile resource_guid, the Front Door ID
    TF->>App: Create app and optional slot with the profile GUID in their restriction lists
    Note right of App: Allow health probe, allow AzureFrontDoor.Backend with matching X-Azure-FDID, default Deny
    TF->>AFD: Configure the origin using the app hostname, then its route
    Note over B,App: At request time
    B->>AFD: HTTPS request for the custom domain
    AFD->>AFD: WAF policy - Prevention in production, Detection in nonprod
    alt Served from the Front Door cache
        AFD-->>B: Cached response
    else Forwarded to the origin
        AFD->>App: HTTPS, Host set to the web app's default host name, X-Azure-FDID header added
        App->>App: Allow only the service tag with the matching X-Azure-FDID
        App-->>AFD: Response
        AFD-->>B: Response
    end
    opt Only with a Blob offload plugin that you install
        B->>Blob: GET each media file directly, not through Front Door
    end
```

What the code sets up for this flow:

- **Profile and origin.** The origin is the web app's default host name, and the origin host header is the same
  name. The route forwards HTTPS only, redirects HTTP to HTTPS, and serves the custom domain with a Front Door
  managed certificate (minimum TLS 1.2).
- **The value passed is the profile's `resource_guid`,** which Microsoft calls the Front Door ID. It is not the
  ARM profile ID. Front Door adds it to every origin request as `X-Azure-FDID`. Microsoft recommends checking it,
  because other Azure customers' Front Door profiles use the same `AzureFrontDoor.Backend` addresses.
- **Each azurerm resource owns its complete list.** The app and slot both allow `168.63.129.16/32` at priority 10
  (`AllowAzureHealthProbe`) and `AzureFrontDoor.Backend` with the profile GUID at priority 100 (`AllowFrontDoor`),
  with default action `Deny`. No second resource patches either list, and no restriction attributes are ignored.
  After the upgrade and apply, a subsequent plan should show no restriction changes unless an input or remote
  configuration changed. See the [ownership upgrade notes](upgrading/front-door-origin-restrictions.md) for what an
  existing deployment's first plan shows.
- **The staging slot gets the same Front Door ID check.** This applies whenever the slot exists, including shared
  Standard and Premium plans; Basic plans and an explicit slot opt-out still create no slot.
- **`front_door.enabled = false`** with `cdn_provider = "azure_front_door"` is rejected before changing the app:
  Front Door mode requires a non-empty profile GUID. Select a CDN mode matching the intended deployment instead.
- **WAF.** The policy uses Microsoft's Default Rule Set 2.1 and Bot Manager 1.1, with WordPress cookie exclusions.
  Rules 942230 and 941320 are set to log only. The mode is `Prevention` in production and `Detection` in nonprod
  unless you set `front_door.waf_mode`.
- **Caching rules are attached to the route from v4.3.2.** The module creates a rule set with four rules: no cache
  for `wp-admin/` and `wp-login.php`, separate cache overrides for static assets and fonts, and an override for
  `wp-content/uploads/`. The upload and static rules retain query strings in their cache keys, and
  the route lists it in `cdn_frontdoor_rule_set_ids`. Microsoft applies a rule set only to the routes it is
  associated with. Through v4.3.1 the route did not list it, so none of the rules acted on requests, and the admin rule sat at
  order 0, which Azure treats as a global rule that applies to every request (#138); it is order 1 from v4.3.2.
  Taking v4.3.2 plans in-place updates of the route and of the original three rules' orders. v4.3.2 also
  made the upload rule keep query strings in its cache key, and v4.3.5 split the fonts into a fourth rule (#171; see
  [Caching Rules](../modules/front-door/README.md#caching-rules)). The route also has its own `cache` block, which includes query
  strings in the cache key and turns compression on, and applies where no rule matches.
- **DNS is yours to create.** `module.cloudflare` runs only when `cdn_provider = "cloudflare"`, so this mode creates
  no DNS records. Use the outputs `front_door_endpoint_hostname` (the CNAME target) and
  `custom_domain_validation_token` (the `_dnsauth` TXT value).
- **The App Service hostname binding is still created** whenever the custom domain is not an `azurewebsites.net`
  name and `custom_hostname_binding_enabled` is `true` (the default). Azure validates that binding against DNS for
  the custom domain. The `custom_domain_verification_id` output is the web app's domain verification ID. Both
  examples in this repository use `cloudflare`, so whether this mode applies cleanly on a first deploy is UNKNOWN.

Sources: `modules/wordpress-site/main.tf:186-192`, `:649-656`, `:971-994`, `:1030-1032`, `:1093-1120`;
`modules/wordpress-site/outputs.tf:168-186`; `modules/front-door/main.tf:17-210`, `:220-342` (route `:85-113`);
`modules/front-door/outputs.tf:14-17`; `modules/wordpress-site/variables.tf:522-532`;
`modules/app-service/main.tf:32`, `:261-266`, `:305-319`, `:402-407`, `:515-520`, `:556-570`, `:603-610`;
`examples/basic-site/main.tf:112`; `examples/multi-site/main.tf:110`. Microsoft:
[Secure traffic to origins](https://learn.microsoft.com/azure/frontdoor/origin-security),
[What is a rule set?](https://learn.microsoft.com/azure/frontdoor/front-door-rules-engine).

## Request flow: direct

`cdn_provider = "direct"` is the default. Browsers reach the web app without a CDN.

- The main site and the slot allow all traffic (`ip_restriction_default_action = "Allow"`). The
  `168.63.129.16/32` allow rule is still declared.
- With a custom domain that is not an `azurewebsites.net` name, the composition creates the hostname binding in the
  same apply, and Azure checks domain ownership then. Create the CNAME (or the `asuid` TXT record) before the first
  apply, or start with `custom_hostname_binding_enabled = false`; see
  [Prepare DNS](deployment-guide.md#step-6-prepare-dns). The module binds no certificate;
  bind one yourself.
- Media comes from the web app's `/home` storage, like every other response. Only a Blob offload plugin you install
  makes browsers fetch it from the blob endpoint instead. See [Media](#media).

Sources: `modules/wordpress-site/variables.tf:535-544`; `modules/wordpress-site/main.tf:1093-1120`;
`modules/app-service/main.tf:261-266`, `:319`, `:570`.

## Media

Media goes to Blob Storage only after you install a Blob offload plugin yourself, for example Microsoft Azure Storage
for WordPress, and turn on its "Use Microsoft Azure Storage for default upload" option
(`MICROSOFT_AZURE_USE_FOR_DEFAULT_UPLOAD`, which defaults to `false`). This module installs no plugin and sets no
such option. Until then, WordPress writes uploads to `wp-content/uploads` on the web app's
persistent App Service storage (`WEBSITES_ENABLE_APP_SERVICE_STORAGE = "true"`, `modules/app-service/main.tf:85`).
The storage account's blob versioning and soft delete do not cover files stored there. The web app has no
`storage_account` block, so there is no Azure Files mount either way.

With such a plugin installed and set as the default upload target:

1. **Configuration.** When `app_service_storage_plugin_app_settings_enabled` is `true` (the default), the web app
   and the slot get `MICROSOFT_AZURE_ACCOUNT_NAME`, `MICROSOFT_AZURE_CONTAINER` and `MICROSOFT_AZURE_ACCOUNT_KEY`.
   The key is a Key Vault reference to the `storage-key` secret. The settings are optional: they exist so you can
   configure such a plugin (Microsoft Azure Storage for WordPress reads them as `wp-config.php` constants). The
   container image does not read them, and this module installs no plugin. With the settings off,
   `storage_key_secret_enabled = false` also stops writing the `storage-key` secret (`modules/wordpress-site/main.tf:516-522`);
   see [Retiring the `storage-key` secret](reference/secrets.md#retiring-the-storage-key-secret).
2. **Uploads.** The web app writes to the account through the App Service subnet, which carries the
   `Microsoft.Storage` service endpoint and is always on the account's allow-list.
3. **Reads.** The plugin rewrites media URLs to the account's own blob endpoint,
   `https://ACCOUNT.blob.core.windows.net/...`. Browsers therefore fetch media directly from Azure, not through
   Cloudflare or Front Door.
4. **The firewall is one gate.** `storage_network_rules_default_action` defaults to `Deny`, which returns 403 to those
   browsers. `Allow` removes that gate, but it is not enough on its own. The account disallows anonymous blob access
   (`allow_nested_items_to_be_public = false`, `modules/storage/main.tf:28`, not an input), and the uploads container
   is `private` (`container_access_type = "private"`, `modules/storage/main.tf:98`, also not an input). Microsoft
   documents that Azure then rejects every anonymous read, whatever the container's access level
   ([Microsoft](https://learn.microsoft.com/azure/storage/blobs/anonymous-read-access-prevent)). A browser can read a
   blob from the endpoint only with a SAS token in the URL. A CDN custom domain in front of the blob endpoint does
   not help unless the CDN itself authenticates to the account, for example with Front Door's managed-identity origin
   authentication ([Microsoft](https://learn.microsoft.com/azure/frontdoor/origin-authentication-with-managed-identities)).
   Otherwise its origin requests are anonymous too, so allow-listing its egress ranges is not enough. This module
   creates no such CDN.

With `cdn_provider = "cloudflare"`, Cloudflare's live IPv4 ranges are added to the account's allow-list. That
covers Cloudflare origin pulls only if you put the blob endpoint behind a Cloudflare custom domain, which this
module does not create. Those pulls are anonymous, so the account rejects them as well (item 4). Cloudflare's IPv6
ranges are left out, because Azure Storage IP rules accept IPv4 only.

**If you install the Microsoft Azure Storage for WordPress plugin, media from the blob endpoint does not load with
it.** The account
hard-codes `allow_nested_items_to_be_public = false` (`modules/storage/main.tf:28`) and the uploads container is
`private` (`modules/storage/main.tf:98`). Azure rejects every anonymous read on such an account. That plugin
(version 4.5.2) writes plain URLs, the CNAME or `https://ACCOUNT.blob.core.windows.net/CONTAINER` followed by the
file path, with no SAS token, and its settings page says a private container "cannot be used"
(the warning is at `windows-azure-storage-settings.php:577`; the attachment URL is returned from stored metadata,
unsigned, at `windows-azure-storage.php:410`; both at tag 4.5.2, source at
`plugins.svn.wordpress.org/windows-azure-storage/tags/4.5.2/`). No input of this module
changes either side. **UNKNOWN:** whether another storage plugin serves SAS-signed media URLs. Check it before you
go live.

Sources: `modules/app-service/main.tf:85`, `:124-132`, `:375-377`;
`modules/wordpress-site/variables.tf:276-285`, `:372-377`; `modules/wordpress-site/main.tf:491-500`;
`modules/storage/main.tf:26-43`, `:95-99`; `docs/upgrading/v1-to-v2.md` (step 2); `modules/storage/README.md:76-120`;
plugin source: `plugins.svn.wordpress.org/windows-azure-storage/tags/4.5.2/`.

## Secrets

```mermaid
sequenceDiagram
    autonumber
    participant TF as Terraform
    participant DB as MySQL Flexible Server
    participant KV as Key Vault
    participant App as Web app and staging slot

    TF->>TF: random_password.db generates a 32-character password
    TF->>DB: Create the server with that administrator password, login wpadmin
    TF->>KV: Create the vault and an access policy for the deploying principal
    Note over TF,KV: Steps 2 and 3 do not depend on each other and can run in parallel
    TF->>KV: Write db-password, storage-key, appinsights-connection and any extra_secrets
    TF->>App: Create the web app and slot, each with a system-assigned managed identity
    Note right of App: DATABASE_PASSWORD = @Microsoft.KeyVault(SecretUri=versionless URI of db-password)
    TF->>KV: Access policies with Get and List for the web app identity and the slot identity
    App->>KV: Resolve each reference as its own identity, through the VNet integration while the vault denies public traffic
    KV-->>App: Secret values, exposed to WordPress as app settings
    App->>DB: Connect as wpadmin with DATABASE_PASSWORD (the default, see the passwordless path below)
```

How it fits together:

- **One password, two consumers.** The same `random_password.db` result sets the MySQL administrator password and
  the `db-password` secret.
- **Module-owned secrets win.** The composition merges `extra_secrets` first and its own three secrets last, so a
  consumer entry cannot overwrite `db-password`, `storage-key` or `appinsights-connection`. With
  `storage_key_secret_enabled = false`, `storage-key` is filtered out of the module's map, so a consumer entry of that
  name is then written as given.
- **References are versionless.** Every reference uses the secret's versionless URI. Microsoft documents that App
  Service then uses the latest version and picks up a new one within 24 hours, or at once on a configuration change.
- **The database ignores later password changes.** The server has `ignore_changes = [administrator_password]`. A
  new value in the `db-password` secret does not change the password MySQL accepts.
- **Passwordless database access is opt-in and staged.** With the four `mysql_entra_stage_*` flags turned on one
  apply at a time, the production app gets a user-assigned identity and the MySQL server a Microsoft Entra
  administrator (stage 1), logs in with a token as `mysql_entra_app_database_user` (stage 2), loses its
  `DATABASE_PASSWORD` setting while the `db-password` secret is still written (stage 3), and the server stops
  accepting password logins (stage 4). The staging slot keeps its password settings throughout, so stage 4 needs
  `app_service.staging_slot_enabled = false`. Key Vault references keep resolving with the system-assigned identity.
  The module creates no identity and no MySQL user. See
  [Passwordless database access (managed identity)](../modules/wordpress-site/README.md#passwordless-database-access-managed-identity).
- **The deploying principal** gets `Get`, `List`, `Set`, `Delete`, `Purge` and `Recover` on secrets. Its object ID
  comes from `deployer_object_id`, or from `data.azurerm_client_config` read outside the Key Vault module.
- **Network path.** The vault's `network_acls` default to `Deny`, with `bypass = "AzureServices"` and the App
  Service subnet on the allow-list. The web app routes all outbound traffic into the virtual network. Microsoft
  documents that App Service first tries the public route for Key Vault references, then the virtual network
  integration when the vault blocks public traffic. The vault's audit log may therefore show one 403 from the
  web app's public outbound IP, followed by a success from its private IP.
- **Terraform needs a network path too.** Terraform writes the secrets through the vault's data plane, from outside
  the virtual network. Allow the deploying address with `key_vault_network_acls_ip_rules`, or set
  `key_vault_public_network_access_enabled = true`.
- **Extra secrets as settings.** `extra_secret_app_settings` turns secret names into Key Vault references inside
  the module, and applies them to both the web app and the slot.

Sources: `modules/wordpress-site/main.tf:68-77`, `:321-325`, `:442-443`, `:516-522`, `:528-578`, `:584-587`,
`:621-633`, `:695-751`; `modules/wordpress-site/variables.tf:231-247`, `:1027-1041`;
`modules/database/main.tf:40-41`, `:89-110`; `modules/key-vault/main.tf:29-123` (`network_acls` `:54-59`, policies
`:72-101`, secrets `:105-123`); `modules/key-vault/outputs.tf:24-27`; `modules/app-service/main.tf:70-83`,
`:124-130`, `:226-229`, `:239`, `:348`, `:496-498`, `:592-596`. Microsoft:
[Use Key Vault references as app settings](https://learn.microsoft.com/azure/app-service/app-service-key-vault-references),
[Virtual network integration routes](https://learn.microsoft.com/azure/app-service/overview-vnet-integration#routes).

## Network

```mermaid
flowchart TB
    internet(["Internet<br/>browsers, CDN edges, operators"])

    subgraph appsvc["Web app and slot: public endpoints"]
        main["Main site<br/>access restrictions set by cdn_provider"]
        scm["SCM / Kudu endpoint<br/>its own rules, default action Allow"]
    end

    subgraph vnet["Virtual network, default 10.0.0.0/16"]
        subgraph snetapp["snet-app, default 10.0.0.0/24"]
            vi["Outbound VNet integration, route all traffic<br/>delegated to Microsoft.Web/serverFarms<br/>service endpoints: Microsoft.Storage, Microsoft.KeyVault"]
        end
        subgraph snetdb["snet-db, default 10.0.1.0/24"]
            mysql[("MySQL Flexible Server<br/>delegated to Microsoft.DBforMySQL/flexibleServers")]
        end
        subgraph snetpe["snet-pe, default 10.0.2.0/24"]
            unused["Nothing is deployed here"]
        end
    end

    zone["Private DNS zone<br/>privatelink.mysql.database.azure.com<br/>linked to the virtual network"]
    kv["Key Vault<br/>default Deny, snet-app allowed"]
    st["Storage account<br/>default Deny, snet-app allowed"]

    internet -->|"HTTPS"| main
    internet -->|"HTTPS"| scm
    main -->|"outbound calls"| vi
    vi -->|"TCP 3306, NSG allows snet-app only"| mysql
    vi -.->|"name lookup through Azure DNS"| zone
    zone -.->|"resolves the server FQDN"| mysql
    vi -->|"service endpoint"| kv
    vi -->|"service endpoint"| st
```

**Subnets.**

| Subnet | Default CIDR | Delegation | Service endpoints | NSG | Used by |
| --- | --- | --- | --- | --- | --- |
| `snet-app-SITE` | `10.0.0.0/24` | `Microsoft.Web/serverFarms` | `Microsoft.Storage`, `Microsoft.KeyVault` | `nsg-app-...` | Web app and slot (outbound) |
| `snet-db-SITE` | `10.0.1.0/24` | `Microsoft.DBforMySQL/flexibleServers` | none | `nsg-db-...` | MySQL Flexible Server |
| `snet-pe-SITE` | `10.0.2.0/24` | none | none | none | Nothing. Private endpoint network policies are disabled, but no module creates a private endpoint. |

Change the ranges through `networking = { vnet_address_space, app_subnet_cidr, db_subnet_cidr,
private_endpoint_subnet_cidr }`.

**MySQL is on a delegated subnet, not behind a private endpoint.** The server sets `delegated_subnet_id` and
`private_dns_zone_id`. Microsoft calls this private access (virtual network integration). A server deployed this way
cannot have a public endpoint. The web app finds it by its FQDN (`DATABASE_HOST`), through the private DNS zone
linked to the virtual network. The web app sets `WEBSITE_DNS_SERVER = 168.63.129.16`, Azure's DNS.

**MySQL does not require TLS by default.** The module sets the server parameter `require_secure_transport = OFF`
unless `mysql_require_secure_transport = true`, which sets `ON` and refuses any client that does not use TLS. Its
comment says the traffic is confined to the VNet and the Microsoft WordPress container does not verify the server
certificate. See the README's [TLS](../modules/wordpress-site/README.md#tls).

**Inbound filtering is the access restrictions, not the NSG.** The NSG on `snet-app` has inbound rules (allow 443
from `AzureFrontDoor.Backend` and `AppServiceManagement`, deny the rest). Microsoft documents that inbound NSG rules
on an integration subnet do not apply to the app, because virtual network integration is outbound only. What filters
inbound requests is the web app's access restriction list:

| `cdn_provider` | Main site allows | Default action |
| --- | --- | --- |
| `cloudflare` | `168.63.129.16/32`, Cloudflare IPv4 and IPv6 ranges (any Cloudflare account) | Deny |
| `azure_front_door` | `168.63.129.16/32`, `AzureFrontDoor.Backend` with the profile's `X-Azure-FDID` (app and slot) | Deny |
| `direct` | `168.63.129.16/32` | Allow |

**The SCM (Kudu) endpoint is a separate gate.** The web app and the slot each have one. Their rules come from
`app_service_scm_ip_restrictions`, which is empty by default, and the default action is `Allow`. The network gate
and Kudu's authentication are independent, and both must pass. To restrict it, read
[Close the SCM site](upgrading/v3-to-v4.md#close-the-scm-site) in the v3-to-v4 upgrade guide
first: a
`Deny` without an allow rule for your address also cuts off the Kudu SSH console.

**Outbound.** `vnet_route_all_enabled = true` sends all of the app's outbound traffic into the virtual network.
The module creates no NAT gateway or route table. With `app_service_backup_enabled = true`, the app's
`virtual_network_backup_restore_enabled` is set (`modules/app-service/main.tf:221`), so the backup reaches the storage
account over the VNet integration and the account can keep `Deny`; see
[Backup & Recovery](../modules/wordpress-site/README.md#backup--recovery).

Sources: `modules/networking/main.tf:14-183` (app subnet `:27-52`, db subnet `:56-72`, PE subnet `:76-84`,
NSGs `:87-171`); `modules/dns-zones/main.tf:7-27`; `modules/database/main.tf:65-67`, `:118-123`;
`modules/wordpress-site/main.tf:218-223`, `:333-348`, `:491-500`, `:558-563`, `:667-671`;
`modules/wordpress-site/variables.tf:322-358`, `:1007-1016`; `modules/app-service/main.tf:89`, `:215`, `:239`,
`:261-344`, `:572-588`; v3-to-v4 upgrade guide,
[Close the SCM site](upgrading/v3-to-v4.md#close-the-scm-site); app-service module README,
[SCM/Kudu Network Posture](../modules/app-service/README.md#scmkudu-network-posture). Microsoft:
[Integrate your app with an Azure virtual network](https://learn.microsoft.com/azure/app-service/overview-vnet-integration),
[Private network access for Azure Database for MySQL](https://learn.microsoft.com/azure/mysql/flexible-server/concepts-networking-vnet).

## Monitoring

The composition creates its own Log Analytics workspace (unless you pass `monitoring.log_analytics_workspace_id`)
and a workspace-based Application Insights component. It sets retention to 90 days in production and 30 in
nonprod, unless you set `monitoring.retention_days`, on the workspace it creates. It passes the same value to the
component's own `retention_in_days`. Microsoft documents that retention for workspace-based Application Insights is
set on the Log Analytics workspace. So when you pass your own workspace, set its retention yourself. Whether the
component's own setting then has any effect is UNKNOWN.

```mermaid
flowchart TB
    subgraph diag["Diagnostic settings"]
        always["Web app and MySQL server, always<br/>Front Door profile, when used"]
        optin["Key Vault, blob service, staging slot<br/>opt-in"]
    end

    subgraph telemetry["Telemetry stores"]
        law[("Log Analytics workspace")]
        appi["Application Insights<br/>workspace-based"]
    end

    tests["Standard availability tests<br/>availability_tests, opt-in"]

    subgraph rules["Alert rules"]
        base["Baseline metric alerts<br/>web app Http5xx and HttpResponseTime, plan CpuPercentage"]
        mysqlA["MySQL metric alerts<br/>alerts.mysql, opt-in"]
        rate["5xx-rate log search alert<br/>alerts.http_5xx_rate, opt-in"]
        hc["Web app HealthCheckStatus alert<br/>alerts.health_check, opt-in"]
        rh["Resource Health activity log alert<br/>alerts.resource_health, opt-in"]
        avail["Availability alert<br/>one per test"]
    end

    ag["Site action group<br/>email, when alert_recipients is set"]
    extra["Your action groups<br/>extra_action_group_ids"]

    always --> law
    optin -.->|"default destination"| law
    appi --> law
    tests -->|"results"| appi
    law -->|"AppServiceHTTPLogs query"| rate
    appi --> avail
    rules -->|"every alert"| ag
    rules -->|"every alert"| extra
```

**Diagnostic settings.**

| Target | When | Logs | Metrics |
| --- | --- | --- | --- |
| Web app | Always | `AppServiceHTTPLogs`, `AppServiceConsoleLogs`, `AppServiceAppLogs`, `AppServicePlatformLogs`; `AppServiceIPSecAuditLogs` and `AppServiceAuditLogs` each when its input is true | `AllMetrics` |
| MySQL server | Always | `MySqlSlowLogs`, `MySqlAuditLogs` | `AllMetrics` |
| Front Door profile | `cdn_provider = "azure_front_door"` and `front_door.enabled` | `FrontDoorAccessLog`, `FrontDoorHealthProbeLog`, `FrontDoorWebApplicationFirewallLog` | `AllMetrics` |
| Key Vault | `key_vault_diagnostic_settings` is set | `AuditEvent` by default | `AllMetrics` by default |
| Blob service | `storage_blob_diagnostic_settings` is set | `StorageRead`, `StorageWrite`, `StorageDelete` by default | `Transaction` by default |
| Staging slot | `staging_slot_diagnostic_settings` is set and the slot exists (an S\* or P\* SKU with `app_service.staging_slot_enabled` true) | The four App Service categories by default, plus `AppServiceAuditLogs` when `app_service_audit_logs_enabled` is true | `AllMetrics` by default |

The three opt-in targets send to the site workspace unless an entry names another destination: a workspace, a
storage account, an event hub or a partner solution. `MySqlSlowLogs` carries rows only when
`database.slow_query_log_enabled = true`, and `MySqlAuditLogs` only when `mysql_audit_log_enabled = true`.

**Alert routing.** Every alert notifies the site action group and every entry in `extra_action_group_ids`. The site
action group exists only when `alert_recipients` is non-empty, and has one email receiver per address.

- The three baseline alerts exist whenever a route exists: `alert_recipients` or `extra_action_group_ids`.
- The opt-in families, and the availability alerts, fail the plan if you enable them with no route.
- The 5xx-rate alert queries `AppServiceHTTPLogs` in the workspace. It counts only the production app, and drops
  requests to the app's Kudu host, and requests to any `/AppServiceTunnel/` path.
- The Resource Health alert watches the web app, MySQL server, Key Vault and storage account, plus the plan when the
  site owns it.
- Availability tests are Standard tests. Classic URL ping tests are never created.

**Application telemetry.** The web app receives the Application Insights connection string as a Key Vault
reference. PHP on App Service has no automatic Application Insights instrumentation, so request telemetry arrives
only if WordPress runs an SDK. Azure also creates a "Failure Anomalies" rule next to the component, outside
Terraform; see
[Failure Anomalies](../modules/wordpress-site/README.md#failure-anomalies-platform-created).

For thresholds and examples, see [Alerting](../modules/wordpress-site/README.md#alerting) and
[Diagnostic settings](../modules/wordpress-site/README.md#diagnostic-settings) in the site module README.

Sources: `modules/wordpress-site/main.tf:211-215`, `:226`, `:243-250`, `:372-396`, `:759-829`, `:839-969`,
`:997-1023`; `modules/wordpress-site/monitoring.tf:20-37`, `:41`, `:44-146`, `:152-274`, `:282-344`, `:351-380`,
`:386-426`, `:433-658`; `modules/wordpress-site/variables.tf:570-706`; `modules/app-service/main.tf:82`;
site module README, [Failure Anomalies](../modules/wordpress-site/README.md#failure-anomalies-platform-created).
Microsoft:
[Set the data retention](https://learn.microsoft.com/azure/azure-monitor/app/create-workspace-resource#set-the-data-retention).

## Shared App Service plan

Several sites can share one plan. `modules/shared-infrastructure` creates a resource group and a Linux plan, plus
an autoscale setting when `enable_autoscale` is true and a lock when `lock` is set. Each site then sets:

```hcl
app_service = {
  plan_id         = module.shared.app_service_plan_id
  use_shared_plan = true
}
shared_resource_group_name = module.shared.resource_group_name
shared_plan_sku            = "B1"
```

What changes for that site:

- The web app and slot are created in the shared resource group. Everything else stays in the site resource group.
- The site creates no plan and no autoscale setting of its own.
- `shared_plan_sku`, with `app_service.staging_slot_enabled`, decides whether a staging slot exists, so set it to the
  shared plan's real SKU.
- The Resource Health alert leaves the shared plan out.

Do not switch an existing site to `use_shared_plan = true`: its web app would change resource group, which replaces
it, and the module is expected to fail partway (read from the code, not run). Create a new `site_name` on the shared
plan and migrate instead; see
[Share one plan between sites](operations/share-a-plan.md).

Sources: `modules/shared-infrastructure/main.tf:43-71`, `:160-167`; `modules/wordpress-site/main.tf:162-181`, `:600`;
`modules/wordpress-site/monitoring.tf:390`, `:403-406`; `modules/app-service/main.tf:16-17`, `:179`, `:615`.

## What the composition does not create

- **Private endpoints.** No module creates an `azurerm_private_endpoint`. The `snet-pe` subnet is created and left
  empty.
- **`modules/monitoring`.** The composition never calls it. Changes there do not affect `wordpress-site`.
- **A Cloudflare zone.** `modules/cloudflare` reads an existing zone by name.
- **DNS records with Front Door or direct.** `module.cloudflare` runs only with `cdn_provider = "cloudflare"` and
  `cloudflare.enabled = true`.
- **A certificate for the custom domain on App Service.** The hostname binding ignores `ssl_state` and
  `thumbprint`.
- **A Blob offload plugin.** The module installs none, so media stays on `/home`. The optional `MICROSOFT_AZURE_*` app
  settings exist so you can configure one yourself.
- **A NAT gateway or route table.** Outbound traffic uses the platform defaults.
- **The backup container, a managed identity or a MySQL user.** The scheduled backup writes to a container you declare
  in `storage.additional_containers`; the passwordless database path uses user-assigned identities and any
  non-administrator MySQL user you create. See [Backup & Recovery](../modules/wordpress-site/README.md#backup--recovery)
  and [Passwordless database access (managed identity)](../modules/wordpress-site/README.md#passwordless-database-access-managed-identity).

Sources: `modules/networking/main.tf:76-84`; `modules/cloudflare/main.tf:16-26`;
`modules/wordpress-site/main.tf:199`, `:1030-1032`, `:1113-1116`; `modules/app-service/main.tf:124-130`.

## Module test inventory

The Validate workflow prints a per-module run-block table to its log and job summary on pull requests and
pushes to `main`. `python3 scripts/module_test_runs.py` counts `.tftest.hcl` runs in each module
and in local test wrappers, including alternate run sources. Wrapper sources follow Terraform's HCL/JSON
configuration and override order. Conventional nested test directories use their enclosing configured or
public inventory root, skipping empty intermediate parents; other nested directories use nearest-configuration
fallback. The inventory follows consumer Terraform 1.9.8 discovery and excludes dot-prefixed test filenames.
Terraform 1.17.2 additionally loads those files, so their runs do not establish consumer coverage. Hidden test
directories remain included.
Each run counts once per target module. This is a static inventory, not a measure of executed assertions
or line coverage. All 11 modules have tests after #211, so CI uses `--require-tests` to fail on zero-count
modules and Required guards gates its result. Omit that flag for a local report without enforcement.
