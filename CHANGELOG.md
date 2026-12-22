# Changelog

## [0.1.1] - Unreleased

- Bound each remote OCR readiness read on its own instead of sharing one ten-second purse with every read before it, and take the screen origin from the admitted frame instead of a second read: a hosted simulator that answers four reads in 0.3 seconds and one in 9.5 now admits the gesture, while a single read that reaches the bound still fails at its own stage and the gesture must follow the read that admitted it.

- Repeat a failing Recovery attempt's explanation on the job log, before the packet is assembled: one closed-vocabulary summary naming the failed command and its primary error, then at most 80 lines and 16 KiB of that command's stdout and stderr, so a stalled artifact upload can no longer leave a red run that says nothing.

- Permit one bounded second OCR activation only when the first left no trace — the exact switch still reads `0`, its admitted frame is unmoved and its pixels are identical — and only after a reversible scroll canary proves the input channel delivers events; refusal keeps the existing single-activation failure, the canary can cancel a retry but never authorise one, and every outcome is recorded.

- Admit Recovery's `DOCPicker.actionButton` by a freshly re-read frame instead of native hit testing, because `isHittable` raises `Activation point invalid and no suggested hit points based on element frame` for the remote picker instead of answering; an inadmissible frame stays pending, and the single tap lands at the centre of the re-read frame.

- Order the Recovery journey's three test limits so the controller's 1,320-second command cap sits 120 seconds above Xcode's 1,200-second maximum instead of 60 seconds above it; the case's own allowance rises to 1,140 seconds, both above the 920-second journey a slow hosted host produced.

- Complete phase-bounded resource admission before starting a Recovery command's existing execution allowance, preserving cleanup reserves, resource checks and all numeric limits.

- Handle the exact keyboard introduction if it appears while waiting for a typed name, retaining one Continue action, one native input and the original input deadline.

- Select Recovery's Save to Files action through its exact system cell, with unique, enabled and hittable checks plus one tap inside a shared 30-second window; avoid the broad duplicate-label query and reject late results.

- Allow one bounded Simulator shutdown before Recovery result collection to finish within the existing collection deadline, retaining all state, resource and cleanup checks.

- Give the single Recovery Photos authorization command the same bounded cold-start allowance as app installation, retaining the original startup deadline, resource checks and cleanup reserve.
- Request name-field focus once after the sheet finishes appearing, and wait for the software keyboard during bounded autofocus setup before native input.

