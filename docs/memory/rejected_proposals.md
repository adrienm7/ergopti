<!-- docs/memory/rejected_proposals.md -->

# Rejected proposals

These ideas were measured and rejected. Re-open one only when the named code,
constraint, or evidence has materially changed; re-measure before proposing it.

## Compilation reuse around MLX ownership test groups

Do not extend the registry-property compilation optimization to every MLX
ownership test group by analogy. A baseline/candidate/candidate/baseline trial
preserved all 49 cases but showed small, variable CPU differences and increased
sampled root-process peak working set from 8.7-8.9 MiB to 14.6-14.9 MiB.
Reconsider with a changed workload or evidence of a worthwhile tradeoff. See the
MLX test compilation experiment (`docs/audits/performance/hammerspoon/2026_09_09/mlx_test_compilation/report.md` at 49c62d77a1).

## Grouping metrics SQL rows into JSON only to decode them again

Do not replace the hourly/five-minute manifest row reader with grouped JSON
arrays decoded back into AHK Maps. On the real derived image, three paired
samples increased the two-helper cost from 924–938 ms to 1821–1855 ms despite
equivalent output. Reducing SQLite calls did not repay the extra AHK decoder.
Reconsider only with a pipeline that retains encoded output, or changed evidence.
See the candidate measurements (`docs/audits/performance/ahk/2026_09_09/candidate_clone/report.md` at 49c62d77a1).

## Serializing a readonly SQLite source instead of checking page reads

Do not replace the AHK reader's checked backup with `sqlite3_serialize(source)`.
The vendored implementation can return an allocated image containing zero-filled
pages after native read failures. An exclusive lock on a fixture's last page
made `SQLite_BackupInto` fail while direct serialization returned a nonzero handle.
Normal-output equality and lower copy latency did not detect this data-loss
path. The checked contiguous-buffer variant was separately rejected for growth
regressions below. See the clone experiment (`docs/audits/performance/ahk/2026_09_09/serialized_clone/report.md` at 49c62d77a1).

## File-backed reader clones as a direct latency shortcut

Do not replace the AHK memory-pager clone with ordinary checked backup into a
private file merely to accelerate refresh. Sequential memory/file/file/memory
processes on the 702390272-byte derived image gave six-sample clone medians of
1710 ms and 3503 ms respectively. Process memory fell sharply, but complete
opening and system-wide memory were not measured. Reconsider only with a changed
memory-pressure workload or publication design and fresh end-to-end evidence.
See the private-file clone experiment (`docs/audits/performance/ahk/2026_09_09/private_file_clone/report.md` at 49c62d77a1).

## Mapped reader sources as an already-validated clone optimization

Do not enable source mmap solely from the clone timing improvement. Six samples
per mode on the 702390272-byte derived image gave medians of 1190 ms without
mapping and 740 ms with mapping. However, a synthetic native last-page byte lock
refused ordinary backup while mapped backup succeeded with correct payload.
That is a changed refusal mechanism, not observed corruption and not established
fault equivalence. Reconsider only with mapped-I/O fault, parent publication and
concurrent source-replacement evidence; keep ordinary-read regression assertions.
See the mapped-source investigation (`docs/audits/performance/ahk/2026_09_13/mapped_clone/report.md` at 49c62d77a1).

## Stripping comments from the driver source to speed its parse

Do not build a comment-stripped source bundle for faster boots. Removing every
full-line comment and doc block from the 499 production `.ahk` files took the
source from 10.5 to 6.9 MB (35 %) and moved process-load parse from 806-881 ms
to 772 ms: about 8 %. Parsing is dominated by code, not comments, and the
compiled exe holds none. Reconsider only with evidence that code volume itself
fell.

## Typed disk caches for decoded boot data

Do not cache decoded JSON, the prefix index or hotstring rows in
`ConfigRegistryCodec` form by analogy with the registry cache. On the 125 KB menu
manifest in one process, `JsonParse` took 141 ms, encode 69 ms and decode 84 ms
for 202 KB, before the file read and the hash check that any invalidation needs,
so the best case is about 40 % at the price of a new invalidation contract. The
same manifest's real waste was a second decode, removed by sharing the root.
Remove duplicate work first. Layout tables are no better a target: of a 547 ms
`Ergopti layout registered` mark, `ErgoptiLayout_Init` took 137 ms and the
`.keylayout` parses 68 ms; the rest is native hotkey registration, which no cache
reaches. Reconsider only for one document whose decode costs several times the
codec's, with the invalidation proved.

