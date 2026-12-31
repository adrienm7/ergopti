# Mutation lot: tools-build-python-a

Runtime builders. Branch `mutation/tools-build-python-a`. Tests: python. Rules: [README.md](README.md).

## Progress

**27 December, evening** (branch `mutation/tools-build-python-a-end`, dev merged): the final run of
`remap_runtime_build.py` with `--check-equivalents` and the repaired tool of
`mutation/tools-maintainer-mutation-end` gave **92.77 %** of 4,296 mutants (3,950 killed, 156 survivors,
152 no test reaches). Since then: four test files (`remap_runtime_build_survivors_*_mutation_test.py`)
kill 86 of them, 214 entries are listed in the configuration, and a second reader refused 10 proposed
entries, now killed too. The mutants left after that:

- three `resolve(strict=True)` in `observe_products` (lines 3095, 3145, 3147): a missing or dangling
  source root or `xcrun` raises a raw `FileNotFoundError`, so `main` writes no refusal receipt; the
  mutant turns it into a `source_identity` refusal. A test would pin the gap: the fix belongs with the
  `validate_plist` one below (same digest chain);
- 156 mutants in code that cannot run, listed with that reason: `_DistributionSink` after its refused
  `snapshot_inputs` (`remap_runtime_distribution.py` was never committed, see `--export-owned` below) and
  the `staged_image` branches after the early return of `_compile_product_images`.
- four mutants of the same unreachable `_DistributionSink`, on the providers it would capture (lines
  2248-2252: the statement and the three names): not listed, as their text holds repository paths the path
  ratchet refuses.

The confirming run (`--check-equivalents`, same tool) gave **99.90 %**: 4,040 killed, 4 timeouts, 248
equivalents, 4 survivors, the three above and one `check_deadline` after the publication rename, killed since
by `remap_runtime_build_survivors_publication_mutation_test.py`. With the four unlisted mutants, the file
stands at 4,045 of 4,052 (99.83 %); the seven left are the ones named above, none a gap of the tests.

Earlier, on branch `mutation/tools-build-python-a-tests`, 27 December, about 09:10 (Paris). Measured with
`--check-equivalents` and no budget; the 129 equivalents are listed in the configuration.

Fourteen files are at 100 % (`--check-equivalents`, no budget, 27 December); each of the 129 listed
equivalents names exactly one mutant. Left: `remap_runtime_build.py` only (33.31 % at the start, 89.33 %
before its signing lines 1327-1987 were judged by hand: 598 killed there, 34 equivalents listed). Its final
run was stopped at 829 of 2712 uncached mutants when the quota ran out, so it has no final score and no
list of survivors. It has a mutant of the signed-copy write loop that fills the temporary folder until its
deadline: keep `TMPDIR` off a tmpfs and cap the file size (`ulimit -f`).

- **Fixed** (`1ffdd489c2`): the stager's process census refused when any process exited during its read,
  and a command whose main thread had exited outlived its deadline.
- **Left**: merge `dev`, list the equivalents in the configuration, the final run with `--check-equivalents`.
- **Found, not fixed**: `_inventory` in `remap_runtime_patch.py` raises `FileNotFoundError` instead of
  `PatchRefusal` for a folder Git was told to overlook. Its bytes are pinned by digest in the source and
  build providers, themselves pinned: the fix (commit `2b42d46123`, reverted) has to reseal that chain.
- **Found, maintainer's call**: `--export-owned` of `remap_runtime_build.py` always refuses, as
  `tools/build/remap_runtime_distribution.py` was never committed.
- **Found, not fixed** in `remap_runtime_build.py` (pinned by digest like the patch): `--source-controls`
  always refuses, five of its `SOURCE_CONTROL_INPUTS` being untracked; `validate_plist` lets an
  `ExpatError` through on a truncated plist, so `main` writes no refusal receipt; the `staged_image`
  branches after the early return of `_compile_product_images` never run.
