# Overview

WordPress on Azure needs a web tier, a private database, secret storage, networking, monitoring, backups, and an edge choice to be deployed and operated together ([repository README](../../README.md#features)).

This repository is for operators who deploy one or more WordPress sites with Terraform or OpenTofu on Azure ([architecture](../architecture.md#at-a-glance)).
Its smallest documented deployment is for an evaluation or non-production site, while its production guide is for teams using remote state, CI and approval-controlled production deployment ([getting started](../getting-started.md#when-to-use), [deployment guide](../deployment-guide.md#purpose)).

The `wordpress-site` composition module creates one site and calls modules for networking, private DNS, MySQL, storage, Key Vault, App Service, and one optional CDN; it creates its monitoring resources directly ([architecture](../architecture.md#deployment-order)).
The CDN choice is Cloudflare, Azure Front Door, or direct access, and direct is the default ([architecture](../architecture.md#at-a-glance)).
WordPress runs in a Linux App Service container, and MySQL Flexible Server has private network access and no public endpoint ([architecture](../architecture.md#at-a-glance)).
The module can also configure a staging slot, scheduled App Service backup, database recovery settings, diagnostic settings, availability tests, and alerts ([repository README](../../README.md#features)).

This work sits in the **Platform (deploy and operate)** stage because consumers declare infrastructure, review Terraform plans, apply through CI, and then use documented runbooks for deployment, upgrades, backup and restore, alerting, secret rotation, image changes, and troubleshooting ([deployment guide](../deployment-guide.md#how-the-pipeline-runs), [operations index](../operations/README.md)).
The repository does not manage WordPress content, install a media-offload plugin, create the Terraform backend, or configure every security control for the operator ([architecture](../architecture.md#what-the-composition-does-not-create), [security model](../security-model.md#what-the-module-does-not-cover)).
