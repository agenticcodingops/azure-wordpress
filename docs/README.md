# Documentation

Read these in order for a new site:

1. [Overview and a check without Azure](../README.md): what the modules create, and a check on your own computer.
2. [Understand the Azure cost](cost.md): what Azure charges for.
3. [Set up the pipeline](set-up-the-pipeline.md): the state store, the sign-in for GitHub and the workflow.
4. [Deploy a first test site](getting-started.md).
5. [Check the security settings](security-model.md): what is closed, and what you must close yourself.
6. [Prepare for production](deployment-guide.md): a second environment with an approval step.
7. [Set up alerts](operations/alerting.md) and [back up and restore](operations/backup-and-restore.md).

For a site that runs:

- [Look after your sites](operations/README.md): the guide for each task, from a second site to a removal.
- [Fix a hosting problem](operations/troubleshooting.md).
- [Which notes to read](upgrading/README.md) before you move to a newer release.

To understand the design:

- [How it fits together](architecture.md): the parts, and the path of a request.
- [Build a sign-in check for the administration pages](patterns/wp-admin-protection.md): an optional design for sites behind
  Cloudflare.
- [Architecture decision records](adr/README.md).
- [Site facts](site/facts.md): statements for agenticcodingops.com, each with the file that supports it.
