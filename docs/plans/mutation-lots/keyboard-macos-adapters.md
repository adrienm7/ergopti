# Mutation lot: keyboard-macos-adapters

Karabiner files, key remapping and its runtime. Branch `mutation/keyboard-macos-adapters-tests`. Tests: macos. Rules: [README.md](README.md).

## State of the work

On 27 December, 00:00 (Paris). The tests of every file below are on this branch. « Own judge »
means that every mutant was judged against the new tests alone, by applying the tool's own mutants:
the official run, with all the tests of the lot, is under way and decides.

| Files                                                                                                                         | State                                                         |
| ----------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------- |
| `runtime/`: `artifact_fetch`, `vhid_update`, `install`, `deploy_pacing`, `launcher_identity_diagnostic`, `custody_diagnostic` | own judge: 1,721 judged, none alive but 18 listed equivalents |
| `runtime/`: `owner`, `owner_ports`, `activation`, `approval_watch`, `guardian_notice`, `vhid`, `token_reuse`, `manifest`      | tests written, being judged                                   |
| `karabiner/`: `ke_variables`, `lease_contract`, `lease_helper`, `lease_memory_snapshot`, `ke_paths`                           | tests written, being judged                                   |
| `runtime/managed_rule_removal`, `karabiner/ke_lifecycle`, `karabiner/coexistence`                                             | tests written, being judged                                   |
| `system_switcher_*`, `capsword_*`, `one_shot_shift`, `event_tap_gate`, `connected_keyboards`, `system_layout`                 | tests written, being judged                                   |
| `karabiner/lease_controller`                                                                                                  | under way, section by section                                 |

What is left: the official run of every file, the equivalents in the configuration (each one
reviewed), then this page and its TSV removed.

Bug fixed: a refusal of an unexpected shape left the runtime install and repair without an answer
(`runtime/install.lua`).

To resume: read the survivors with the official run, a few files at a time, then write what is missing:

```bash
npm run test:mutation-drivers -- tools/mutation/modules/keyboard-macos-adapters.mutation.json \
  --file='packages/features/keyboard/src/macos/adapters/runtime/*.lua' --report=/tmp/runtime.json
```

The first run measures the coverage of 1,810 test files, about an hour on four cores. Any JSON,
TOML or TSV changed in the checkout throws it away, and the commit hook changes the site's count of
test files: measure in a second clone and bring only the `.lua` files there.

## Work to do

Measured in a non-root copy, with the test folders of the configuration (those whose tests name a
keyboard adapter or engine module), not the whole suite: before writing a test for a survivor, check
that no test elsewhere already kills it. « sample » is one mutant in eight (`--shard=1/8`): its
survivor count is about an eighth of the file's. « full » is every mutant of the file (« not run » ones were
cut off by the end of the session; the others are all judged). No mutant of
the sample is out of the tests' reach: the lines run, the assertions are missing. The survivors are
in [keyboard-macos-adapters.survivors.tsv](keyboard-macos-adapters.survivors.tsv).

