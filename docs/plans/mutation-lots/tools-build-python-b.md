# Mutation lot: tools-build-python-b

The other builders and the small Python scripts. Branch `mutation/tools-build-python-b`. Tests: python. Rules: [README.md](README.md).

## Work to do

Measured on Linux with all 6,976 mutants judged: **58.23 %**. 4,032 killed, 30 timeouts,
588 survivors and 2,326 mutants no test reaches. Survivors and unreached mutants are in
[tools-build-python-b.survivors.tsv](tools-build-python-b.survivors.tsv). The test support modules (`*mutation_support.py`)
are test code and left out.

| File                                                                        |  Score | Survivors | No test reaches | Not judged or run |
| --------------------------------------------------------------------------- | -----: | --------: | --------------: | ----------------: |
| `packages/analysis/corpus/src/common/conversion_corpus.py`                  |  0.0 % |         0 |             649 |                 0 |
| `tools/build/build-macos-managed-ollama.py`                                 | 33.2 % |       110 |             501 |                 0 |
| `tools/build/core_sdk/receive_core_sdk.py`                                  | 26.9 % |        16 |             465 |                 0 |
| `packages/services/ai/catalog/common/validate_menu_persistence_contract.py` |  0.0 % |         0 |             246 |                 0 |
| `tools/compact_data_sql.py`                                                 | 43.0 % |       210 |              23 |                 0 |
| `tools/build/build_static_bundle.py`                                        | 60.7 % |       126 |              46 |                 0 |
| `packages/services/ai/catalog/common/validate_api_providers.py`             |  0.0 % |         0 |             167 |                 0 |
| `tools/build/compile-macos-applescripts.py`                                 |  0.0 % |         0 |             159 |                 0 |
| `packages/layout/generator/src/common/utilities/old/ansi_layout_fix.py`     |  0.0 % |         0 |              36 |                 0 |
| `tools/format_toml.py`                                                      | 95.5 % |        32 |               0 |                 0 |
| `packages/layout/generator/src/common/utilities/old/add_keymap_9.py`        |  0.0 % |         0 |              28 |                 0 |
| `tools/build/automation_query_ci_publisher.py`                              | 95.3 % |        22 |               0 |                 0 |
| `tools/build/read-native-source-pin.py`                                     | 82.7 % |        19 |               0 |                 0 |
| `tools/build/core_sdk/generate_installed_cli_source.py`                     | 95.8 % |        12 |               0 |                 0 |
| `tools/build/core_sdk/run_core_sdk.py`                                      | 84.6 % |         4 |               6 |                 0 |
| `tools/build/prepare_network_pac_sources.py`                                | 95.7 % |        10 |               0 |                 0 |
| `tools/build/build_changelog.py`                                            | 97.0 % |         9 |               0 |                 0 |
| `tools/build/import-menu-fonts.py`                                          | 91.8 % |         5 |               0 |                 0 |
| `tools/build/verify-macos-managed-ollama-publication.py`                    | 97.5 % |         4 |               0 |                 0 |
| `tools/build/core_sdk/sdk_source.py`                                        | 99.2 % |         2 |               0 |                 0 |
| `tools/build/generate_vhd_daemon_report_reference.py`                       | 95.5 % |         2 |               0 |                 0 |
| `tools/build/karabiner_manifest.py`                                         | 96.9 % |         2 |               0 |                 0 |
| `tools/build/build_installed_source_module.py`                              | 99.1 % |         1 |               0 |                 0 |
| `tools/build/core_sdk/installed_cli_frontend.py`                            | 96.4 % |         1 |               0 |                 0 |
| `tools/build/recompress_zip.py`                                             | 98.9 % |         1 |               0 |                 0 |

At 100 %: `tools/build/check_layout_extension_payload.py`, `tools/build/core_sdk/operational_core_source.py`, `tools/build/generate_macos_keylayouts.py`, `tools/build/launcher_localizations.py`.

Some tests are red on a Linux container without any mutant and were left out, so a few
mutants of the managed Ollama and applescript builders may already be covered on their own
host: `tools/test/macos_managed_ollama_{source,catalogue,publication}_test.py`,
`test-macos-applescripts.cjs`, `test-macos-bundle-payload.cjs`,
`test-macos-managed-ollama-catalogue.cjs`, `test-managed-ollama-no-cloud.cjs` and the
`remap_runtime_*` and `vhd_driver_resource_*` tests.

### Unused-looking scripts

| Script                                                                                        | Verdict | Proof                                                                                                |
| --------------------------------------------------------------------------------------------- | ------- | ---------------------------------------------------------------------------------------------------- |
| `packages/layout/generator/src/common/utilities/old/ansi_layout_fix.py`                       | delete  | No file names it; a one-off keylayout rewrite in `old/`, the generator now writes the layouts.       |
| `packages/layout/generator/src/common/utilities/old/add_keymap_9.py` (with `old/__init__.py`) | delete  | No file names it; same one-off rewrite, its result is in the committed keylayouts.                   |
| `packages/services/ai/catalog/common/validate_api_providers.py`                               | connect | No command runs it; add a `tools/test` check, the macOS bundle payload test only lists its path.     |
| `packages/services/ai/catalog/common/validate_menu_persistence_contract.py`                   | connect | Named by the contract JSON and by `test_persistence.ahk` as a manual step; add a `tools/test` check. |