- **To resume**, as a normal user after `npm ci`:
  `node tools/mutation/run.cjs tools/mutation/modules/tools-build-python-a.mutation.json --file=<source> --report=<file outside the checkout>`

## Work to do

Measured on Linux on 14,239 mutants (test support modules left out): **58.11 %** of those
judged. 6,943 killed, 63 timeouts, 1,249 survivors, 3,801 no test reaches,
**2,183 not run** when the time budget ended. Survivors and unreached mutants are in
[tools-build-python-a.survivors.tsv](tools-build-python-a.survivors.tsv); those not run are in neither.

| File                                                                       |   Score | Survivors | No test reaches | Not judged or run |
| -------------------------------------------------------------------------- | ------: | --------: | --------------: | ----------------: |
| `tools/build/remap-runtime/remap_runtime_build.py`                         |  18.2 % |       628 |            1734 |              1409 |
| `tools/build/remap-runtime/remap_runtime_auth_transport.py`                |   0.0 % |         0 |             939 |                 0 |
| `tools/build/remap-runtime/remap_runtime_patch.py`                         |   0.0 % |       107 |             792 |                 0 |
| `tools/build/macos/managed-ollama/stage-macos-managed-ollama-catalogue.py` |  29.7 % |        32 |             252 |               674 |
| `tools/build/linux/network-runtime/stage-linux-network-runtime.py`         |  85.7 % |        99 |              83 |                 0 |
| `tools/build/remap-runtime/product/owned_runtime_product_build.py`         |  92.1 % |       136 |               0 |                 0 |
| `tools/build/remap-runtime/source/remap_runtime_source.py`                 |  88.5 % |       125 |               0 |                 0 |
| `tools/build/remap-runtime/artifact/remap_runtime_artifact.py`             |  88.1 % |        72 |               1 |                 0 |
| `tools/build/remap-runtime/source/remap_runtime_macho.py`                  |  97.7 % |        18 |               0 |                 0 |
| `tools/build/remap-runtime/virtual-device/remap_runtime_vhd_transport.py`  |  97.7 % |        15 |               0 |                 0 |
| `tools/build/remap-runtime/artifact/remap_runtime_publish.py`              |  95.0 % |        14 |               0 |                 0 |
| `tools/build/remap-runtime/product/owned_runtime_helper_compile_check.py`  |  97.1 % |         2 |               0 |                 0 |
| `tools/build/remap-runtime/remap_runtime_producer.py`                      |  99.7 % |         1 |               0 |                 0 |
| `tools/build/macos/managed-ollama/stage-macos-managed-ollama-inputs.py`    | 100.0 % |         0 |               0 |               100 |

At 100 %: `tools/build/macos/macos_background_bundles.py`.

A file at 100 % with mutants not run is only partly measured. The writing session measures the rest first.

Some tests are red on a Linux container without any mutant and were left out, so their
mutants show as unreached or surviving: `remap_runtime_queue_test.py`, `remap_runtime_idle_test.py`,
`vhd_driver_resource_*_test.py`, `tools/test/macos_managed_ollama_{catalogue,publication}_test.py`,
`test-linux-nix-native.cjs`, `test-macos-bundle-payload.cjs`, `test-packaging-paths-exist.cjs`.

No file of this lot looks unused: the workflows `remap-runtime-build.yml` and
`publish-remap-runtime.yml`, the app build or `build-managed-ollama` reach each one.

### Tasks, one agent each

1. **Authentication transport**: `remap_runtime_auth_transport.py` (no test at all). New
   `remap_runtime_auth_transport_*_test.py`; imitate `remap_runtime_producer_mutation_test.py`.
   - The composition refuses parent bytes other than the pinned ones, and a missing or repeated anchor.
   - Each produced source holds the peer checks, the requests and the ordered storage; the deadline is honored.
2. **Namespace patch**: `remap_runtime_patch.py`. Same pattern, with a small git checkout as fixture.
   - A modified, extra, missing or relinked tracked file is refused before anything is written.
   - Each plan changes exactly the listed files and renames every identifier; a second application is refused.
