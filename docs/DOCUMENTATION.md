# Documentation ownership and parity

The repository owns README/AGENTS, local manifests, runtime declarations and
release workflows. [The portable company contract](company/REPOSITORY_SOURCE_CONTRACT.md)
is shared source policy; it does not change the local stack or release gates.

`repository-docs.json` selects source-owned entry points, local manifests and
workflows, generated output and immutable shared imports. The generated
[repository source map](REPOSITORY_SOURCES.md) renders package facts directly and
fingerprints other sources. Review related prose whenever a fingerprint changes.
This is source evidence, not proof of deployment, current credentials or runtime.

From the repository root (Python 3.9+; no network or secrets):

```sh
python3 scripts/repository_docs.py
python3 scripts/repository_docs.py --write
```

Use `--write` after reviewing local source changes. Shared-file edits belong in
the canonical repository named by each import, followed by a reviewed full Git
revision and SHA-256 update. From the reviewed JovieInc/ci tooling checkout:

```sh
python3 scripts/repository_docs.py --root /path/to/this-repo --write \
  --upstream JovieInc/ci=/path/to/ci \
  --upstream JovieInc/Jovie=/path/to/Jovie
```

After merging a branch, resolve source conflicts first, then run
`python3 scripts/resolve-repository-docs.py` to regenerate and stage the source
map from the merged sources. A conflicted map is rebuilt from the merged index,
so unstaged source edits and either parent projection cannot change its
fingerprints. This wraps the pinned generator and refuses to write while any
other file is unmerged or a shared import fails parity. It stages only the
generated output; review the source diff before committing.

When a merged Xcode project changes the diagnostic workflow's exact project pin,
stage the merged project and pass its digest. The resolver keeps branch workflow
lines, a one-sided reviewed audit pin, and dependency lines added by only one
parent. Divergent audit pins also need `--reviewed-audit-sha256`. It writes
those pins and rebuilds a conflicted source map from the index, ignoring
unstaged source bytes. It refuses a digest that does not match the staged
project or audit, a merged project that dropped a parent file membership or
changed a new parent build-file mapping, any other workflow difference, and
every other unmerged path.

```sh
python3 scripts/resolve-repository-docs.py \
  --reviewed-project-sha256 <reviewed-merged-project-sha256> \
  --reviewed-audit-sha256 <reviewed-merged-audit-sha256>
```

Staging the workflow yourself, with one project-pin line, still works. This
explicit mode verifies the supplied digest against the staged project, refuses
unstaged edits, symlinks, conflict markers and ambiguous pins, and stages only
the updated workflow and source map. Other diagnostic pins and all trust checks
remain intact. Ordinary repair and commit hooks never grant this review.

The pre-commit hook runs `python3 scripts/resolve-repository-docs.py --staged`
after formatting and correction classification, and before the merge ledger
check. It refreshes the projection from indexed sources, preserves unstaged
source edits, and refuses unstaged projection edits or pinned-source drift.
Bot commits created outside local hooks still need this refresh during repair.
For workflow-only dependency bumps, run `python3 scripts/resolve-repository-docs.py`.
The default repair uses indexed sources even without a projection conflict,
preserves unstaged workflow edits, refuses unstaged projection edits, and restores
the projection if staging fails. Stage reviewed source edits first. CI continues
to reject stale output.

The pre-merge-commit hook runs the same staged repair for clean automatic
merges, which do not invoke pre-commit. If it changes the map, it stops the
merge so the staged result can be reviewed and committed: Git has already
prepared the automatic merge tree before this hook runs. Conflicted merges use
pre-commit after resolution. Both paths retain the resolver's protections.

Staged repair also refuses a projection edited, deleted or created while sources
are rendering, preserving that change and the index. Review and stage the edits,
then retry `--staged`; this also refreshes fingerprints for Bundler lockfile bumps.

When the generated source map and correction ledger both conflict, resolve and
stage the source inputs, then run the same `--staged` command before the ledger
resolver. Pre-commit uses that order so a conflicted projection cannot make the
ledger check fail closed before the projection is rebuilt. It rebuilds only the
conflicted projection from stage-zero inputs and leaves unrelated conflicts
untouched. `--union-manifests` also unions additive launch-audit sibling
registrations in the parent audit, its Python expectation, and the shared-lib
input list; any other conflict in those files still refuses the merge. A conflicted input still fails without changing the projection or
index; ordinary unstaged projection edits remain protected.

For dependency bumps with an already updated lockfile, run
`python3 scripts/resolve-repository-docs.py --verify-lockfile`. It verifies the
existing lockfile with pinned Corepack pnpm (frozen, offline, lockfile-only,
lifecycle scripts disabled) before regenerating and staging only the source map.
It retains the refusal of unstaged dependency/output edits and pinned-source drift
without re-resolving unrelated dependencies.
Successful dependency repair prints a `Machine:` receipt for the PR-owning
harness; failures print no receipt. The command does not edit the PR body.
The source registry also fingerprints `pnpm-lock.yaml`, so lockfile-only updates
must refresh the projection even when no package manifest changes.
When refresh regenerates the lockfile, the projection fingerprints the
frozen-verified bytes staged alongside it.

If dependency release notes contain HTML code spans that the mention guard
misreads, run `python3 scripts/resolve-repository-docs.py --dependency-pr-body body.md`
to print a proposed Markdown body. This preserves prose mentions and existing
Markdown code, refuses ambiguous HTML code, and never edits or publishes the PR.
The proposal includes exactly one `Machine:` line naming this repair command;
duplicate or conflicting machine and waiver metadata is refused before output.
Review the output and run the pinned company mention guard before the harness
applies it; the normal guard remains required.