## Trimming per-row work in the Windows hotstring registrars

Do not micro-optimize `CreateCaseSensitiveHotstrings`, `_HsCacheRegisterRows`
or `_HSE_IndexStarPrefixes` for boot time. Reading each option with one `Get`,
testing the two shift symbols with `InStr` instead of splitting the trigger, a
per-section option template cloned per row and reusing the prefix buckets were
replayed against the old code in one process on the 1,211 cached rows of a real
boot (about 170 ms a replay, identical registry fingerprints): the difference
stayed inside the replay's noise. The cost is spread over the objects every spec
needs (`HSE_Register` about 70 µs a spec: the Spec literal and the Meta copy
about 55 ms, the star-prefix index about 45 ms per 2,741 specs). Reconsider only
with a change to what a spec holds or how many specs a row registers.

## Building the remote AI catalogue on first use

Do not defer `_LLMRemote_LoadCatalog` past boot while the AI root is eager: it
decodes five documents (about 100 ms) even with the AI off, but
`LLM_Menu_LocalServersInit` needs `LLM_LOCAL_API_SERVERS` at readiness and the AI
submenu reads the providers. Reconsider if the AI submenu becomes deferred.

## Generated manifests at runtime

Do not replace checked-in `_generated/` feature manifests with a runtime TOML
read. The 2026-08-03 audit found consumers for every generated artifact; parsing
roughly 130 KB on every driver boot would trade 134 KB of committed output for
startup cost and undo ADR-002. See
the simplification audit (`docs/audits/2026-08-03-mise-en-commun-et-simplification.md, section "21-supprimer--_generated"` at 49c62d77a1).

## Native single-field dialogs as webviews

Do not replace every remaining native single-field dialog with a webview. A
host and bridge contract are more machinery than the small dialogs they
replace, and a webview window would then refuse without WebView2, since no
WebView window keeps a native fallback (maintainer decision 2026-11-21).
Reconsider only if several dialogs can share an existing host and measured UX
benefit outweighs that lifecycle surface.

## Contiguous SQLite clone buffers for incremental history growth

Do not replace the ordinary memory-pager clone with a deserialized contiguous
buffer, even when checked backup fills it. SQLite 3.50.4 limits each allocation
to 2147483391 bytes; raising the memdb logical size ceiling does not remove this
restriction. Its doubling growth strategy also retained 18995008 native bytes
versus 10181416 for the ordinary pager after a 1 MiB insert into the synthetic
8 MiB fixture. Initial copy savings do not establish safe incremental behavior.
The native growth guard reproduced the regression before restoring the original
runtime. See the clone investigation (`docs/audits/performance/ahk/2026_09_09/serialized_clone/report.md` at 49c62d77a1).

## File-size-driven module splitting

Do not split large driver files merely because of their line count. Several of
the largest files are cohesive walkers; arbitrary splits make shared-core work
harder without reducing behavioral complexity. Split around ownership or an
independently testable boundary instead.

## Skipping individual gate aliases

Do not omit an npm alias when adding a JS gate. The former advice to avoid
mirroring suite entries is obsolete: `test-npm-aliases-match-the-suite.cjs`
requires zero aliasless gates as well as zero aliases pointing at dark gates.
Add the suite entry and its `test:<name>` alias together, then run that parity
guard. Direct script invocation still works; the alias is a discoverability
contract, not a runtime requirement.

## One logical `mod` token

Do not collapse `ctrl` and `cmd` into one cross-platform modifier token. The
2026-08-03 measurement found that only 2 of 24 actions share that spelling; the
abstraction would conceal real per-OS behavior rather than remove duplication.

## Moving OS helpers out of adapters

Do not move native Hammerspoon helpers from `adapters/` into `lib/` merely for
folder symmetry. The `hs.*` purity boundary deliberately keeps native calls in
adapters, and the raw-line ratchet enforces it.