- Keep a Save-to-Files control that the sheet has already replaced from ending the journey: a control whose match vanished is reported as a bounded assertion, and the Browse action reclassifies the navigation state instead of acting on a stale classification.
- Match name-field readiness to the interaction: keep live hit testing for tap-based entry, and use unique native input plus exact echo for the already-autofocused field without an unused coordinate hit query. Retain the keyboard setup and input deadlines.
- Validate the absolute runtime-readiness deadline during evidence retention so floating-point subtraction cannot reject a successful Recovery run, while retaining the 30-second bound and late-result rejection.
- Bind export-return checks to the snapshot-selected home's stable accessibility ID in Recovery and RC, retaining unique identity, overlay rejection, one live interaction check and the 30-second deadline.
- Capture the newly created Files folder through XCTest's unique `element` resolution without a separate owner-count query. Keep the ten-second deadline and exact title checks; missing or ambiguous owners fail instead of being treated as a pending title.
- Observe the newly created Files folder through its unique navigation bar and exact direct title in Recovery and RC, retaining the ten-second deadline, duplicate rejection and all folder assertions. Keep live interaction checks for filename input and Save; retain the last returned title count if a later observation fails.
- Select each OCR switch with one left-to-right drag inside its verified frame, checking both resolved endpoints and retaining the existing selection deadline.
- Reuse one bounded application snapshot for exact name-field readiness and handle a recognized late keyboard introduction without querying it again, retaining the setup/input deadlines and single-action guards.
- Resolve the uniquely recognized keyboard introduction and Continue button with short-circuit queries, retaining exact recognition, native hit testing, one tap and the existing setup/input deadlines.
- Start the StoreKit reset observation window after session preparation, retaining the five-second limit and fresh checks of both transaction sources; record preparation phases for cold-service diagnostics.
- Select the exact Recovery backup through unique typed Files scopes, with readiness and one direct tap inside the same ten-second window; retain replacement confirmation and all restored-content checks.
- Give Recovery's cold keyboard setup one 30-second window, then type once into the already-autofocused name field and verify its exact echo within a separate ten-second window; retain mismatch diagnostics and verify successive home, room and item creation through relaunch.
- Publish runner bridge messages with atomic exclusive rename, avoiding a temporary-link cleanup race while retaining overwrite refusal and strict collector metadata checks.
- Seed the exact recovery receipt through PhotoKit in the owned test runner, with a byte-preserving resource, one bounded creation and linked seed/isolation evidence before opening the system Photos picker.
- Filter native diagnostic queries to recognized signal candidates before serialization, preserving the existing sanitizer, byte limits and cleanup requirements.
- Bound passive StoreKit approval/refund observation to one ten-second monotonic window after a hosted approval arrived beyond the former five-second allowance; reject late matches and propagate cancellation without refreshing entitlements.
- Update related CI action pins together and group future Dependabot action updates.
- Collect bounded, redacted native diagnostics when Recovery device setup fails before UI execution, preserving the original failure and cleanup evidence.
- Keep the bounded diagnostic window when device-command cleanup overruns its deadline, recording the actual duration, clipping and clock-validation stage without changing command limits or failure status.
- Start OCR readiness observation on the first waiter run-loop turn, preserving its ten-second allowance and nested-query cancellation.
- Keep OCR selection controls separate from their visible labels and check the full control frame before activation without changing selection deadlines.
- Allow up to 90 seconds for the first system Photos presentation after an observed delayed load, with immediate serialized probes, no renewed deadline and late-result rejection inside the existing overall test limits. Space unsuccessful probes by one second to reduce repeated accessibility work during presentation.
- Record bounded Recovery resource-scan wall and controller CPU costs without changing resource checks, command deadlines or cleanup.
- Handle the identified iOS keyboard introduction before querying the covered name field, retaining one real Continue action and a bounded check for a unique, interactive field.
- Observe Files inline-folder rename and Save dismissal through live queries, retaining the ten-second deadline, exact destination-folder checks and exported-byte verification.
- Share immediate, bounded dismissal queries across OCR, item editors, name entry, privacy and Files tests, preserving the original ten-second limit and rejecting late or failed observations.

### Upgrade

Install over 0.1.0 in place; nothing migrates. This release changes the repository's validation
harness, CI workflows and release tooling, and leaves the app sources, the inventory manifest and the
backup format at schema version 1, so existing inventories, original files and 0.1.0 backups open and
restore unchanged. The marketing version is now assigned from `VERSION` when the project is generated
instead of being written as a literal in `project.yml`, so an installed build still reports the
released version.

### Security

No change to the app's exposed surface: no new entitlement, network endpoint, Keychain use or data
handling, and Pro is still verified by StoreKit on the device. Two harness changes touch what leaves a
runner: a failing recovery attempt now repeats a bounded excerpt of its own simulator test output on
the job log, and that excerpt is test output only — the uploaded packet remains the authoritative
evidence — while the recovery archive keeps its 14-day retention and its byte caps.

## [0.1.0] - development preview

### Added

- Build same-repository PR Simulator candidates on GitHub-hosted macOS, with verified tested-tree identity and payload provenance, without publishing a release.
- Add an offline English and Russian privacy/support page from the main screen, available without Pro. It explains local data, deletion, sharing, backups and public support, with optional links to published preview documents.
- English and Russian UI, accessibility text, errors, permission text and report captions selected automatically from iOS language preferences.
- Russian receipt/label OCR suggestions, regional display formatting and separate translated CSV output while machine CSV and backups retain their stable formats.

- Native iOS room/item inventory with photo import, receipt/label attachments and explicit OCR review.
- Local manifests and originals with checksums, atomic saves and validated backup restore.
- PDF, CSV and original-file report packages; Free users retain viewing, basic export and restore.
- StoreKit 2 non-consumable Pro flow and a local USD 19.99 test configuration.
- Core regression tests, Simulator/app validation, CodeQL and gated unsigned preview packaging.
- Pro batch image import with per-file outcomes and retry of failed files only.
- Pro custom PDFs with room selection and optional serial numbers, purchase details, notes and attachment paths.

This entry describes development scope, not a completed App Store publication.
Production StoreKit configuration, device signing, Apple agreements, real-device
acceptance and App Review remain separate requirements.

### Fixed

