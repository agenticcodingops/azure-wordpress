# Recover the Terraform state

The state is Terraform's record of everything it created. Use this guide if a write damaged the state file, or if somebody deleted
its container. When you finish, the pipeline works with a good copy of the state again.

This is an emergency procedure. **Most steps change Azure.** Do them with a second person if you can.

## Before you start

You need:

- the state store from [Set up the pipeline](../set-up-the-pipeline.md#step-1-create-the-state-store). It keeps older versions of the
  state, and it keeps a deleted container for 30 days;
- an Azure administrator who can assign roles on the state store;
- write access to the workflows of the repository;
- the separate workflow that only plans, from [Add a weekly check](../deployment-guide.md#add-a-weekly-check), with a job for the
  environment that you repair. Add it before you need it. The normal nonprod job applies on every push.

If the whole container is gone, go to [Restore a deleted container](#restore-a-deleted-container).

## Step 1: Stop the pipeline

1. Stop new runs of the workflow that applies. If you followed the pipeline guide, `<workflow>` is `infrastructure.yml`. Do not
   disable the weekly check, because step 5 needs it:

   ```bash
   gh workflow disable <workflow>
   ```

2. Let a running job finish. **Never break its lock.** The lock is a lease on the state file, and it has no time limit.
3. Cancel the runs that wait, and reject every production deployment that waits for approval.

## Step 2: Give one person temporary access

Owner and Contributor cannot read the state file, and shared keys are off. Assign the role Storage Blob Data Contributor to one named
administrator, on the container of this environment only. Wait up to 10 minutes until it works.

Do not turn shared keys on to get in.

## Step 3: Find the right version

Choose the version by its content, not by its place in the list. Every lock, unlock and write adds a version, so the one before the
current one often has the same content.

1. Note the ID of the current version.
2. Take the newest version from before the damage. Compare the number `serial` in the files.

## Step 4: Make that version current

Copy the version over the state file. In the Azure portal, select it and choose **Make current version**. The damaged version stays
available as an older version.

If the copy fails with 412, the file still has a lock. If no job is running, a crashed job left the lock behind. Release it, then copy
again:

```bash
terraform force-unlock <LOCK_ID>
```

## Step 5: Plan before anything applies

Run the plan-only workflow, with the identity of this environment. Do not plan with your own account.

An older state does not know the resources that were created after it. The plan shows them as new, and an apply would fail with
"already exists". Import them in a reviewed pull request, then plan again.

Go on only when all of this is true:

- the plan creates nothing that already exists;
- it destroys and replaces nothing that you did not intend;
- it does not create `random_password.db`. A new password would go to the vault, but MySQL would keep the old one, and the site would
  lose access to its database.

## Step 6: Start the pipeline again

1. Start the workflow:

   ```bash
   gh workflow enable <workflow>
   ```

2. Remove the temporary role from step 2. The lock on the state store blocks the removal of a role assignment. Remove the lock,
   remove the role, and create the lock again.

## Restore a deleted container

You have 30 days. Stop the pipeline as in step 1. You need the permission `containers/write`, which Storage Blob Data Contributor and
Owner include. Find the deleted version, then restore it:

```bash
az storage container list --account-name sttfstateexample --include-deleted --auth-mode login
az storage container restore --account-name sttfstateexample --name tfstate-nonprod --deleted-version <version> --auth-mode login
```

Use `tfstate-production` for production. Then continue with step 5.

## Next step

Find out what damaged the state before you merge the next change. [Fix a hosting problem](troubleshooting.md) covers the common
failures.