| File                                       | Run               | Judged | Score | Survivors | No test reaches |
| ------------------------------------------ | ----------------- | -----: | ----: | --------: | --------------: |
| `runtime/managed_rule_removal.lua`         | full              |    720 |  63 % |       265 |               0 |
| `karabiner/lease_controller.lua`           | sample            |    329 |  62 % |       125 |               0 |
| `karabiner/ke_variables.lua`               | sample            |    119 |  47 % |        63 |               0 |
| `one_shot_shift.lua`                       | full              |    169 |  73 % |        45 |               0 |
| `capsword_keys.lua`                        | full              |    110 |  66 % |        37 |               0 |
| `event_tap_gate.lua`                       | full (47 not run) |    124 |  73 % |        33 |               0 |
| `karabiner/ke_lifecycle.lua`               | sample            |     53 |  43 % |        30 |               0 |
| `runtime/owner.lua`                        | sample            |     78 |  73 % |        21 |               0 |
| `system_switcher_sampler.lua`              | sample            |     50 |  60 % |        20 |               0 |
| `runtime/artifact_fetch.lua`               | sample            |     50 |  64 % |        18 |               0 |
| `runtime/launcher_identity_diagnostic.lua` | sample            |     36 |  58 % |        15 |               0 |
| `system_switcher_input.lua`                | sample            |     71 |  80 % |        14 |               0 |
| `karabiner/lease_helper.lua`               | sample            |     27 |  52 % |        13 |               0 |
| `runtime/vhid_update.lua`                  | sample            |     41 |  71 % |        12 |               0 |
| `runtime/install.lua`                      | sample            |     52 |  83 % |         9 |               0 |
| `runtime/activation.lua`                   | sample            |     27 |  67 % |         9 |               0 |
| `runtime/custody_diagnostic.lua`           | sample            |     32 |  75 % |         8 |               0 |
| `system_switcher_runtime.lua`              | sample            |      7 |   0 % |         7 |               0 |
| `capsword_touch.lua`                       | sample            |     15 |  53 % |         7 |               0 |
| `runtime/vhid.lua`                         | sample            |     16 |  69 % |         5 |               0 |
| `connected_keyboards.lua`                  | sample            |      8 |  50 % |         4 |               0 |
| `runtime/owner_ports.lua`                  | sample            |      7 |  57 % |         3 |               0 |
| `runtime/approval_watch.lua`               | sample            |     12 |  75 % |         3 |               0 |
| `karabiner/lease_contract.lua`             | sample            |     28 |  89 % |         3 |               0 |
| `runtime/manifest.lua`                     | sample            |     23 |  91 % |         2 |               0 |
| `runtime/guardian_notice.lua`              | sample            |     12 |  83 % |         2 |               0 |
| `runtime/deploy_pacing.lua`                | sample            |      4 |  50 % |         2 |               0 |
| `karabiner/ke_paths.lua`                   | sample            |      8 |  75 % |         2 |               0 |
| `karabiner/coexistence.lua`                | sample            |     16 |  88 % |         2 |               0 |
| `runtime/token_reuse.lua`                  | sample            |      3 |  67 % |         1 |               0 |
| `karabiner/lease_memory_snapshot.lua`      | sample            |      5 |  80 % |         1 |               0 |

Total: 2252 judged, score 65.3 %, 781 survivors, 0 no test reaches, 47 not run.

When measuring again, write `--report` files outside the checkout: the tool counts an untracked
JSON file as test data and measures every test's coverage again.

Across files, three kinds of survivor recur: a removed or blanked log line (assert the variant and
the message's facts through the logger port), a dropped or emptied refusal reason (assert the second
return value), and an `or` turned `and` in a chain of guards (one refused input per operand).

### Tasks, one agent each

Paths of sources are under `{keyboard.package}/src/macos/adapters/`, of tests under `{ergoptia.macos}/tests/unit/`.
Each agent writes new test files only.

**1. Lease controller** — `karabiner/lease_controller.lua`; new `keyboard/engine/lease_controller/test_controller_*.lua`;
imitate `keyboard/engine/lease/test_controller_activation.lua`.

- Generation timers (heartbeat, fallback retry): armed, released and refused when the timer port answers a non-table, or fires before it is armed.
- Heartbeat transport failures are counted and end the generation at their limit.
- Queued and merged commands call every callback once, with success and reason, and leave no queued command.
- Settling a stopping generation refuses with « generation-stopping ».
- A raw task handle without `isSettled`/`onSettled`, or already settled, is refused or settled at once.
- Refusals to allocate a token or find the helper, and a detached fallback's nonzero exit, are logged and end the lease.

**2. Karabiner variables and lease data** — `karabiner/ke_variables.lua`, `lease_contract.lua`, `lease_helper.lua`, `lease_memory_snapshot.lua`, `ke_paths.lua`;
new `keyboard/engine/ke_lifecycle/test_ke_variables_*.lua` and `keyboard/engine/lease/test_helper_*.lua`;
imitate `keyboard/engine/ke_lifecycle/test_ke_variables_serialized_batches.lua`, `keyboard/engine/lease/test_contract.lua`, `test_memory_snapshot.lua`.