`conversion_corpus.py` is used (the site offers it, see the corpus READMEs) and
`karabiner_manifest.py` is run by `ci-macos.yml` through its test.

### Tasks, one agent each

1. **Managed Ollama producer**: `build-macos-managed-ollama.py`,
   `verify-macos-managed-ollama-publication.py`. New `tools/build/build_macos_managed_ollama_*_test.py`;
   imitate `verify_macos_managed_ollama_publication_mutation_test.py`.
   - A changed preimage or a wrong source pin stops the build before anything is published.
   - The input checkout is never edited; the output holds only the runtime and its receipt.
   - The native Go log is admitted only with every frozen test present and passed, without duplicate fields.
   - A canceled or failed native run publishes no success and keeps the sources it cannot retire.
2. **Core SDK receiving**: `core_sdk/receive_core_sdk.py`, `core_sdk/run_core_sdk.py`.
   New `core_sdk/receive_core_sdk_*_test.py`; imitate `receive_core_sdk_mutation_test.py`.
   - A failed or missing Xcode step is never reported as received.
   - Every owner acquired is retained and retired, also when a later step refuses.
   - The Core application is never executed.
3. **Validators**: `validate_api_providers.py`, `validate_menu_persistence_contract.py`,
   `compile-macos-applescripts.py`. New tests beside each; imitate
   `check_layout_extension_payload_mutation_test.py`.
   - Each rule of the two validators refuses a JSON or driver source that breaks it, and exits non-zero.
   - A compiled script that does not come from its source is refused; a failed tool run names its reason.
4. **Data compaction**: `tools/compact_data_sql.py`. Extend with new tests beside
   `tools/test/test_compact_data_sql.py`.
   - Compaction loses and duplicates no row, and quotes text, NULL and numbers so they read back equal.
   - A failed statement or an interrupted run leaves the original `data.sql` untouched.
   - Every device folder is processed, and the command line refuses a wrong argument.
5. **Corpus conversion**: `packages/analysis/corpus/src/common/conversion_corpus.py`.
   New test beside it; imitate `tools/format_toml_mutation_test.py`.
   - Each conversion function changes exactly its sequences, in the order applied, on a short French text.
   - The script writes its working copy beside itself and leaves its input alone.
6. **Bundle and the rest**: `build_static_bundle.py`, `tools/format_toml.py`,
   `automation_query_ci_publisher.py`, `read-native-source-pin.py`,
   `core_sdk/generate_installed_cli_source.py`, `prepare_network_pac_sources.py`, `build_changelog.py`
   and the files with a handful of survivors above.
   - A manifest with a missing or unknown key, or a glob that covers the wrong path, stops the Windows bundle.
   - The zip holds exactly the included files, with the compact rules applied and excluded groups absent.
   - A missing, repeated or unknown build pin is refused before any download.

No bug was found while measuring.

## Files and number of mutants

The number of possible changes the tool lists in each file; nothing says yet how
many the tests notice.

| File                                                                        | Mutants |
| --------------------------------------------------------------------------- | ------: |
| `tools/build/build-macos-managed-ollama.py`                                 |     914 |
| `tools/format_toml.py`                                                      |     708 |
| `tools/build/core_sdk/receive_core_sdk.py`                                  |     658 |
| `packages/analysis/corpus/src/common/conversion_corpus.py`                  |     649 |
| `tools/build/automation_query_ci_publisher.py`                              |     464 |
| `tools/build/build_static_bundle.py`                                        |     438 |
| `tools/compact_data_sql.py`                                                 |     409 |
| `tools/build/build_changelog.py`                                            |     302 |
| `tools/build/core_sdk/generate_installed_cli_source.py`                     |     283 |
| `tools/build/core_sdk/receive_core_sdk_mutation_support.py`                 |     283 |
| `tools/build/core_sdk/sdk_source.py`                                        |     256 |
| `packages/services/ai/catalog/common/validate_menu_persistence_contract.py` |     246 |
| `tools/build/prepare_network_pac_sources.py`                                |     233 |
| `packages/services/ai/catalog/common/validate_api_providers.py`             |     167 |
| `tools/build/verify-macos-managed-ollama-publication.py`                    |     160 |
| `tools/build/compile-macos-applescripts.py`                                 |     159 |
| `tools/build/check_layout_extension_payload.py`                             |     154 |
| `tools/build/automation_query_ci_publisher_mutation_support.py`             |     135 |
| `tools/build/read-native-source-pin.py`                                     |     110 |
| `tools/build/build_installed_source_module.py`                              |     109 |
| `tools/build/recompress_zip.py`                                             |      88 |
| `tools/build/core_sdk/operational_core_source.py`                           |      81 |
| `tools/build/core_sdk/run_core_sdk.py`                                      |      65 |
| `tools/build/karabiner_manifest.py`                                         |      64 |
| `tools/build/import-menu-fonts.py`                                          |      61 |
| `tools/build/generate_vhd_daemon_report_reference.py`                       |      44 |
| `tools/build/launcher_localizations.py`                                     |      38 |
| `packages/layout/generator/src/common/utilities/old/ansi_layout_fix.py`     |      36 |
| `tools/build/mutation_support.py`                                           |      34 |
| `packages/layout/generator/src/common/utilities/old/add_keymap_9.py`        |      28 |
| `tools/build/core_sdk/installed_cli_frontend.py`                            |      28 |
| `tools/build/generate_macos_keylayouts.py`                                  |      24 |
