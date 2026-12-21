# Delivery and native qualification limits

> Raw evidence this file linked was removed in the documentation cleanup of 2026-12-21; recover it with `git show 6d46dc93:<path>`.

The feature audit remains pinned to `7aecd9a25b35efdcff68898919506dc2f6fd02d0`. The four isolated worktrees were retired cleanly after the sequential reviews. Upstream development continued during validation; the audit was rebased without discarding its Accessibility, field-run, runtime-helper, protocol or CI changes. All 496 retained source claims across 167 paths still match the audited commit; current claimed production files are unchanged. TODO drift is expected integration work.

The final integration replay runs all 33 decisive archived programs against the current checkout, after the upstream changes, using private staging and synthetic data. Receipt. Each log records the actual outcome. This does not upgrade Windows source assertions or native-shaped Lua ports into native desktop receiving. Initial local selected gates passed, including 572 JS checks; incoming Accessibility tests passed 30 cases and field-run checks passed 17 cases. The final selected gates are run again before this delivery commit.

## Source-bound CI attempts

- [Preflight 42010013528](https://github.com/adrienm7/ergopti/actions/runs/42010013528), source `eb302b29cd225f79c4b0003031c53666896dd8b5`: completed with Alpine and a macOS native-client preparation refusing after `curl` exit 28 against Lua's download host. Their dependent verdicts remained red. No missing native receipt was promoted to passing.
- [Preflight 42014901978](https://github.com/adrienm7/ergopti/actions/runs/42014901978), source `96909dbd7bbb9cbc80bfc20ede4d1b2461bf5ad7`: first attempt refused Fedora's Lua download and a native macOS keyboard-source fixture. That fixture's selection deadline/cleanup-unavailable symptom also exists in the recorded baseline run. The second attempt passes Fedora and the Intel XCTest cell, then the macOS app build hits another `curl` exit 28 during dependency acquisition. The retry ultimately validates the Linux stages and records 106 successful latest job results; the macOS download refusal and its dependent verdicts keep the run red. The complete public run owns its eventual verdict; this report does not declare it green.
- The normal latest-attempt jobs endpoint returns HTTP 502 during the retry. Reading every page with `filter=all` and selecting the newest `(run_attempt,id)` for each job name shows the actual successful retry and remaining stages. An observer failure is not a failed product test, nor evidence of a pass.

The upstream change `50785450e68f8cd5aeaf5bf6c6d895196cd67d90` adds Debian's byte-identical, SHA-256-pinned Lua archive as a fallback for the Linux distro builder. It is preserved. At upstream `bce0b58b221a6dfed5f7ab959ba36a618c75f91e`, macOS `tools/build/bundle-macos-luasocket.sh` still reads the primary Lua URL and fetches it with one bounded `curl`, without consuming that new mirror. At upstream `bce0b58b221a6dfed5f7ab959ba36a618c75f91e`, the failed app build stops immediately after keyboard-layout registry bundling: `build_macos_app.sh` calls `bundle-macos-luasocket.sh` before icons and signing, and that script fetches the primary Lua archive first, then a LuaSocket archive. Its quiet download log does not directly identify which of these two requests timed out. The earlier macOS native-client failure explicitly names `www.lua.org`; that hostname is not asserted as directly observed for this later app-build timeout. Track this cross-OS acquisition difference separately from the 20 feature findings; a future fix must preserve the exact archive digest and truthful failure reporting.

## Delivery policy

The usual workflow asks for a green all-OS preflight. Full native qualification was not obtained in these attempts. The later [maintainer workflow decision](../../../memory/maintainer-decisions.md) explicitly says: "partial work is delivered into dev after the feasible container or CI work, with native or device gaps documented here rather than holding a branch."

This delivery uses that exception for the documented native/prerequisite gaps. The user's explicit authorization to push `dev` remains in force. The audit changes documentation, retained evidence and audit-only validators; it does not modify production feature behavior or weaken a test, timeout, source pin, receipt requirement or CI workflow. Native CI continues independently. Its failures and pending work remain visible, and do not close any parity TODO or certify global exhaustiveness.

The CI review snapshot retains the actual run IDs, sources, retry outcomes and remaining refusal without rewriting historical receipts.

## Final upstream mirror integration

Before the authorized push, upstream `f4fa559` adds the pinned, byte-identical Debian Lua mirror to the macOS LuaSocket builder as well. That change and its source seal `814f6bc` are preserved. The genuine prerequisite test executes 123 dispatch/refusal controls over three physical path prefixes with zero skips; output. The 496 source-claim check and canonical validation still pass after this rebase. The three audited modules' claimed production bytes remain unchanged.

The historical failed CI attempts predate this macOS mirror fix. Their conclusions are not rewritten. A successful current-source macOS build/launch remains a qualification task; source integration and fixture controls alone do not certify it. The last complete local selected-gate run passes all 572 JS checks on the integrated `bce0b58` code, with the subsequent mirror change covered by its targeted tests. These final prose/evidence updates do not change audit tools or production code.
