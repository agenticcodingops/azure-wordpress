# Recover the Terraform state

The state is Terraform's record of everything it created. Use this guide if a write damaged the state file, or if somebody deleted
its container. When you finish, the pipeline works with a good copy of the state again.

This is an emergency procedure. **Most steps change Azure.** Do them with a second person if you can. Nobody has recorded a run of
this procedure on Azure, so check the result of each step before you start the next one.

## Before you start

You need:

- the state store from [Set up the pipeline](../set-up-the-pipeline.md#step-1-create-the-state-store). It keeps older versions of the
  state, and it keeps a deleted container for 30 days;
- an Azure administrator who can assign roles on the state store;
- write access to the workflows of the repository;
- the separate workflow that only plans, from [Add a weekly check](../deployment-guide.md#add-a-weekly-check), with a job for the
  environment that you repair. Add it before you need it. The normal nonprod job applies on every push. The commands call it
  `weekly-check.yml`.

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
again. The error message of a job that could not get the lock shows the ID. In the folder of this environment, the person with the temporary
role runs:

```bash
terraform init -input=false -backend-config=backend.hcl
terraform force-unlock <LOCK_ID>
```

## Step 5: Plan before anything applies

Run the plan-only workflow, with the identity of this environment. Do not plan with your own account:

```bash
gh workflow run weekly-check.yml
```

The job fails if the plan has changes, so read the plan in its log. Go to step 6 only when all of this is true:

- The plan creates nothing that already exists. An older state does not know the resources that were created after it. The plan shows them
  as new, and an apply would fail with "already exists". [Import them](#import-resources-that-the-state-does-not-know).
- It destroys and replaces nothing that you did not intend.
- It does not create `random_password.db`. A new password would go to the vault, but MySQL would keep the old one, and the site would
  lose access to its database. If the plan creates it, go back to step 3 and choose a newer version. **Never import it.** The import ID of a
  `random_password` is the password itself, and it would then be in your repository.

### Import resources that the state does not know

Do this only if the plan creates something that already exists. You need a pull request, and `main` accepts it only after the check
`plan-nonprod`. That check does not run while the workflow is off. So you turn the workflow on again, but with its applies switched off. The
rules of `main` stay as they are, and nobody has to bypass them.

1. Tell everybody to merge nothing until step 6 is done, and turn off auto-merge on every open pull request. Ask your reviewer to be ready, so
   that point 5 is quick.
2. On a new branch, add an [`import` block](https://developer.hashicorp.com/terraform/language/v1.9.x/import) for each of these resources to the
   folder of the environment. The page of each resource in the provider's documentation shows the form of its ID.
3. On the same branch, switch off the applies. In the workflow file, set this on every job that applies, in place of its own `if` line. That
   is `apply-nonprod` and, if you have it, `apply-production`:

   ```yaml
       if: false # recovery of the state: no apply
   ```

4. Turn the workflow on. **From now until your pull request is merged, any other push to `main` applies.**

   ```bash
   gh workflow enable <workflow>
   ```

5. Open the pull request at once. `plan-nonprod` runs as always. Get the review that `main` needs, and merge.
6. Open the run that the merge started. The apply jobs must be skipped. GitHub uses the workflow file of the commit that was pushed
   ([GitHub](https://docs.github.com/en/actions/concepts/workflows-and-actions/workflows)), so your `if: false` already counts.
7. Run the plan-only workflow again. The plan now says how many resources it will import. Check the three points above once more.

## Step 6: Start the pipeline again

1. **If you imported nothing,** turn the workflow on. This starts no run. The next merge applies as usual:

   ```bash
   gh workflow enable <workflow>
   ```

   **If you imported resources,** open a second pull request that only takes `if: false` away and puts the old `if` lines back. In the pipeline
   guide, `apply-nonprod` has `if: github.event_name == 'push'`, and `apply-production` has no `if` line. **Merging it changes the state and can
   change Azure:** the apply does the imports and everything else in the plan of step 5. Production waits for its reviewer, as always.
2. If an apply ran, run the plan-only workflow once more and expect no changes. Then tell everybody that they can merge again.
3. Remove the temporary role from step 2. The lock on the state store blocks the removal of a role assignment. Remove the lock,
   remove the role, and create the lock again.

## Restore a deleted container

You have 30 days. Stop the pipeline as in step 1. You need the permission `containers/write`, which Storage Blob Data Contributor and
Owner include. An administrator grants temporary access for the restore on the account. Use the account
and container named in this environment's `backend.hcl`. Set `state_sub` to the subscription that owns
that account. Set `state_account` and `container` to their names from the backend. Remove temporary account access after recovery. [Azure container recovery](https://learn.microsoft.com/en-us/azure/storage/blobs/soft-delete-container-enable)

```bash
az storage container list --subscription "$state_sub" --account-name "$state_account" --include-deleted --auth-mode login
az storage container restore --subscription "$state_sub" --account-name "$state_account" --name "$container" --deleted-version <version> --auth-mode login
```

Then continue with step 5.

## Next step

Find out what damaged the state before you merge the next change. [Fix a hosting problem](troubleshooting.md) covers the common
failures.
