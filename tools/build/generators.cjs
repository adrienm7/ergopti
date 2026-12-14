// tools/build/generators.cjs

/**
 * ==============================================================================
 * MODULE: Generator Registry
 * DESCRIPTION:
 * The one list of every generator in the repo and the files it writes. Consumed
 * by `npm run gen` (run them all) and by the no-drift gate (snapshot exactly
 * what they touch, regenerate, diff, restore).
 *
 * WHY OUTPUTS ARE DECLARED AND NOT GUESSED:
 * The drift gate used to name two files by hand and fell four behind. The fix
 * was to snapshot whole `_generated/` directories instead — better, but still a
 * guess, and a wrong one for the generators that write OUTSIDE those
 * directories. Measured: build-domain.cjs writes twelve files, three of which
 * (`_shared/layouts/engine/layers/terminators_catalogue.lua`,
 * `_shared/menu/data/menu_manifest.json` and `docs/architecture.md` from its
 * sibling) live nowhere near a `_generated/` folder. Adding that generator to a
 * directory-scoped gate would silently overwrite them in the working tree and
 * never restore them — exactly the bug the directory scan was introduced to fix,
 * one layer up.
 *
 * So each entry states its own outputs, measured by running the generator and
 * recording which files it wrote. A generator that gains an output updates this
 * list, and both consumers follow automatically.
 *
 * Register leaf generators only: build-domain.cjs is a build-and-validation
 * aggregate already covered separately by the JS suite. Registering it here
 * repeats its generators and its validation on every drift probe. Every output
 * has one execution owner; the architecture diagram runs after those owners.
 *
 * PATHS ARE TEMPLATES:
 * An output may start with a manifest/paths.json id in braces
 * (`{ergoptia.windows}/_generated/x.ahk`); the registry expands it on load, so
 * every consumer still receives repository-relative paths and a folder move
 * edits the manifest, not this list.
 * ==============================================================================
 */

'use strict';

const { expand } = require('../lib/repo-paths.cjs');

/**
 * @type {{script: string, outputs: string[], note?: string}[]}
 * `script` is relative to tools/, `outputs` to the repo root.
 */
