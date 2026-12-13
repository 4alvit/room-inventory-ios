# CI and release operations — 4alvit/room-inventory-ios

The source of truth is `.release-policy.json`. `quality-gate.yml` runs the callable
validation workflows and produces the required **CI gate** status on every PR
and merge-queue commit. Superseded PR runs are cancelled. Without an explicit
`change_scope` policy, every change keeps full CI and normal release preparation.
Documentation-only skipping requires that explicit opt-in. When enabled, the
Change scope job checks the complete Git diff first; the gate accepts only proven
documentation skips. Missing, failed or unexpectedly skipped workflows fail the
gate. Unknown files, incomplete history, code, workflows and lockfile changes run
full validation.

The required ordinary **CI gate** uses `always()` so its existing result checks
still run after cancellation. [GitHub accepts skipped required checks](https://docs.github.com/en/pull-requests/how-tos/merge-and-close-pull-requests/troubleshooting-required-status-checks#handling-skipped-but-required-checks),
so using `!cancelled()` on this aggregate could allow an unfinished validator to
be hidden behind a skipped gate. Failed, cancelled, missing or unauthorized
skipped dependencies must produce a failing aggregate. A cancelled run whose
validators already all succeeded retains that valid result. Superseded runs can
therefore retain a short queued aggregate; do not trade this protection for
faster queue cleanup. Keep the separate release publication and signing guards
unchanged: cancellation must still stop those operations.

The optional `change_scope` policy provides exact `documentation_paths`, exact
`required_paths` for documentation used as a build input, and
`always_validate_workflows` for independently required checks. Documentation paths
cannot exempt source, tests, fixtures, build configuration or dependencies.
Documentation-only PRs may skip expensive validation after explicit opt-in.
Main-branch release pushes, manual dispatch and scheduled runs keep full
preparation and qualification. A newer automatic run supersedes unfinished
candidates, so it must remain eligible to replace them and run the required
security checks. Release-note files parsed by contracts remain required inputs.
The configured nightly policy is unchanged.

## Live release execution

Release steps pass the official `job.check_run_id` context as
`RELEASE_EXECUTION_CHECK_RUN_ID`. If aggregate run metadata is delayed, the
publisher first checks the exact attempt, then may match this identifier to the
unique attempt job's exact GitHub `check_run_url`. The job must still be executing
on the current runner with a current-attempt executing step. Display names and
matrix labels do not identify the job. The shared five-minute deadline and all
prerequisite gates remain required; terminal or conflicting metadata fails.
Older workflows and hosts without this context keep the strict aggregate-status
path. Adopt both the reviewed generated workflow and publisher together.
Ambiguous-create confirmation uses a fresh bounded job read, never a saved status.
Completed historical RCs still require successful terminal validation.

## Local checks

Use Python 3.11+ for the CLI and the project toolchains documented in `scripts/ci.sh`.
The scripts fail on missing dependencies and do not publish anything during checks.

```bash
python3 scripts/release.py check
python3 scripts/release.py status
```

Callable validation workflows:
- `.github/workflows/ci.yml`
- `.github/workflows/codeql.yml`
- `.github/workflows/workflow-syntax.yml`

This repository's generated release pipeline omits `concurrency.queue`. It still
never cancels a running publication (`cancel-in-progress: false`), but it keeps the
single pending run GitHub queues by default instead of the 100 that `queue: max`
allows, because this repository's own workflow linter reports the key as an
unexpected `concurrency` entry (actionlint 1.7.12, rhysd/actionlint#654). The
declaration is `"release_concurrency": {"queue": "single"}` in
`.release-policy.json`. Restore `max` once that lint step runs
`scripts/actionlint_compat.py`, which validates the field and blanks only it in
the lint copy.

The [release strategy](../RELEASING.md) defines versioning, channels, acceptance,
ownership, hotfixes and rollback. This document is the operational runbook.

## Nightly, beta and RC

During rollout, checks and builds run but public candidate publication is disabled
until repository variable `RELEASE_CHANNELS_ENABLED=true`. Enable it only after
the `release` environment exists and legacy production webhooks have
been migrated. This prevents the first nightly/beta from reaching an old auto-deploy
handler. Manual beta/RC/stable requests fail with an explicit configuration error
until enabled; build-only nightlies remain available in Actions artifacts.

Nightly runs daily at the repository's staggered UTC schedule. Default-branch
pushes request beta builds through the same validation and build gates. Publication
also requires the opt-in variable and an eligible unreleased base version. GitHub can delay
scheduled runs; schedule timing is not an SLA. A committed base version (`X.Y.Z`)
is required. Version changes go through PR review, including any native companion
version files. Native binaries keep that base version; the release manifest records
the beta/RC/nightly channel and exact source SHA.

From a clean checkout matching GitHub's default-branch HEAD:

```bash
python3 scripts/release.py package --version 1.2.3 --channel rc
python3 scripts/release.py nightly --dry-run
python3 scripts/release.py beta --version 1.2.3
python3 scripts/release.py rc --version 1.2.3
python3 scripts/release.py status
```

Replace the example version with the committed project version. Native multi-OS
packages require the hosted build matrix; local packaging covers only supported
local targets. These commands never stage unrelated changes, push `main`, or create
tags directly. Publication commands dispatch `release-pipeline.yml` on the default
branch; `package` builds locally, `status` reads run history, and `--dry-run` only
displays the request.

If the base version already has a stable release, bump the committed version through
a PR before beta/RC publication. Nightly builds may still use that existing base.
Automatic push betas skip packaging/publication with `version-required` when their
committed base already has a stable tag. Quality and security checks still run.
Prepare the next version through a PR; manual beta/RC requests still fail strictly.

Candidate tags are unique and immutable: `vX.Y.Z-beta.N`, `vX.Y.Z-rc.N`, or
`vX.Y.Z-nightly.<UTC timestamp>.<run>.<attempt>`. Candidates are prereleases and
never update stable/latest. All required platforms must build before publication.
`release-manifest.json` records source SHA, workflow/run attempt and every payload
SHA-256. The manifest is also saved in immutable Actions evidence for 90 days.
Versioned Actions packages also record their producer repository, run ID, attempt
and source in every receipt; publication requires the current verified run identity.
The installer scopes build, signing and collection artifact names to that attempt.
ID-selected candidate downloads require a separate consumer check of receipt
producer identity and payload digest; the name-scoping helper does not verify them.
**Re-run failed jobs** can retain successful checks and packages from an older
attempt, so it is insufficient when publication requires fresh inputs from the
current attempt. Before publication starts, read back the release ledger and
existing tags and releases. If the reservation is still eligible, its build
number is above the publication floor, and the candidate tag is absent, use
**Re-run all jobs** on the same run only when the allocator and release policy
permit it. Recreate every required input in the same attempt; older packages
must not fill missing current builds.

Once the publication floor has consumed the build number, use a policy-authorized
new workflow run and reservation. If publication started or its external result
is partial or uncertain, inspect existing tags, releases and assets first; an
immutable tag may also require a new base version. Never reset the ledger or
overwrite published assets. See [publication-phase retry rules](VERSIONING.md#package-identity-across-reruns).
Update shared fuzz workflow pins with the producer and collector rollout. Local
offline receipts cannot qualify live publication.

Automatic push betas and scheduled nightlies publish the current default HEAD.
An older source is explicitly marked `superseded` only after ancestry and one
newer automatic replacement run at current HEAD are verified. This does not claim
that the replacement passed or published. No tag, release or promotion evidence
is created for that skipped publication, and its reserved number is not reused.
Missing replacement evidence or API failures remain errors. Manual releases keep
their existing checks. Automatic publication validates the captured default-branch
source before consuming the reservation, then checks the default branch and source
again after uploads, immediately before publishing the draft. A detected late
change leaves the draft unpublished and the consumed reservation intact. The last
check and GitHub PATCH are not atomic; inspect any error and dispatch a fresh run
at current HEAD, never reset the ledger.

## Stable promotion

After testing the RC on the intended target/environment:

```bash
python3 scripts/release.py doctor
python3 scripts/release.py stable --rc v1.2.3-rc.1 --dry-run
python3 scripts/release.py stable --rc v1.2.3-rc.1
```

Approve the pending `release` environment in GitHub Actions when the environment
still asks for reviewers; an environment without that rule starts the publisher
immediately. The publisher verifies the RC's successful run/attempt, default
branch ancestry, Release gate, immutable evidence and every payload checksum.
Stable `vX.Y.Z` copies the tested RC bytes without rebuilding. No override or
force-tag option exists. Expired/missing evidence requires a new RC. A partial
upload remains an unpublished draft; inspect it before any manual recovery.

Compact stable distribution is opt-in: the current driver's top-level policy
must explicitly set `stable_distribution` to `rc-payloads-v1`. Absent means the
existing full-manifest copy behavior; unknown, null and boolean values fail.
The historical RC policy need not contain this field. Opted-in byte promotions
ship unchanged payloads with a new schema-2 manifest linking the full RC proof.
Only declared, verified receipts and the exact declared fuzz report stay solely
on the RC; runtime JSON, feeds, metadata, checksums and signatures remain shipped.
Every omitted file is still verified before publication. Keep the referenced RC
and its immutable Actions evidence available and unexpired. Old schema-1 stable
and final-build paths remain supported. See [compact distribution](release-distribution.md)
for the narrow scripts/tests/docs migration and its workflow-preservation limits.

Assets are uploaded to the draft's known release ID. Publication does not
repeat a tag lookup for each upload: a draft may not appear in the
published-release-by-tag API. After a non-201 response, timeout or malformed
response, the publisher reads the complete asset inventory for that exact release
ID. An exact name, size and digest match confirms the upload; if the API omits its
digest, the publisher downloads and hashes that exact asset. The final verification
still downloads and checks every payload before making the release public.

Only an explicit HTTP 500, 502, 503 or 504 followed by a successful complete
inventory showing the exact asset name absent allows one retry. A timeout, lost
or malformed HTTP response, or any other status never authorizes a retry, but an
exact matching inventory may still confirm that upload. Conflicting assets,
malformed or unavailable inventory, or an asset still absent after the permitted
retry stop publication. No retry overwrites or deletes an asset. The bounded
error records the attempt, HTTP outcome when available, and reconciliation state
without response bodies or credentials. Preserve the draft and its evidence for
inspection; do not reset the version allocation ledger to reuse the failed build
number.

Release-asset downloads use the expected size and SHA-256 from the validated
inventory before opening a new destination. Every chunk is checked before it is
written; a longer, shorter or different response is rejected. The transfer also
has one deadline covering stdout, stderr and silent waiting. Failure or
cancellation stops and reaps the transfer process and removes only its own
incomplete file. Existing destinations are never overwritten.

The shared `download_asset` helper requires `expected={"size": ..., "sha256": ...}`
and a `DownloadBudget(max_bytes, reserve_bytes=...)`. Reuse one budget across the
whole sequential inventory. `max_bytes` counts cumulative downloaded bytes, even
if a verified staging file is removed before the next download; hashing the same
bytes does not charge them twice. The separate `reserve_bytes` is the operator's
minimum free space on the destination filesystem, checked before each file and
during transfer, including silent waiting. Its default is zero; callers retain
any additional environment-specific capacity admission and reserve. Neither
parameter changes a consumer's release-size cap or reserves space against other
processes. Before each asset, its full expected size must fit the remaining byte
budget and currently free space above that floor.

The built-in promotion, closed-build resolution, registry publication and
versioned verification paths
share a budget derived from their validated manifest. Upload readback uses the
known local identities and a shared budget for its complete upload inventory.
Upload readback and promotion source downloads each use an internal allowance
of three times their total expected inventory size, with at most three GET
attempts per asset within one shared transfer deadline. Failed prefixes remain
charged to that allowance; each retry clears only its own staging file and
resets the per-file hash. Every accepted file must still
match its expected size and SHA-256. Authentication failures, download timeouts
and cancellations are not retried. Publication writes other than the bounded
upload exception above are never replayed.
Operator-supplied budgets and other download paths keep their existing caps:
a retry stops if the remaining budget cannot fit the complete expected asset.
A consumer backport must update `release_control.py`, `release_closed.py`,
`release_versioned.py` and any installed `publish_verified.py` atomically
with their generated contract tests; the installer ships this complete bundle.
Calling the raw transport with an unbounded file object is no longer accepted.
The final release snapshot, provenance and signature checks still run after the
transfer. The offline regression suite is `tests/test_release_download.py`.

During publication, the current Actions run and its prerequisite gate can take
time to appear consistently in the API. The publisher shares one five-minute
wait across both updates and rechecks execution identity on every read. It
publishes only after the exact Release gate reports completed success. Failed,
skipped, duplicate or mismatched gates stop immediately; validating a previously
completed release never uses this propagation wait.

For a targeted consumer backport, record the reviewed toolkit commit and the
resulting client/test file hashes in the change review. Preserve that consumer's
signing requirements, asset restrictions and import adaptations. A partial
backport does not update every vendored module, so it must not claim a new
whole-toolkit revision. The installer reads files from its own checkout; a later
full regeneration from an older checkout can overwrite the backport. Regenerate
from a reviewed checkout containing these fixes, inspect the complete diff and
update the general revision only as part of that full migration.

GitHub releases do not deploy production. Existing push/tag/CI deployment hooks
must be migrated or disabled before enabling automatic prereleases. Container
and PyPI publication use verified stable assets as a separate explicit operation.

## Qualified GitHub CLI

Release jobs install and check the exact native GitHub CLI before GitHub API operations. For local use, follow [the supported CLI installation and TLS profile](release-github-cli.md).

## Project limits and rollout requirements

- GitHub artifacts contain source and an unsigned iOS Simulator preview. They are not device-installable IPAs, App Store releases, insurance appraisals, or evidence of real purchases.
- The app and source archive retain the committed numeric base version. Candidate channel, source commit, build tool versions and payload hashes identify the preview separately.
- Free access permits one room and ten items in total. The planned non-consumable Pro purchase has a USD 19.99 local StoreKit test price; production availability and prices require App Store Connect configuration.
- Inventory storage is bounded to 80 MiB of originals. Restore remaps a recovered attachment when a regular original filename collides with different contents, preserving prior bytes and the home/room/item identities. Unsafe symlink collisions are rejected.
- Stable source/simulator promotion needs acceptance of the exact RC. Physical-device testing, signing, Apple agreements, production StoreKit configuration and App Review remain separate release requirements.

For public repositories, merge and verify the workflows before enabling the
additive Terraform **CI gate** ruleset. Where release/deployment workflows use
environments, configure reviewers and default-branch-only policies. The governance
repositories contain `release-standards.tf` and opt-in examples for public
repositories only. Do not extend these requirements to private repositories by
buying a plan or to workflows that have not landed.

Existing review/security rules remain in force. Physical hardware, real
credentials/streams and production access are not implied by unit tests or builds.

The release engine/client are vendored from `victron-venus/venus-os-ci-toolkit`.
They are excluded from consumer-specific formatting/type policy. Application
release workflows run the mandatory Release tooling contracts job; validation-only
projects receive the local client, whose contracts run in the toolkit. Update the toolkit source, then run
`python3 scripts/install_release.py /path/to/consumer` from the toolkit checkout;
add `--check` to detect drift without writing files. The installer is not vendored
into consumer repositories.

References: [GitHub schedules](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#schedule),
[protected environments](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments),
[artifact provenance](https://docs.github.com/en/rest/actions/artifacts).