3. **Managed Ollama catalogue**: `stage-macos-managed-ollama-catalogue.py`. Imitate
   `tools/test/macos_managed_ollama_catalogue_test.py`.
   - Only the archive of the pinned source and architecture is admitted; traversal, duplicate or escaping
     link, wrong hash and non Mach-O binary are refused.
   - The inputs are checked again just before publication, and nothing is written on a refusal.
4. **Source and product build**: `remap_runtime_source.py`, `owned_runtime_product_build.py`. Extend
   their `*_mutation_test.py`.
   - A replaced or edited input between capture and use is refused.
   - The packaged helper holds the fixed roster, both architectures and the retained resources.
5. **Linux network runtime and artifact**: `stage-linux-network-runtime.py`, `remap_runtime_artifact.py`.
   - A failed or hung staged command leaves no process of its group alive and reports a fixed reason.
   - A replaced AppDir root or snapshot file is refused; recipient libraries are never staged.
6. **The rest**: `remap_runtime_build.py`, `remap_runtime_publish.py`, `remap_runtime_macho.py`,
   `remap_runtime_vhd_transport.py`, `owned_runtime_helper_compile_check.py`.
   - A tampered signed tree or artifact is refused before the manifest is pinned.
   - A signing transform that changes one byte outside the signature is refused.

No bug was found while measuring.

## Files and number of mutants

The number of possible changes the tool lists in each file; nothing says yet how
many the tests notice.

| File                                                                                             | Mutants |
| ------------------------------------------------------------------------------------------------ | ------: |
| `tools/build/remap-runtime/remap_runtime_build.py`                                               |    4296 |
| `tools/build/remap-runtime/product/owned_runtime_product_build.py`                               |    1732 |
| `tools/build/linux/network-runtime/stage-linux-network-runtime.py`                               |    1271 |
| `tools/build/remap-runtime/source/remap_runtime_source.py`                                       |    1091 |
| `tools/build/macos/managed-ollama/stage-macos-managed-ollama-catalogue.py`                       |    1078 |
| `tools/build/remap-runtime/remap_runtime_auth_transport.py`                                      |     939 |
| `tools/build/remap-runtime/remap_runtime_patch.py`                                               |     899 |
| `tools/build/remap-runtime/source/remap_runtime_macho.py`                                        |     792 |
| `tools/build/remap-runtime/virtual-device/remap_runtime_vhd_transport.py`                        |     658 |
| `tools/build/remap-runtime/artifact/remap_runtime_artifact.py`                                   |     611 |
| `tools/build/remap-runtime/product/tests/owned_runtime_product_build_mutation_support.py`        |     401 |
| `tools/build/remap-runtime/source/tests/remap_runtime_source_mutation_support.py`                |     353 |
| `tools/build/remap-runtime/source/tests/remap_runtime_macho_mutation_support.py`                 |     303 |
| `tools/build/remap-runtime/remap_runtime_producer.py`                                            |     302 |
| `tools/build/remap-runtime/artifact/remap_runtime_publish.py`                                    |     279 |
| `tools/build/remap-runtime/source/tests/remap_runtime_source_mutation_fixtures.py`               |     137 |
| `tools/build/remap-runtime/virtual-device/tests/remap_runtime_vhd_transport_mutation_support.py` |     131 |
| `tools/build/macos/macos_background_bundles.py`                                                  |     119 |
| `tools/build/remap-runtime/artifact/tests/remap_runtime_artifact_mutation_support.py`            |     118 |
| `tools/build/macos/managed-ollama/stage-macos-managed-ollama-inputs.py`                          |     102 |
| `tools/build/remap-runtime/product/owned_runtime_helper_compile_check.py`                        |      70 |
| `tools/build/linux/network-runtime/tests/stage_linux_network_runtime_mutation_support.py`        |      53 |