const GENERATORS = [
	{
		script: 'codegen/codegen-repo-paths.cjs',
		outputs: [
			'{tools.lib}/_generated/repo_paths.py',
			'{tools.lib}/_generated/paths.env',
			'{ergoptia.shared}/core/text/engine/repo_paths.lua',
			'{ergoptia.windows}/_generated/repo_paths.ahk',
			'{docs.tooling}/repo-paths.md'
		]
	},
	{
		script: 'codegen/codegen-managed-python-release.cjs',
		outputs: [
			'static/ergopti_plus/macos/ai/engine/managed-python-release.sh',
			'static/ergopti_plus/macos/ai/engine/managed-python-downloads.json',
			'static/ergopti_plus/_shared/core/lifecycle/engine/core/managed_python_locator.lua'
		]
	},
	{
		script: 'codegen/codegen-bootstrap-retry.cjs',
		outputs: [
			'static/ergopti_plus/macos/ai/engine/network-retry.sh',
			'static/ergopti_plus/macos/ai/engine/bootstrap/retry_generated.lua'
		]
	},
	{
		// Patches the proxy expansions of release_stage.sh in place; network-retry.sh,
		// owned by the generator above, takes the same projection from it.
		script: 'codegen/codegen-proxy-precedence.cjs',
		outputs: ['static/ergopti_plus/macos/updater/adapters/release_stage.sh']
	},
	{
		script: 'codegen/codegen-native-http-failure-stages.cjs',
		outputs: [
			'static/ergopti_plus/macos/launcher/Sources/ErgoptiPlus/ManagedHTTPWorker.swift',
			'static/ergopti_plus/macos/core/network/adapters/native_http.py',
			'static/ergopti_plus/_shared/core/network/native/go/native_http/transport.go'
		]
	},
	{
		script: 'codegen/codegen-managed-bootstrap.cjs',
		outputs: [
			'static/ergopti_plus/macos/launcher/Sources/ErgoptiPlus/ManagedBootstrapPolicy.generated.swift',
			'static/ergopti_plus/_shared/core/network/native/go/native_http/managed_ollama_bootstrap.json',
			'static/ergopti_plus/_shared/core/network/native/go/native_http/proxy_policy.json',
			'static/ergopti_plus/_shared/core/network/native/go/native_http/managed_ollama_environment.json'
		]
	},
	{
		script: 'codegen/codegen-linux-native-runtime.cjs',
		outputs: [
			'static/ergopti_plus/linux/_generated/native_runtime.lua',
			'static/ergopti_plus/linux/install.sh',
			'tools/build/build-linux-deb.sh',
			'tools/build/build-linux-rpm.sh',
			'tools/build/PKGBUILD',
			'tools/build/nix/flake.nix',
			'tools/build/templates/linux-portable-runtime-env.sh'
		]
	},
	{
		script: 'codegen/codegen-personal-file-descriptors.cjs',
		outputs: [
			'static/ergopti_plus/_shared/hotstrings/engine/catalogue/personal_files.lua',
			'static/ergopti_plus/windows/_generated/personal_file_descriptors.ahk'
		]
	},
	{
		script: 'codegen/codegen-personal-info-defaults.cjs',
		outputs: [
			'static/ergopti_plus/_shared/hotstrings/engine/personal_info/defaults.lua',
			'static/ergopti_plus/windows/_generated/personal_info_defaults.ahk'
		]
	},
	{
		script: 'codegen/codegen-window-titles.cjs',
		outputs: [
			'static/ergopti_plus/_shared/core/ui/engine/window_titles.lua',
			'static/ergopti_plus/windows/_generated/window_titles.ahk',
			'static/ergopti_plus/macos/launcher/Sources/ErgoptiPlus/WindowTitles.generated.swift'
		]
	},
	{
		script: 'build/build-features-manifest.js',
		outputs: [
			'static/ergopti_plus/_shared/_generated/config_template.toml',
			'static/ergopti_plus/_shared/settings/engine/features/manifest_data.lua',
			'static/ergopti_plus/linux/_generated/config_template.toml',
			'static/ergopti_plus/linux/_generated/features_manifest.lua',
			'static/ergopti_plus/macos/_generated/config_template.toml',
			'static/ergopti_plus/macos/_generated/features_manifest.lua',
			'static/ergopti_plus/windows/_generated/config_template.toml',
			'static/ergopti_plus/windows/_generated/features_manifest.ahk'
		]
	},
	{
		script: 'build/build-menu-manifest.js',
		outputs: [
			'static/ergopti_plus/_shared/menu/data/menu_manifest.json',
			'static/ergopti_plus/_shared/menu/data/startup_tray_projection.ahk'
		]
	},
	{
		// Reads menu_manifest.json, so it runs after the menu build above.
		script: 'codegen/codegen-config-keys.cjs',
		outputs: [
			'static/ergopti_plus/_shared/settings/engine/keys.lua',
			'static/ergopti_plus/_shared/ui/_generated/config_keys.js',
			'tools/lib/_generated/config_keys.cjs',
			'static/ergopti_plus/windows/_generated/config_keys.ahk'
		]
	},
	{
		script: 'build/gen-metrics-category-aliases.cjs',
		outputs: [
			'static/ergopti_plus/_shared/metrics/data/metrics_general_category_aliases.json',
			'static/ergopti_plus/_shared/ui/_generated/metrics_general_category_aliases.js'
		]
	},
	{
		script: 'codegen/codegen-config-migration-ops.cjs',
		outputs: ['static/ergopti_plus/windows/_generated/config_migration_ops.ahk']
	},
	{
		script: 'codegen/codegen-key-names.cjs',
		outputs: [
			'static/ergopti_plus/_shared/platform/input/keycodes/key_names_data.lua',
			'static/ergopti_plus/windows/_generated/key_names.ahk',
			'static/ergopti_plus/_shared/ui/_generated/key_names.js'
		]
	},
	{
		script: 'codegen/codegen-hotstring-template-registry.cjs',
		outputs: ['static/ergopti_plus/_shared/ui/_generated/hotstring_template_registry.js']
	},
	{
		script: 'codegen/codegen-slot-roles.cjs',
		outputs: [
			'static/ergopti_plus/_shared/shortcuts/engine/slot_roles_data.lua',
			'static/ergopti_plus/windows/_generated/slot_roles.ahk'
		]
	},
	{
		script: 'codegen/codegen-game-keys.cjs',
		outputs: [
			'static/ergopti_plus/_shared/layouts/engine/emulation/game_keys_data.lua',
			'static/ergopti_plus/windows/_generated/game_keys_names.ahk'
		]
	},
	{
		script: 'codegen/codegen-terminators.cjs',
		outputs: [
			'static/ergopti_plus/windows/_generated/terminators.ahk',
			'static/ergopti_plus/_shared/layouts/engine/layers/terminators_catalogue.lua'
		]
	},
	{
		script: 'codegen/codegen-prompt-builder-ahk.cjs',
		outputs: ['static/ergopti_plus/windows/_generated/prompt_builder.ahk']
	},
	{
		script: 'codegen/codegen-llm-profiles-data-ahk.cjs',
		outputs: ['static/ergopti_plus/windows/_generated/llm_profiles_data.ahk']
	},
	{
		script: 'codegen/codegen-keycode-data-js.cjs',
		outputs: ['static/ergopti_plus/_shared/ui/metrics_typing/_generated/keycode_data.js']
	},
	{
		script: 'codegen/codegen-keystats-tokens.cjs',
		outputs: [
			'static/ergopti_plus/_shared/metrics/engine/privacy/tokens_data.lua',
			'static/ergopti_plus/windows/_generated/keystats_tokens.ahk',
			'static/ergopti_plus/_shared/ui/metrics_typing/_generated/keystats_tokens.js'
		]
	},
	{
		script: 'codegen/codegen-update-channels.cjs',
		outputs: [
			'static/ergopti_plus/_shared/ui/_generated/update_channel_registry.js',
			'static/ergopti_plus/windows/_generated/update_channels.ahk',
			'static/ergopti_plus/macos/launcher/Sources/ErgoptiPlus/UpdateChannels.generated.swift'
		]
	},
	{
		script: 'codegen/codegen-exe-version-info.cjs',
		outputs: ['static/ergopti_plus/windows/_generated/exe_version_info.ahk']
	},
	{
		script: 'codegen/codegen-update-schedule.cjs',
		outputs: ['static/ergopti_plus/windows/_generated/update_schedule.ahk']
	},
	{
		script: 'codegen/codegen-value-schema.cjs',
		outputs: [
			'static/ergopti_plus/windows/_generated/value_schema.ahk',
			'static/ergopti_plus/_shared/settings/engine/value_schema_data.lua',
			'static/ergopti_plus/_shared/ui/value_check.js'
		]
	},
	{
		script: 'codegen/codegen-touchpad-registry.cjs',
		outputs: ['static/ergopti_plus/windows/_generated/touchpad_registry.ahk']
	},
	{
		script: 'codegen/codegen-native-theme.cjs',
		outputs: [
			'static/ergopti_plus/_shared/core/ui/engine/native_theme_data.lua',
			'static/ergopti_plus/windows/_generated/native_theme.ahk'
		]
	},
	{
		script: 'codegen/codegen-brightness-actions.cjs',
		outputs: ['static/ergopti_plus/_shared/shortcuts/engine/brightness_actions_data.lua']
	},
	{
		script: 'codegen/codegen-secure-apps.cjs',
		outputs: [
			'static/ergopti_plus/_shared/apps/engine/secure_apps_data.lua',
			'static/ergopti_plus/_shared/apps/engine/linux_app_identities_data.lua'
		]
	},
	{
		script: 'codegen/codegen-adapter-errors.cjs',
		outputs: ['static/ergopti_plus/_shared/diagnostics/engine/adapter_errors.lua']
	},
	{
		script: 'codegen/codegen-menu-row-order.cjs',
		outputs: [
			'static/ergopti_plus/_shared/menu/engine/row_order_data.lua',
			'static/ergopti_plus/windows/_generated/menu_row_order.ahk'
		]
	},
	{
		script: 'codegen/codegen-menu-section-header.cjs',
		outputs: [
			'static/ergopti_plus/_shared/menu/engine/section_header_data.lua',
			'static/ergopti_plus/windows/_generated/menu_section_header.ahk'
		]
	},
	{
		script: 'codegen/codegen-file-system-ports.cjs',
		outputs: ['static/ergopti_plus/windows/_generated/file_system_ports.ahk']
	},
	{
		script: 'codegen/codegen-layer-editor-data-js.cjs',
		outputs: ['static/ergopti_plus/_shared/ui/layer_editor/_generated/layer_data.js']
	},
	{
		script: 'codegen/codegen-layout-composer-data-js.cjs',
		outputs: ['static/ergopti_plus/_shared/ui/layout_composer/_generated/composer_data.js']
	},
	{
		script: 'codegen/codegen-layout-analysis-data-js.cjs',
		// 13 s of the 19 s the registry takes: the pre-commit regeneration runs it
		// only when one of its sources is staged.
		precommitInputs: [
			'static/ergopti_plus/_shared/layouts/data/',
			'static/corpus/',
			// textTables() counts the analysers' own skipgrams of each text corpus.
			'static/ergopti_plus/_shared/ui/layout_analysis/analyser_scores.js',
			// sourceText() reads each corpus file as the engine counts it.
			'static/ergopti_plus/_shared/ui/layout_analysis/shortcut_typing/shortcut_typing.js',
			'tools/codegen/codegen-layout-analysis-data-js.cjs'
		],
		outputs: [
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/analysis_data.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_fr_don_quichotte.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_fr_swann.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_en_don_quixote.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_fr_nemolivier.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_fr_autonomy.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_fr_leipzig_news.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_fr_leipzig_wikipedia.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_fr_subtitles_words.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_en_subtitles_words.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_de_subtitles_words.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_es_subtitles_words.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_it_subtitles_words.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_code_javascript.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_code_python.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_code_rust.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_fr_hugo_miserables.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_fr_zola_germinal.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_fr_verne_tour_du_monde.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_en_austen_pride.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_fr_tatoeba.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_en_tatoeba.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_fr_wikipedia.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_en_wikipedia.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_de_fontane_effi_briest.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_de_kafka_verwandlung.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_es_cervantes_quijote.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_es_galdos_marianela.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_it_collodi_pinocchio.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_it_de_amicis_ricordi.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_fr_wikipedia_1m.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_fr_news_1m.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_fr_lexique_words.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_en_wikipedia_1m.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_en_news_1m.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_de_wikipedia_1m.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_es_wikipedia_1m.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_it_wikipedia_1m.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_pt_wikipedia_1m.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_nl_wikipedia_1m.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_de_news_1m.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_es_news_1m.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_it_news_1m.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_fr_books_words.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_en_books_words.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_de_books_words.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_es_books_words.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_it_books_words.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_fr_flaubert_bovary.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_en_carroll_alice.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_en_doyle_sherlock.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_fr_hemon_chapdelaine.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_fr_renard_poil_de_carotte.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_fr_philippe_bubu.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_fr_tatoeba_all.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_en_tatoeba_all.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_de_tatoeba_all.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_es_tatoeba_all.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_it_tatoeba_all.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_en_norvig_words.js',
			'static/ergopti_plus/_shared/ui/layout_analysis/_generated/corpus_en_taskmaster_chat.js'
		]
	},
	{
		script: 'codegen/codegen-hotstring-catalogue-js.cjs',
		outputs: ['static/ergopti_plus/_shared/ui/layout_analysis/_generated/hotstring_catalogue.js']
	},
	{
		script: 'codegen/codegen-layout-editor-tables-js.cjs',
		outputs: ['static/ergopti_plus/_shared/ui/layout_editor/_generated/key_tables.js']
	},
	{
		script: 'codegen/codegen-unicode-names.cjs',
		outputs: ['static/ergopti_plus/_shared/ui/layout_editor/_generated/unicode_names.js']
	},
	{
		script: 'codegen/codegen-layout-editor-klc-js.cjs',
		outputs: ['static/ergopti_plus/_shared/ui/layout_editor/_generated/klc_generator.js']
	},
	{
		script: 'codegen/codegen-layout-editor-export-assets-js.cjs',
		outputs: ['static/ergopti_plus/_shared/ui/layout_editor/_generated/export_assets.js']
	},
	{
		script: 'codegen/codegen-key-legend-js.cjs',
		outputs: ['static/ergopti_plus/_shared/ui/_generated/key_legend.js']
	},
	{
		script: 'codegen/codegen-kbd-setup-stub-js.cjs',
		precommitSkip: 'needs makensis, which a development machine may lack; CI regenerates it',
		outputs: [
			'static/ergopti_plus/_shared/ui/layout_editor/_generated/ergopti-layout-setup.exe',
			'static/ergopti_plus/_shared/ui/layout_editor/_generated/kbd_setup_stub.js'
		]
	},
	{
		script: 'codegen/codegen-layout-editor-kbd-dll-js.cjs',
		outputs: ['static/ergopti_plus/_shared/ui/layout_editor/_generated/kbd_dll_writer.js']
	},
	{
		script: 'codegen/codegen-layout-composer-corpus.cjs',
		outputs: ['static/ergopti_plus/_shared/tests/corpus/layouts/composer/composed.keylayout']
	},
	{
		script: 'codegen/codegen-layout-composer-check.cjs',
		outputs: ['static/ergopti_plus/_shared/layouts/data/composer_check/composed.keylayout']
	},
	{
		script: 'codegen/codegen-windows-keyboard-layout.cjs',
		outputs: [
			'static/ergopti_plus/windows/layouts/native/kbdergop.c',
			'static/ergopti_plus/windows/layouts/native/kbdergop.h',
			'static/ergopti_plus/windows/layouts/native/kbdergop.rc',
			'static/ergopti_plus/windows/layouts/native/kbdergop.def'
		]
	},
	{
		script: 'codegen/codegen-onboarding-catalogue.cjs',
		outputs: [
			'static/ergopti_plus/_shared/ui/_generated/onboarding_catalogue.js',
			'static/ergopti_plus/_shared/ui/_generated/onboarding_catalogue.json'
		]
	},
	{
		script: 'codegen/codegen-contracts-json.cjs',
		outputs: ['static/ergopti_plus/_shared/core/ports/contracts.json']
	},
	{
		script: 'codegen/codegen-identifiers.cjs',
		outputs: [
			'static/ergopti_plus/_shared/core/text/engine/identifiers.lua',
			'static/ergopti_plus/_shared/ui/_generated/identifiers.js',
			'static/ergopti_plus/_shared/core/text/data/identifiers.sh',
			'static/ergopti_plus/_shared/core/text/data/identifiers.py',
			'static/ergopti_plus/macos/launcher/Sources/ErgoptiPlus/Identifiers.generated.swift',
			'static/ergopti_plus/windows/_generated/identifiers.ahk'
		]
	},
	{
		script: 'codegen/codegen-app-dirs.cjs',
		outputs: [
			'static/ergopti_plus/_shared/core/fs/engine/app_dirs.lua',
			'static/ergopti_plus/windows/_generated/app_dirs.ahk',
			'static/ergopti_plus/macos/launcher/Sources/ErgoptiPlus/AppDirs.generated.swift'
		]
	},
	{
		script: 'codegen/codegen-registry-constants.cjs',
		outputs: [
			'static/ergopti_plus/macos/_generated/registry_limits.lua',
			'static/ergopti_plus/windows/_generated/registry_limits.ahk',
			'static/ergopti_plus/macos/launcher/Sources/ErgoptiPlus/LauncherTimings.generated.swift',
			'static/ergopti_plus/linux/_generated/launch_timings.sh'
		]
	},
	{
		script: 'codegen/codegen-log-export.cjs',
		outputs: [
			'static/ergopti_plus/_shared/core/logger/engine/log_export_data.lua',
			'static/ergopti_plus/windows/_generated/log_export_data.ahk'
		]
	},
	{
		script: 'codegen/codegen-locale-tables.cjs',
		outputs: [
			'static/ergopti_plus/macos/_generated/locale_table.lua',
			'static/ergopti_plus/linux/_generated/locale_table.lua',
			'static/ergopti_plus/windows/_generated/locale_table.ahk'
		]
	},
	{
		script: 'codegen/codegen-linux-shell-messages.cjs',
		outputs: [
			'static/ergopti_plus/linux/_generated/shell_messages/ar.msg',
			'static/ergopti_plus/linux/_generated/shell_messages/cs.msg',
			'static/ergopti_plus/linux/_generated/shell_messages/da.msg',
			'static/ergopti_plus/linux/_generated/shell_messages/de.msg',
			'static/ergopti_plus/linux/_generated/shell_messages/en.msg',
			'static/ergopti_plus/linux/_generated/shell_messages/es.msg',
			'static/ergopti_plus/linux/_generated/shell_messages/fr.msg',
			'static/ergopti_plus/linux/_generated/shell_messages/he.msg',
			'static/ergopti_plus/linux/_generated/shell_messages/hi.msg',
			'static/ergopti_plus/linux/_generated/shell_messages/it.msg',
			'static/ergopti_plus/linux/_generated/shell_messages/ja.msg',
			'static/ergopti_plus/linux/_generated/shell_messages/ko.msg',
			'static/ergopti_plus/linux/_generated/shell_messages/nl.msg',
			'static/ergopti_plus/linux/_generated/shell_messages/no.msg',
			'static/ergopti_plus/linux/_generated/shell_messages/pl.msg',
			'static/ergopti_plus/linux/_generated/shell_messages/pt.msg',
			'static/ergopti_plus/linux/_generated/shell_messages/ru.msg',
			'static/ergopti_plus/linux/_generated/shell_messages/sv.msg',
			'static/ergopti_plus/linux/_generated/shell_messages/tr.msg',
			'static/ergopti_plus/linux/_generated/shell_messages/uk.msg',
			'static/ergopti_plus/linux/_generated/shell_messages/zh.msg'
		]
	},
	{
		script: 'codegen/codegen-gesture-emit-actions.cjs',
		outputs: ['static/ergopti_plus/windows/_generated/gesture_emit_actions.ahk']
	},
	{
		script: 'codegen/codegen-gesture-emit-actions-hs.cjs',
		outputs: ['static/ergopti_plus/macos/_generated/gesture_emit_actions.lua']
	},
	{
		script: 'codegen/codegen-gesture-emit-actions-linux.cjs',
		outputs: ['static/ergopti_plus/linux/_generated/gesture_emit_actions.lua']
	},
	{
		// Also splices the availability table between the README's GENERATED markers.
		script: 'codegen/codegen-action-catalogue.cjs',
		outputs: [
			'static/ergopti_plus/_shared/shortcuts/engine/actions/catalogue_data.lua',
			'static/ergopti_plus/_shared/shortcuts/data/actions/README.md',
			'static/ergopti_plus/macos/_generated/action_catalogue.lua',
			'static/ergopti_plus/linux/_generated/action_catalogue.lua',
			'static/ergopti_plus/windows/_generated/action_catalogue.ahk'
		]
	},
	{
		script: 'codegen/codegen-unicode-case.cjs',
		outputs: [
			'static/ergopti_plus/_shared/core/text/engine/unicode_case/data.lua',
			'static/ergopti_plus/windows/_generated/unicode_title.ahk'
		]
	},
	{
		script: 'codegen/codegen-hid-key-identity-hs.cjs',
		outputs: ['static/ergopti_plus/macos/_generated/hid_key_identity.lua']
	},
	{
		// Splices the tables between the document's GENERATED markers; the prose stays.
		script: 'codegen/codegen-owned-runtimes.cjs',
		outputs: ['docs/design/owned-runtimes.md']
	},
	{
		script: 'codegen/codegen-keystats-roi-case.cjs',
		precommitSkip: 'needs its qualified Node and Unicode versions; CI regenerates it',
		outputs: [
			'static/ergopti_plus/_shared/metrics/engine/privacy/roi_case.lua',
			'static/ergopti_plus/_shared/tests/corpus/keystats/roi_lowercase_vectors.json'
		]
	},
	{
		script: 'codegen/codegen-layout-source-emulation.cjs',
		outputs: [
			'static/ergopti_plus/_shared/tests/corpus/layouts/source/emulation.json',
			'static/ergopti_plus/_shared/tests/corpus/layouts/source/source_emulation.json'
		]
	},
	{
		// The site's keyboard drawings: each layout source plus its display patch.
		script: 'codegen/codegen-site-keyboard.cjs',
		outputs: [
			'static/layouts/visualisation/ergopti_v2.2.json',
			'static/layouts/visualisation/bepo.json'
		]
	},
	{
		script: 'codegen/codegen-keystats-roi-policy.cjs',
		outputs: ['static/ergopti_plus/_shared/metrics/engine/privacy/roi_policy_core.lua']
	},
	{
		script: 'codegen/codegen-keystats-queries.cjs',
		outputs: [
			'static/ergopti_plus/_shared/metrics/engine/queries.lua',
			'static/ergopti_plus/windows/_generated/keystats_queries.ahk'
		]
	},
	{
		script: 'codegen/codegen-feature-inventory.cjs',
		outputs: [
			'docs/feature-inventory.md',
			'src/routes/ergopti-plus/feature-inventory.json',
			'src/routes/ergopti-plus/action-inventory.json',
			'src/routes/ergopti-plus/menu-gaps.json',
			'src/routes/ergopti-plus/input-inventory.json',
			'src/routes/ergopti-plus/behavior-inventory.json',
			'docs/behavior-inventory.md'
		]
	},
	{
		// The two manifest projections below were run only by hand, so a
		// manifest change shipped them stale: the parity table broke the Linux
		// parity check on dev (2026-11-23).
		script: 'codegen/codegen-feature-requirements.cjs',
		outputs: ['docs/design/feature-requirements.md']
	},
	{
		script: 'codegen/codegen-platform-parity.cjs',
		outputs: ['docs/platform-parity-table.md']
	},
	{
		// The only binary output: it is rewritten only when its decoded pixels change.
		script: 'codegen/codegen-macos-app-icon.cjs',
		precommitInputs: [
			'static/img/logo/logo_simple_square.svg',
			'tools/codegen/codegen-macos-app-icon.cjs'
		],
		outputs: ['static/img/logo/logo_macos_app_icon.png']
	},
	{
		// Binary too: each .ico is rewritten only when its decoded pixels change.
		script: 'codegen/codegen-windows-app-icons.cjs',
		precommitInputs: [
			'static/ergopti_plus/macos/apps/App Cloner.app/Contents/Resources/AppIcon.svg',
			'static/ergopti_plus/macos/apps/Encryptor.app/Contents/Resources/AppIcon.svg',
			'tools/codegen/codegen-windows-app-icons.cjs'
		],
		outputs: ['static/img/apps/app-cloner.ico', 'static/img/apps/encryptor.ico']
	},
	{
		// The Linux tray's row images: flag copies and app icons rendered at 32 px.
		script: 'codegen/codegen-linux-menu-icons.cjs',
		precommitInputs: [
			'static/img/flags/',
			'static/ergopti_plus/_shared/core/i18n/data/locales/',
			'static/ergopti_plus/macos/apps/App Cloner.app/Contents/Resources/AppIcon.svg',
			'static/ergopti_plus/macos/apps/Encryptor.app/Contents/Resources/AppIcon.svg',
			'tools/codegen/codegen-linux-menu-icons.cjs'
		],
		outputs: [
			...[
				'ar',
				'cs',
				'da',
				'de',
				'en',
				'es',
				'fr',
				'he',
				'hi',
				'it',
				'ja',
				'ko',
				'nl',
				'no',
				'pl',
				'pt',
				'ru',
				'sv',
				'tr',
				'uk',
				'zh'
			].map((code) => `static/ergopti_plus/_shared/menu/data/row_icons/flags/${code}.png`),
			'static/ergopti_plus/_shared/menu/data/row_icons/apps/app-cloner.png',
			'static/ergopti_plus/_shared/menu/data/row_icons/apps/encryptor.png'
		]
	},
	{
		script: 'codegen/gen-architecture-diagram.cjs',
		note: 'runs last: it describes the tree the others have just finished writing',
		outputs: ['static/ergopti_plus/docs/architecture.md']
	}
];

for (const g of GENERATORS) g.outputs = g.outputs.map(expand);

/** Every declared output path, de-duplicated. */
function allOutputs() {
	const seen = new Set();
	for (const g of GENERATORS) for (const o of g.outputs) seen.add(o);
	return [...seen].sort();
}

module.exports = { GENERATORS, allOutputs };
