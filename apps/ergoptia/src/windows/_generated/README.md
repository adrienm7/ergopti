# Windows `_generated/` — Auto-generated AHK files

All files in this directory are **auto-generated** and must not be edited manually.
Run the corresponding npm script to regenerate.

| File                     | Generator script                             | Status                                                            |
| ------------------------ | -------------------------------------------- | ----------------------------------------------------------------- |
| `features_manifest.ahk`  | `npm run build:manifest`                     | ✅ Wired — `#Include`'d in `Ergoptia.ahk`                      |
| `terminators.ahk`        | `npm run codegen:terminators`                | ✅ Wired — `#Include`'d in `Ergoptia.ahk`                      |
| `personal_shortcuts.ahk` | generated at runtime by `PersonalTomlEditor` | ✅ Wired — loaded dynamically                                     |
| `prompt_builder.ahk`     | `npm run codegen:prompt-builder:ahk`         | ✅ Wired — `#Include`'d in tests, used by `prediction_engine.ahk` |
| `llm_profiles_data.ahk`  | `npm run codegen:llm-profiles-data:ahk`      | ✅ Wired — `#Include`'d in `Ergoptia.ahk` before `ai/engine/settings/profiles.ahk` (DL-2/DL-3) |
| `touchpad_registry.ahk`  | `npm run codegen:touchpad-registry`          | ✅ Wired — `#Include`'d in `Ergoptia.ahk` before `gestures/adapters/touchpad_registry.ahk` |
| `native_theme.ahk`       | `node tools/codegen/app/codegen-native-theme.cjs` | ✅ Wired — `#Include`'d by `hotstrings/ui/hotstrings_config_window/hcw_helpers.ahk` |
| `unicode_title.ahk`      | `npm run codegen:unicode-case`               | ✅ Wired — `#Include`'d by `hotstrings/engine/text_case.ahk` |
| `exe_version_info.ahk`   | `npm run codegen:exe-version-info`           | ✅ Wired — `#Include`'d in `Ergoptia.ahk` right after `core/lifecycle/engine/bundle.ahk` (Ahk2Exe directives only) |
| `registry_limits.ahk`    | `npm run codegen:registry-constants`         | ✅ Wired — `#Include`'d by `metrics/engine/reader/db.ahk`, `metrics/engine/view/webview.ahk` and `hotstrings/engine/expander/uia_selection_worker.ahk` (read before the timing registry loads) |

> **Removed (audit 2026-06-26, GEN-1/2):** `registry.ahk` and `expander.ahk` were
> orphaned codegen ports of the `Registry.spec.js` / `Expander.spec.js` domain
> contracts — never `#Include`'d, never instantiated. The production hotstring
> path uses the hand-written `HSE_*` engine (`lib/hotstrings/hotstring_engine_main.ahk`),
> and `test_domain_registry.ahk` / `test_domain_expander.ahk` exercise that live
> engine against the shared specs — not the generated classes. The files, their
> `codegen-{registry,expander}-ahk.cjs` generators, and the `codegen:registry` /
> `codegen:expander:ahk` npm scripts were deleted.