- Give the final owned Simulator state query a bounded 26-second work allowance while retaining the outer deadline and mandatory cleanup proof.
- Observe Recovery OCR selection immediately from one bounded snapshot after a single tap, avoiding delayed and repeated accessibility queries.
- Bound backup-file reads before restoration, reject non-regular inputs, and keep cancelling the file picker silent.
- Align automatic Simulator selection with the active SDK and support explicit runtime pins.
- Stop before UI tests when app unit tests fail, preserving separate result bundles for both required phases.
- Reduce CSV share-sheet accessibility queries within the existing deadline and retain Files tap diagnostics when readiness fails.
- Capture Photos and Files diagnostics from one immutable application snapshot so a dismissed picker cannot fail the test during diagnostic reads.
- Check actual toolbar buttons during Recovery OCR selection instead of treating transparent full-screen toolbar containers as obstructions.
- Select Recovery export actions by unique visible titles when native menus omit accessibility identifiers, and keep full snapshot diagnostics within their byte budget using compact JSON.
- Recognize Files locations by their exact visible navigation titles and retain remote-picker diagnostics when application snapshots omit them.
- Support Files' inline new-folder editor while preserving exact folder-name and save checks.
- Recognize Files folder titles exposed as action-menu buttons without activating the title menu.
- Select the actual Restore backup button when the system alert exposes a duplicate accessibility wrapper.
- Scope Recovery field and purpose lookups to their native control types and stop querying a failed purpose selection after its wait has expired.
- Calibrate Recovery test and acknowledgement budgets within the existing 30-minute attempt, preserving resource checks, late-result rejection and cleanup reserves.
- Avoid starting app-level inventory and purchase stores inside hosted unit tests.
- Accept Files metadata-only change times after opening a saved backup while preserving content, identity and collection-stability checks.
- Give the active Recovery test's xcresult staging a 512 MiB allowance within the existing 1 GiB output cap, while retaining 192 MiB final-result limits; keep all explicit checkpoint evidence and let Xcode discard automatic system diagnostics only after success.
- Poll discovery subprocesses while their streams remain open and retain buffered failure diagnostics within the existing deadlines.
- Complete the selected Simulator runtime's cache preparation within the existing hosted preflight deadline before starting Recovery.
- Allow a several-minute first Simulator boot within the existing Recovery startup budget, preserving one attempt, complete resource accounting and required cleanup.
- Give the single Recovery photo import bounded headroom inside the existing startup deadline, preserving exact fixture binding and full terminal accounting without retrying the seed.
- Keep Recovery collector callbacks intact when the native child finishes during resource accounting, while preserving child supervision and the final complete resource check.
- Account for disappearing children only inside the active, identity-bound XCTest result; keep unrelated output and finalized results strict.
- Reuse one OCR state and geometry snapshot before the single switch activation, preserving the ten-second readiness deadline and explicit hittability check.
- Allow the system Photos picker to finish its first presentation within one 30-second appearance window, rejecting late results without relaunching the picker or relaxing fixture checks.
- Keep real StoreKit and ordinary UI tests on Xcode 26.4.1 / iOS 26.2 / iPhone 16e, while requiring Recovery on Xcode 27.1 / iOS 27.0 / iPhone 17 and building previews with Xcode 27.1; retain supported Swift CodeQL analysis on Xcode 26.4.1.
- Unsigned Release previews omit build-machine paths and code-coverage data; packaging rejects app payloads that retain them.
- PDF fonts preserve exact Cyrillic text for copying and searching, including the letter к.

- Singular inventory counts and word-aware PDF line wrapping.
- Removed unsupported Open In document-editor registration; restore remains available through the in-app Files picker.
- Preview/OCR errors no longer promise that a missing or damaged original can be exported.
- Entitlement refresh ordering prevents an older scan from replacing a newer result.

### Upgrade

This is the initial development preview. Preserve a `.roominventory` backup before
changing builds or uninstalling. Storage currently permits 80 MiB of originals per
inventory. When a regular original filename has conflicting bytes, restoration
preserves the old file and remaps only the recovered attachment. Home, room and
item identities remain unchanged. Unreferenced originals are not automatically deleted.

### Security

Backups and report packages are not encrypted and can contain original photo
metadata. Share them only with intended recipients. The repository checks paths,
sizes and SHA-256 integrity and rejects symlink originals. No device-signing keys,
personal inventories or real purchase records belong in public fixtures or releases.