- Invalid names, values and tokens are refused one operand at a time.
- Writer fence: timers canceled, poisoned settlements released with their reason, a late writer changes nothing.
- A refused child start answers its reason and leaves no active or pending batch.
- Batches coalesce only for the same token; logical revisions start at zero.
- Helper path: each refusal answers its own message (developer runtime, bundle, exported path and identity, numbers above the exact float range).

**3. Lifecycle and rule removal** — `karabiner/ke_lifecycle.lua`, `karabiner/coexistence.lua`, `runtime/managed_rule_removal.lua`;
new `keyboard/engine/ke_lifecycle/test_lifecycle_*.lua`, `keyboard/engine/lifecycle/test_rule_removal_*.lua`;
imitate `keyboard/engine/lifecycle/test_managed_rule_removal.lua`, `keyboard/test_karabiner_coexistence.lua`.

- Ready notification: pending while cooling down, sent once, for the expected token only, with its retry and timers cleared.
- Lease status errors are logged once; snapshots without phase or token give nothing.
- Every character the process pattern must escape.
- `karabiner.json` parsing: each malformed shape (escapes, surrogates, control bytes, profile or rule not an object) names its position and leaves the file untouched.
- « unchanged » removes zero rules; each backup gets its own name; an unreadable status refuses before writing.

**4. Owned runtime owner** — `runtime/owner.lua`, `owner_ports.lua`, `activation.lua`, `approval_watch.lua`, `guardian_notice.lua`, `vhid.lua`, `token_reuse.lua`, `manifest.lua`;
new `keyboard/engine/runtime_owner/test_owner_*.lua`;
imitate `keyboard/engine/runtime_owner/test_lifecycle.lua`, `keyboard/engine/test_runtime_activation.lua`, `test_runtime_manifest.lua`.

- State table: second initialization, release, start, stop and capture refused in each wrong state, with the value returned.
- Callbacks that raise (start, ready, stop observer) are logged and do not stop the owner.
- Each missing port is named; a late close of another owner is ignored.
- Driver report parsing: absent, unreadable, wrong team, too old, each with its explanation.
- Manifest revision and « and N more » wording at one and two missing entries.

**5. Fetch, install and diagnostics** — `runtime/artifact_fetch.lua`, `vhid_update.lua`, `install.lua`, `deploy_pacing.lua`, `launcher_identity_diagnostic.lua`, `custody_diagnostic.lua`;
new `keyboard/engine/runtime_artifact_fetch/test_fetch_*.lua`, `keyboard/engine/runtime_install/test_install_*.lua`, `keyboard/test_*_diagnostic_*.lua`;
imitate `keyboard/engine/runtime_artifact_fetch/test_runtime_artifact_fetch.lua`, `keyboard/engine/test_runtime_vhid_update.lua`, `keyboard/test_custody_diagnostic.lua`.

- The exact argument vector of every system command (rm, curl, stat, shasum, osascript) as the process port receives it.
- Each failure answers its reason and a detail naming the command, exit code and trimmed stderr.
- Archive listing refusals: absolute path, `..`, outside the helper, count mismatch.
- Timeouts and quiet delays at their boundary.
- Launcher place and custody verdicts (translocated, home, ACL, writable by group or others), and the diagnostic runs once.

**6. Input adapters** — `system_switcher_input.lua`, `system_switcher_runtime.lua`, `system_switcher_sampler.lua`, `capsword_keys.lua`, `capsword_touch.lua`, `one_shot_shift.lua`, `event_tap_gate.lua`, `connected_keyboards.lua`, `system_layout.lua`;
new `platform/input/synthetic_input/test_system_switcher_*.lua`, `platform/input/keyboard/test_capsword_*.lua`, `test_connected_keyboards_*.lua`;
imitate `platform/input/synthetic_input/test_system_switcher_input.lua`, `test_one_shot_shift.lua`, `platform/input/keyboard/test_event_tap_gate.lua`, `{ergoptia.macos}/tests/support/capsword_watcher_harness.lua`.