## Porting Windows to the shared Lua matcher

Do not make the Windows driver execute the shared Lua matcher. Windows shares
the behavior contract and cross-driver corpora, not a Lua runtime. The 2026-08-04
measurement found no production Lua in the Windows tree.

## Converting every source test to a behavioral test

Do not mass-convert source-introspection tests. Some protect boot paths and
structural guarantees unreachable by the runtime harness. Replace a meta-test
only when a behavioral test can demonstrably fail for the same root cause.

## General-purpose repository graph index

Do not add a CodeGraph, Graphify, GitNexus, or similar always-on index merely to
reduce agent context. The repository already exposes explicit manifests,
cross-driver contracts, targeted tests, routed memory, and targeted file/text
discovery; current graph products do not cover its AHK, Lua, and JavaScript
surfaces reliably enough to repay their index, MCP, maintenance, and
supply-chain cost. Reconsider only after measuring repeated cross-file discovery
as the dominant token cost and proving incremental, offline support for the
languages actually queried.

## Querying every pooled tooltip border before repositioning

Do not add an unconditional GetWindowRect allocation/query to avoid same-position
SetWindowPos calls on borrowed AHK borders. A fixed baseline/candidate/candidate/
baseline experiment lowered the same-position border median but did not show a
consistent complete-preparation gain; both moving-position candidate medians
were slower than both controls. One candidate run failed both unchanged p95
budgets. Desktop variation prevents assigning every stall to the query, but the
evidence does not justify shipping it. Reconsider only with a changed mechanism
and matched moving-position controls. See the
native border experiment (`docs/audits/performance/ahk/2026_09_08/border_position/report.md` at 49c62d77a1).

## Moving the Karabiner lease token out of the rule text

Do not try to stop lease recoveries from redeploying `karabiner.json` by keeping
one rule set and passing the fresh lease token through a variable. Karabiner's
`variable_if` conditions compare a variable only to a fixed value written in the
rule, so the token has to be in the rule text and every new token is a new file
(and a reload of every rule). A replay of the maintainer's 2026-10-19 log (28 of
33 deploys were recoveries) also showed that the deploy count falls only when
lease failures do. Recovery deploys instead wait for a typing pause and log one
INFO "Karabiner deploy decision" line each.

## Reusing a bundled type for the updater's custody P/Invokes

Do not lower the exe bundle's DllImport ceiling by sharing `CreateFileW` and
`GetFileInformationByHandle` between `vendor/ergopti_updater_download.ps1` and
`modules/llm/ollama_managed_files.ps1`, the only other declaration. Each stage is
a separate `-File` process that compiles its own `Add-Type`; a shared type would
make the updater stage load an Ollama script (or a third file) and change its
sealed sources for two declarations. Reconsider if the stages ever share a
compiled module.

## Differential updates at current release sizes

The maintainer withdrew differential update packages on 2026-10-04. Reported
release archives are below 20 MB; full signed/checksummed downloads retain one
installation and rollback path. Delta generation, base selection, reconstruction
and fallback add maintenance and failure surfaces without a demonstrated current
transfer benefit. This is a maintainer scope decision, not a measured bandwidth
benchmark or a claim that deltas were implemented. Reconsider only when release
size or observed repeated-download costs materially increase. Archive compression
and enterprise proxy/trust support remain independent requirements.

## Linux touchpad gestures through libinput

Do not read Linux touchpad gestures through libinput, by FFI or by scraping
`libinput debug-events`. libinput gates its gesture state machine on
`finger_count <= 4` (`tp_gesture_post_events`, libinput 1.31.3) and emits no
gesture taps, so at most 16 of the 36 declared slots and none of the taps
would work; the driver also removed output scraping from the keyboard path
for four defects. `modules/gestures/manager.lua` reads the touchpad evdev node
without a grab and decodes multitouch itself.

## Moving the Windows test runners to tests/runners/

Do not move `windows/tests/run_*.ahk` into a `tests/runners/` folder: the
runners and their suites hold 455 `A_ScriptDir` uses and 1,908 includes
(counted 2026-11-12), and nothing reads the runners by folder. Reconsider only
with a generated include graph that rewrites them in one step.

