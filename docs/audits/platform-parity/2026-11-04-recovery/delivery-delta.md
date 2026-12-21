# Delivery applicability overlay

> Raw evidence this file linked was removed in the documentation cleanup of 2026-12-21; recover it with `git show 6d46dc93:<path>`.

Audited runtime source: `3a680d9f530a9af686fccc16d3f7611ec7fb034c`. Initial reviewed delivery base: `6d3c8ac5e2993a36c4ee0a1a67dfa3b207318edf`. Final reviewed base: `8eb5378b125b282c56284625f0b4459d4cdd1383`.

Dev advanced by 15 commits during the revision-pinned proof/gate execution. The audit commit was rebased, preserving incoming code and TODO work. Independent immutable Git reviews for [Windows](delivery-delta-windows.md), [macOS](delivery-delta-macos.md) and [Linux/shared](delivery-delta-linux.md) retain **all 17 finding mechanisms**. No old native receipt is relabeled as a replay on the new revision. Root independently checked the complete Linux/shared implementation trees (Git tree identities); the Windows change is the runtime-move loop rather than the causal locator/recovery helpers. macOS migration/updater/coordinator/bootstrap causal blobs are unchanged.

## Superseded behavior and added scope

- **Windows Ollama is now inside the root:** `%LOCALAPPDATA%\Ergopti\ollama`. The audit snapshot’s protected sibling/direct-LocalAppData-only rationale is historical. Two previous sibling names migrate in declared order with the existing collision owner. New trusted-parent/ACL/handle admission is an added native ownership surface, not newly qualified by this delta.
- **macOS runtime approval now has added automation:** an install offer and driver-approval observer can open Settings, inspect activation and request reload. The embedded engine presents the application name in permissions. These changes do not fence initial migration or reconcile a chosen-release worker after refused exit. The new observer/provisioning/native build ownership is outside the original dry-pass coverage.
- **Two original local gate failures were repaired upstream:** the owned-runtime registry now names `installer`; the install-acceptance workflow no longer widens the closed permission set. Their historical red receipts remain correct for source `3a680d9`. Current targeted reruns determine delivery status; these are upstream changes, not fixes authored by this audit.
- The feature inventories were regenerated upstream through their owner. The delivery retains those bytes and checks current drift instead of restoring the older snapshot. No Linux migration/updater/path behavior changed.

The [capability JSON/table](capabilities.md) remains explicitly pinned to the source audited; its rendered delivery note points here before those rows are applied to a newer branch. The corresponding resolved CI-validation TODOs are retired only after current targeted reruns pass. The original 571-check suite was not repeated across all new native build changes: delivery adds proportional targeted checks plus a new exact-head all-OS hosted preflight. That is not a qualification of every newly introduced owner or a claim that every product feature has now been audited.

## Four follow-on commits through 8eb5378

After the three OS delta reviews, four further commits changed 21 paths in the native runtime download/provision/build/pin flow and its tests/documentation, plus a sealed Windows cohort reference. Root rechecked the same complete Linux/shared trees and all 11 macOS causal/bootstrap blobs against `8eb5378`: identities still match the audited source. Windows migration/updater causal source and path declarations did not change in this follow-on delta. The only shared timing changes remove two Mac native package-helper timing declarations; they do not alter updater installation budgets. All 17 findings therefore retain source applicability, with the same native exclusions.

Current native provision now installs pqrs’ driver package from the verified download rather than the sealed helper payload; the runtime artifact is pinned to `16.3.0-ergopti.3`. Do not apply the earlier 6d3c8ac helper-location description as current provision architecture. This additional native provisioning/approval/build flow is not qualified by the original migration/updater dry passes. The historical OS-specific delta documents retain their exact reviewed checkpoint; this addendum is the later applicability review, not a native replay.