- `system_switcher_runtime.lua` has no assertion at all: path from the launcher variable, bundle layout, regular file, 65 bytes of lower-case hex with its newline.
- Sampler: each malformed frame or receipt field, held keys, executable identity and size limit.
- Switcher: refused while active or checking, lease or tap lost mid-gesture.
- CapsWord: ignored function keys and sentinels, Option against AltGr, watchers released when start or scheduling fails.
- One-shot Shift: deleting keys, shortcuts and non-text keys end it; the gate's order and disabled native taps.

No bug is confirmed by the measurement.

## Files and number of mutants

The number of possible changes the tool lists in each file; nothing says yet how
many the tests notice.

| File                                                                                     | Mutants |
| ---------------------------------------------------------------------------------------- | ------: |
| `packages/features/keyboard/src/macos/adapters/karabiner/lease_controller.lua`           |    2632 |
| `packages/features/keyboard/src/macos/adapters/karabiner/ke_variables.lua`               |     953 |
| `packages/features/keyboard/src/macos/adapters/runtime/managed_rule_removal.lua`         |     720 |
| `packages/features/keyboard/src/macos/adapters/runtime/owner.lua`                        |     624 |
| `packages/features/keyboard/src/macos/adapters/system_switcher_input.lua`                |     568 |
| `packages/features/keyboard/src/macos/adapters/karabiner/ke_lifecycle.lua`               |     423 |
| `packages/features/keyboard/src/macos/adapters/runtime/install.lua`                      |     423 |
| `packages/features/keyboard/src/macos/adapters/runtime/artifact_fetch.lua`               |     396 |
| `packages/features/keyboard/src/macos/adapters/system_switcher_sampler.lua`              |     396 |
| `packages/features/keyboard/src/macos/adapters/runtime/vhid_update.lua`                  |     326 |
| `packages/features/keyboard/src/macos/adapters/runtime/launcher_identity_diagnostic.lua` |     285 |
| `packages/features/keyboard/src/macos/adapters/runtime/custody_diagnostic.lua`           |     260 |
| `packages/features/keyboard/src/macos/adapters/karabiner/lease_contract.lua`             |     225 |
| `packages/features/keyboard/src/macos/adapters/karabiner/lease_helper.lua`               |     215 |
| `packages/features/keyboard/src/macos/adapters/runtime/activation.lua`                   |     210 |
| `packages/features/keyboard/src/macos/adapters/runtime/manifest.lua`                     |     187 |
| `packages/features/keyboard/src/macos/adapters/event_tap_gate.lua`                       |     171 |
| `packages/features/keyboard/src/macos/adapters/one_shot_shift.lua`                       |     169 |
| `packages/features/keyboard/src/macos/adapters/karabiner/coexistence.lua`                |     129 |
| `packages/features/keyboard/src/macos/adapters/runtime/vhid.lua`                         |     127 |
| `packages/features/keyboard/src/macos/adapters/capsword_touch.lua`                       |     116 |
| `packages/features/keyboard/src/macos/adapters/capsword_keys.lua`                        |     110 |
| `packages/features/keyboard/src/macos/adapters/runtime/approval_watch.lua`               |     100 |
| `packages/features/keyboard/src/macos/adapters/runtime/guardian_notice.lua`              |      92 |
| `packages/features/keyboard/src/macos/adapters/connected_keyboards.lua`                  |      70 |
| `packages/features/keyboard/src/macos/adapters/karabiner/ke_paths.lua`                   |      67 |
| `packages/features/keyboard/src/macos/adapters/system_switcher_runtime.lua`              |      55 |
| `packages/features/keyboard/src/macos/adapters/runtime/owner_ports.lua`                  |      50 |
| `packages/features/keyboard/src/macos/adapters/karabiner/lease_memory_snapshot.lua`      |      40 |
| `packages/features/keyboard/src/macos/adapters/runtime/deploy_pacing.lua`                |      31 |
| `packages/features/keyboard/src/macos/adapters/runtime/token_reuse.lua`                  |      30 |
| `packages/features/keyboard/src/macos/adapters/system_layout.lua`                        |       3 |