## Splitting the four longest Windows unit shards

The split of a408a29790 was never landed and is not on the remote. Do not redo
it: every Windows unit shard ends within 9 minutes (run 43291765266, 2026-11-13),
so it no longer shortens the critical path. Reconsider when a shard becomes the
longest job of the Windows lane.

## A non-blocking macOS Karabiner regeneration

Do not slice or move off the main thread the Karabiner rule regeneration (merge
about 170 ms, `karabiner.layout_actions` about 230 ms cold in the 2026-11-03
field report). The work is in-process Lua plus native calls (`hs.keycodes.map`,
`hs.json`, the file write) that no child process can do, and slicing it across
run-loop turns lets layout, pause and lease events land between a build and the
layout serial, lease token and epoch it was validated against. The Lua loop is
not the cost (1-2 ms for the layout actions under the stub harness): the field
phase lines `karabiner.layout_actions.keyboard_form` and `.key_codes` name the
native half to reduce instead.

## Caching the macOS ignored-window probe past its TTL for a slow application

Do not stretch `IGNORED_WIN_TTL_SEC` (5 s) or reuse the last classification
while a slow application stays in front to hide « Slow ignored-window probe »
lines (2026-12-08: `focused_window` 284-501 ms, every other stage 0-1 ms). The
probe never runs on the CGEventTap: watcher invalidations and the TTL timer run
it on a timer turn, and the one cost is `hs.window.focusedWindow`, a synchronous
Accessibility read that no Hammerspoon API makes asynchronous and that the
0.5 s messaging timeout and the shared unanswered cooldown already bound. The
TTL is the fail-closed fence for a missed focus or title event in a password
context, so a longer cache trades that safety for less main-thread time.
What a key pays is lowered the other way (issue 122): `typing_pause.lua` brings
the read of an answer older than 60 % of its TTL forward to a pause of 0.4 s in
the typing, and the TTL timer stays the deadline.
Reconsider only with a native asynchronous focused-window source.

## Smaller packages through minified JSON, larger squashfs blocks or a packer

Measured on the v1.2.1-dev.7 packages (2026-12-22); the size budgets live in
`package-size-budgets.json`, beside the check the packaging jobs run.

- Minified JSON and locales at packaging: 20 kB in a zip or a tar.xz, because
  indentation already compresses away. It would also break the shell checks that
  look for `"uuid": "…"` in the desktop extensions' `metadata.json`.
- 1 MiB squashfs blocks for the AppImage: 0.4 MB less than 512 KiB, but reading
  the driver's modules through the mount takes twice as long.
- A packer such as UPX on the exe: antivirus engines and company proxies flag it.
  A stronger archive format for the embedded bundle is not rejected, only
  untested: it needs a proof that `System32\tar.exe` of the oldest supported
  Windows 10 reads it.
- Removing unused Hammerspoon extensions: a user's own macOS Lua may load them.
- N-grams sorted by token in the packed corpora, the counts sorted again by
  comparison: up to 64 ms at the first load. Adopted since in another form
  (`corpus-tree-pack.cjs`, 2026-12-30): the triples of one count are chained
  instead of compared, which costs 4 to 15 ms in Chromium for 580 kB less in xz.
  Measure such a load once per fresh process: warm repeats hide the cost.
- The emoji words as inverted lists, front-coded, in one-byte alphabets: about
  55 kB less in xz, for a longer reader on the way to the picker's first draw.
- Locale files as values without their keys: 1.15 MB less in a zip, but some 38
  files of the three drivers and the pages read them as JSON, at start-up too.

## Word vectors in the shared search

Do not add word vectors (« embeddings ») to `packages/services/search` beside the
synonyms each entry carries. On the 116 answerable questions kept aside for the
settings of the phones, fastText and ConceptNet Numberbatch (41,000 words a
language, 64 numbers of one byte) put no more right answers first, brought one or
two more into the first three, and weigh about 2.6 MB a language, under CC BY-SA.
Re-measure for a list nobody can annotate. The floors and the questions are held by `npm run test:settings-search`.