For release notes with multiline or nested HTML, use
`python3 scripts/resolve-repository-docs.py --repair-dependency-pr body.md` to
validate the body, verify the staged lockfile, refresh the staged projection and
print the unchanged body with the required machine line. It refuses conflicting
metadata and verification failures print no body. It does not edit or publish the
PR; the mention guard still applies.

Both dependency modes also require staged `repository-docs.json` changes before
invoking pnpm, keeping parity checks and output selection on reviewed configuration.
Both modes rebuild a conflicted source map from staged sources after frozen
dependency verification. Failed verification preserves the conflict stages and
artifact bytes for retry; resolve source conflicts before using either mode.
Both dependency modes render the source map from the Git index, preserving
unrelated unstaged source edits without fingerprinting them. Refresh mode stages
the lockfile and projection together; verify mode stages only the projection.

For dependency PRs, stage the reviewed manifests and run
`python3 scripts/resolve-repository-docs.py --refresh-lockfile`. This explicit
repair first verifies the existing lockfile offline with pinned Corepack pnpm.
A confirmed manifest mismatch or pnpm's configuration mismatch naming
`overrides` permits regeneration without lifecycle scripts. Either path requires
a second frozen offline check. Valid lockfiles keep their resolutions. Other
configuration or installation failures stop repair.
For a conflicted lockfile, use `--refresh-lockfile --seed-incoming-lockfile`
to explicitly seed from the incoming merge parent and verify the resulting
resolution. Review the final lockfile diff against both parents: resolutions
unique to the current branch may be replaced. Edited conflict markers and
unrelated conflicts are refused; failed repair restores the conflict.
During an active Git merge, refresh mode can reconcile conflicts confined to
`package.json` sources using their three index stages, with the generated map and
correction ledger following their existing repair rules. It keeps independent
additions and one-sided edits. When both sides advance compatible, stable
three-component caret or tilde ranges, it keeps the higher range. Other
divergent changes and worktree conflict edits require manual resolution before
pnpm runs. Git's index lock serializes staged changes. Refresh checks for
worktree edits before replacing manifest files. If repair fails, it preserves
detected edits and rolls back each unaffected path independently.
Both dependency repair modes refuse index or manifest edits made while pnpm is
verifying inputs. They preserve those edits and restore the original generated
artifacts without staging either file. Review the current index, stage any
remaining input changes and retry the same command.
Staged projection generation also rechecks the index before writing. Dependency
repair carries the verified index through rendering, so an observed concurrent
staged edit cannot leave the source map describing an older manifest. Review the
changed inputs and retry; the other writer's staged edit remains intact.
Both dependency modes also compare the verified lockfile bytes after rendering
and before writing or staging artifacts. Lockfile changes during rendering refuse
repair and restore the original artifacts; retry uses the reviewed inputs.
Tracked dependency edits during rendering also refuse repair before artifact
writes or staging. The edits remain available for review; stage them and retry
the same command.
Both modes recheck for new untracked or ignored dependency inputs after verification
and rendering, before writing artifacts. A newly created hook, npmrc file, patch or
manifest refuses repair; the local file survives and generated artifacts are restored.
Each frozen verification checks that lockfile bytes are unchanged, including a
failed refresh probe and the final verification after regeneration. If either
rewrites or deletes the lockfile, repair restores the original lockfile and source
map and stops before regenerating or staging anything else. Filtered worktree
hashes also reject assume-unchanged and skip-worktree edits that a diff listing
omits. Only an unchanged frozen probe that reports an outdated manifest or
names the `overrides` configuration permits refresh mode to write new resolutions.
If resolution, frozen verification, projection generation or Git staging fails,
the helper restores the original lockfile and projection bytes (or absence) so
the same command can be retried without manual cleanup. Another writer's index
lock and unrelated edits remain untouched.
It then stages the lockfile and source map, refusing unresolved source conflicts,
unstaged dependency or projection edits, untracked dependency inputs, and pinned-source drift. It requires registry
access for uncached resolutions; commit hooks and CI keep frozen installation.
Both dependency modes also refuse ignored lockfiles, workspace configuration, npmrc files, pnpm hooks and patches;
configuration inside installed `node_modules` and generated `.next` build output
is excluded from this preflight. Next.js-generated manifests are preserved.
Both dependency modes check pnpm hooks (`.pnpmfile.cjs`), workspace `.npmrc`
files and `patches/` as dependency inputs. Stage reviewed changes to these files
before repair; local edits remain untouched when the preflight refuses them.
Both modes refuse indexed symlinks before invoking pnpm; dependency inputs must
be regular indexed files, including executable hooks.
Both modes refuse ignored `pnpm-workspace.yaml` files, including files created
during verification or rendering. The refusal preserves local files, generated
artifacts and the index so you can review and stage workspace configuration
before retrying.

The default check verifies local copies against declared hashes offline. It does
not claim that upstream pins are latest. Update-time Git readback verifies the
exact upstream bytes. Only listed imports and generated output are written;
README/AGENTS remain local. Review changes in a separate PR per repository.
Revert the consumer commit to restore its previous pin; siblings remain usable.

CI runs the same deterministic parity tests and coverage as shared tooling in
the nonblocking shadow workflow. Detect Changes also runs
`python3 scripts/repository_docs.py` with no `continue-on-error` on every pull
request, merge group, and main push. CI Summary fails when that job fails, so a
stale projection cannot merge. CI Summary remains the only required status
check; this adds no branch-protection context. The shadow check is unchanged.
JOV-6607 tracks qualification;
JOV-6555 owns shared-CI release distribution and updater integration. Promote only
with representative ship samples, correctness/pass rate, p95, throughput/cost,
failure isolation, an accountable owner and tested rollback. No approved numeric
promotion threshold is implied. No scheduler, new bot or paid service is added.
