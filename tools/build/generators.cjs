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
 * `_shared/menu/data/menu_manifest.json` and `{docs}/architecture.md` from its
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
const workflowPathFilters = require('../codegen/codegen-workflow-path-filters.cjs');
const remoteMirrors = require('./build-remote-mirrors.cjs');
const moduleMounts = require('./build-module-mounts.cjs');
const { readSource: readScopeSource } = require('../lib/commit-scopes.cjs');
const products = require('../lib/products.cjs');

/**
 * @type {{script: string, outputs: string[], note?: string}[]}
 * `script` is relative to tools/, `outputs` to the repo root.
 */
/**
 * What makes one mount pass regenerate before a commit: the manifest, the
 * generator and the source and mount folders of that pass.
 * @param {'sources' | 'generated'} pass The pass.
 * @returns {string[]}
 */
function mountInputs(pass) {
	return [
		'manifest/paths.json',
		'{tools}/build/build-module-mounts.cjs',
		'{tools}/build/build-generated-mounts.cjs',
		...moduleMounts
			.passMounts(moduleMounts.mountList(), pass)
			.flatMap((mount) => [...mount.from, mount.to].map((dir) => `${dir}/`))
	];
}

const GENERATORS = [
	{
		// First, so a generator reading a mounted path reads the package's bytes.
		script: 'build/build-module-mounts.cjs',
		precommitInputs: mountInputs('sources'),
		outputs: moduleMounts.mountOutputs('sources')
	},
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
	// Copies of moved remote contracts at the paths installed clients fetch,
	// registered once a contract's folder has moved (until then it writes nothing).
	...(remoteMirrors.mirrorOutputs().length
		? [{ script: 'build/build-remote-mirrors.cjs', outputs: remoteMirrors.mirrorOutputs() }]
		: []),
	{
		// Rewrites only the marked on.*.paths blocks of these workflows.
		script: 'codegen/codegen-workflow-path-filters.cjs',
		outputs: workflowPathFilters.outputs()
	},
	{
		script: 'codegen/codegen-managed-python-release.cjs',
		outputs: [
			'{ai.package}/_generated/macos/engine/managed-python-release.sh',
			'{ai.package}/_generated/macos/engine/managed-python-downloads.json',
			'{ergoptia}/_shared/core/lifecycle/engine/core/managed_python_locator.lua'
		]
	},
	{
		script: 'codegen/codegen-bootstrap-retry.cjs',
		outputs: [
			'{ai.package}/_generated/macos/engine/network-retry.sh',
			'{ai.package}/_generated/macos/engine/bootstrap/retry_generated.lua'
		]
	},
	{
		// Patches the proxy expansions of release_stage.sh in place; network-retry.sh,
		// owned by the generator above, takes the same projection from it.
		script: 'codegen/codegen-proxy-precedence.cjs',
		outputs: ['{updater.package}/_generated/macos/adapters/release_stage.sh']
	},
	{
		script: 'codegen/codegen-native-http-failure-stages.cjs',
		outputs: [
			'{ergoptia}/macos/launcher/Sources/ErgoptiPlus/ManagedHTTPWorker.swift',
			'{ergoptia}/macos/core/network/adapters/native_http.py',
			'{ergoptia}/_shared/core/network/native/go/native_http/transport.go'
		]
	},
	{
		script: 'codegen/codegen-managed-bootstrap.cjs',
		outputs: [
			'{ergoptia}/macos/launcher/Sources/ErgoptiPlus/ManagedBootstrapPolicy.generated.swift',
			'{ergoptia}/_shared/core/network/native/go/native_http/managed_ollama_bootstrap.json',
			'{ergoptia}/_shared/core/network/native/go/native_http/proxy_policy.json',
			'{ergoptia}/_shared/core/network/native/go/native_http/managed_ollama_environment.json'
		]
	},
	{
		script: 'codegen/codegen-linux-native-runtime.cjs',
		outputs: [
			'{ergoptia}/linux/_generated/native_runtime.lua',
			'{ergoptia}/linux/install.sh',
			'{tools}/build/build-linux-deb.sh',
			'{tools}/build/build-linux-rpm.sh',
			'{tools}/build/PKGBUILD',
			'{tools}/build/nix/flake.nix',
			'{tools}/build/templates/linux-portable-runtime-env.sh'
		]
	},
	{
		script: 'codegen/codegen-personal-file-descriptors.cjs',
		outputs: [
			'{hotstrings}/_generated/engine/catalogue/personal_files.lua',
			'{ergoptia}/windows/_generated/personal_file_descriptors.ahk'
		]
	},
	{
		script: 'codegen/codegen-personal-info-defaults.cjs',
		outputs: [
			'{hotstrings}/_generated/engine/personal_info/defaults.lua',
			'{ergoptia}/windows/_generated/personal_info_defaults.ahk'
		]
	},
	{
		script: 'codegen/codegen-window-titles.cjs',
		outputs: [
			'{ergoptia}/_shared/core/ui/engine/window_titles.lua',
			'{ergoptia}/windows/_generated/window_titles.ahk',
			'{ergoptia}/macos/launcher/Sources/ErgoptiPlus/WindowTitles.generated.swift'
		]
	},
	{
		script: 'build/build-features-manifest.js',
		outputs: [
			'{ergoptia}/_shared/_generated/config_template.toml',
			'{ergoptia}/_shared/settings/engine/features/manifest_data.lua',
			'{ergoptia}/linux/_generated/config_template.toml',
			'{ergoptia}/linux/_generated/features_manifest.lua',
			'{ergoptia}/macos/_generated/config_template.toml',
			'{ergoptia}/macos/_generated/features_manifest.lua',
			'{ergoptia}/windows/_generated/config_template.toml',
			'{ergoptia}/windows/_generated/features_manifest.ahk'
		]
	},
	{
		script: 'build/build-menu-manifest.js',
		outputs: [
			'{ergoptia}/_shared/menu/data/menu_manifest.json',
			'{ergoptia}/_shared/menu/data/startup_tray_projection.ahk'
		]
	},
	{
		// Reads menu_manifest.json, so it runs after the menu build above.
		script: 'codegen/codegen-config-keys.cjs',
		outputs: [
			'{ergoptia}/_shared/settings/engine/keys.lua',
			'{ergoptia}/_shared/ui/_generated/config_keys.js',
			'{tools}/lib/_generated/config_keys.cjs',
			'{ergoptia}/windows/_generated/config_keys.ahk'
		]
	},
	{
		script: 'build/gen-metrics-category-aliases.cjs',
		outputs: [
			'{metrics}/_generated/metrics_general_category_aliases.json',
			'{metrics}/_generated/web/metrics_general_category_aliases.js'
		]
	},
	{
		script: 'codegen/codegen-config-migration-ops.cjs',
		outputs: ['{ergoptia}/windows/_generated/config_migration_ops.ahk']
	},
	{
		script: 'codegen/codegen-key-names.cjs',
		outputs: [
			'{ergoptia}/_shared/platform/input/keycodes/key_names_data.lua',
			'{ergoptia}/windows/_generated/key_names.ahk',
			'{ergoptia}/_shared/ui/_generated/key_names.js'
		]
	},
	{
		script: 'codegen/codegen-hotstring-template-registry.cjs',
		outputs: ['{ergoptia}/_shared/ui/_generated/hotstring_template_registry.js']
	},
	{
		script: 'codegen/codegen-slot-roles.cjs',
		outputs: [
			'{ergoptia}/_shared/shortcuts/engine/slot_roles_data.lua',
			'{ergoptia}/windows/_generated/slot_roles.ahk'
		]
	},
	{
		script: 'codegen/codegen-game-keys.cjs',
		outputs: [
			'{ergoptia}/_shared/layouts/engine/emulation/game_keys_data.lua',
			'{ergoptia}/windows/_generated/game_keys_names.ahk'
		]
	},
	{
		script: 'codegen/codegen-terminators.cjs',
		outputs: [
			'{ergoptia}/windows/_generated/terminators.ahk',
			'{ergoptia}/_shared/layouts/engine/layers/terminators_catalogue.lua'
		]
	},
	{
		script: 'codegen/codegen-prompt-builder-ahk.cjs',
		outputs: ['{ergoptia}/windows/_generated/prompt_builder.ahk']
	},
	{
		script: 'codegen/codegen-llm-profiles-data-ahk.cjs',
		outputs: ['{ergoptia}/windows/_generated/llm_profiles_data.ahk']
	},
	{
		script: 'codegen/codegen-keycode-data-js.cjs',
		outputs: ['{ergoptia}/_shared/ui/metrics_typing/_generated/keycode_data.js']
	},
	{
		script: 'codegen/codegen-studio-ngrams-contract.cjs',
		outputs: ['{metrics}/_generated/view/studio_ngrams_contract.lua']
	},
	{
		script: 'codegen/codegen-video-captions.cjs',
		outputs: [
			'{site_media}/film/captions.en.vtt',
			'{site_media}/film/captions.fr.vtt',
			`{site.routes}/${products.name('app', 'route')}/film-captions.json`
		]
	},
	{
		script: 'codegen/codegen-ledger-rows.cjs',
		outputs: [
			'{metrics}/_generated/journal/row_format_data.lua',
			'{ergoptia}/windows/_generated/ledger_rows.ahk'
		]
	},
	{
		script: 'codegen/codegen-keystats-tokens.cjs',
		outputs: [
			'{metrics}/_generated/privacy/tokens_data.lua',
			'{ergoptia}/windows/_generated/keystats_tokens.ahk',
			'{ergoptia}/_shared/ui/metrics_typing/_generated/keystats_tokens.js'
		]
	},
	{
		script: 'codegen/codegen-update-channels.cjs',
		outputs: [
			'{ergoptia}/_shared/ui/_generated/update_channel_registry.js',
			'{ergoptia}/windows/_generated/update_channels.ahk',
			'{ergoptia}/macos/launcher/Sources/ErgoptiPlus/UpdateChannels.generated.swift'
		]
	},
	{
		script: 'codegen/codegen-exe-version-info.cjs',
		outputs: ['{ergoptia}/windows/_generated/exe_version_info.ahk']
	},
	{
		script: 'codegen/codegen-update-schedule.cjs',
		outputs: ['{ergoptia}/windows/_generated/update_schedule.ahk']
	},
	{
		script: 'codegen/codegen-value-schema.cjs',
		outputs: [
			'{ergoptia}/windows/_generated/value_schema.ahk',
			'{ergoptia}/_shared/settings/engine/value_schema_data.lua',
			'{ergoptia}/_shared/ui/value_check.js'
		]
	},
	{
		script: 'codegen/codegen-touchpad-registry.cjs',
		outputs: ['{ergoptia}/windows/_generated/touchpad_registry.ahk']
	},
	{
		script: 'codegen/codegen-native-theme.cjs',
		outputs: [
			'{ergoptia}/_shared/core/ui/engine/native_theme_data.lua',
			'{ergoptia}/windows/_generated/native_theme.ahk'
		]
	},
	{
		script: 'codegen/codegen-brightness-actions.cjs',
		outputs: ['{ergoptia}/_shared/shortcuts/engine/brightness_actions_data.lua']
	},
	{
		script: 'codegen/codegen-secure-apps.cjs',
		outputs: [
			'{ergoptia}/_shared/apps/engine/secure_apps_data.lua',
			'{ergoptia}/_shared/apps/engine/linux_app_identities_data.lua'
		]
	},
	{
		script: 'codegen/codegen-adapter-errors.cjs',
		outputs: ['{ergoptia}/_shared/diagnostics/engine/adapter_errors.lua']
	},
	{
		script: 'codegen/codegen-menu-row-order.cjs',
		outputs: [
			'{ergoptia}/_shared/menu/engine/_generated/row_order_data.lua',
			'{ergoptia}/windows/_generated/menu_row_order.ahk'
		]
	},
	{
		script: 'codegen/codegen-menu-section-header.cjs',
		outputs: [
			'{ergoptia}/_shared/menu/engine/_generated/section_header_data.lua',
			'{ergoptia}/windows/_generated/menu_section_header.ahk'
		]
	},
	{
		script: 'codegen/codegen-menu-capabilities.cjs',
		outputs: ['{ergoptia}/_shared/menu/engine/_generated/capability_names.lua']
	},
	{
		script: 'codegen/codegen-file-system-ports.cjs',
		outputs: ['{ergoptia}/windows/_generated/file_system_ports.ahk']
	},
	{
		script: 'codegen/codegen-layer-editor-data-js.cjs',
		outputs: ['{editor}/_generated/layer_editor/layer_data.js']
	},
	{
		script: 'codegen/codegen-layout-composer-data-js.cjs',
		outputs: ['{editor}/_generated/layout_composer/composer_data.js']
	},
	{
		// The browser keyboard features' CapsWord, magic-key and word-character rules.
		script: 'build/gen-keyboard-web-rules.cjs',
		outputs: [
			'{packages}/features/keyboard-web/_generated/web/keyboard_data.js',
			'{packages}/features/keyboard-web/_generated/web/text_rules.js'
		]
	},
	{
		// The recommended layer file, resolved by the reference layer loader.
		script: 'build/gen-keyboard-web-layers.cjs',
		outputs: ['{packages}/features/keyboard-web/_generated/web/nav_layers.js']
	},
	{
		// The browser tap-hold engine's catalogue, preset and timings.
		script: 'build/gen-tap-hold-web-data.cjs',
		outputs: ['{packages}/features/tap-hold/_generated/web/tap_hold_data.js']
	},
	{
		// The shipped hotstring catalogue as lazy per-family JSON for the browser.
		script: 'build/gen-hotstrings-web-catalogue.cjs',
		outputs: [
			'{hotstrings}/_generated/web/catalogue/autocorrection.json',
			'{hotstrings}/_generated/web/catalogue/distances_reduction.json',
			'{hotstrings}/_generated/web/catalogue/english_autocorrection.json',
			'{hotstrings}/_generated/web/catalogue/english_magickey.json',
			'{hotstrings}/_generated/web/catalogue/french_autocorrection.json',
			'{hotstrings}/_generated/web/catalogue/french_distancesreduction.json',
			'{hotstrings}/_generated/web/catalogue/french_magickey.json',
			'{hotstrings}/_generated/web/catalogue/index.json',
			'{hotstrings}/_generated/web/catalogue/labels.json',
			'{hotstrings}/_generated/web/catalogue/magic_key.json',
			'{hotstrings}/_generated/web/catalogue/rolls.json',
			'{hotstrings}/_generated/web/catalogue/sfbs_reduction.json'
		]
	},
	{
		// The browser typing recorder's [keystats] timings.
		script: 'build/gen-metrics-web-recorder-timings.cjs',
		outputs: ['{metrics}/_generated/web/recorder_timings.js']
	},
	{
		// The browser keylayout emulation's tables: keycodes, rows, [layout] defaults, catalogue.
		script: 'build/gen-layouts-web-emulation-data.cjs',
		precommitInputs: [
			'{ergoptia}/_shared/layouts/data/mac_keycodes.json',
			'{ergoptia}/_shared/layouts/data/keycodes/physical_keys.json',
			'{ergoptia}/_shared/settings/data/features/manifest.toml',
			'{layouts}/catalog/common/index.json',
			'{tools}/build/gen-layouts-web-emulation-data.cjs'
		],
		outputs: ['{layouts}/_generated/web/emulation_data.js']
	},
	{
		script: 'codegen/codegen-layout-analysis-data-js.cjs',
		// 13 s of the 19 s the registry takes: the pre-commit regeneration runs it
		// only when one of its sources is staged.
		precommitInputs: [
			'{ergoptia}/_shared/layouts/data/',
			'{analyzer}/catalog/',
			'{corpus}/',
			// textTables() counts the analysers' own skipgrams of each text corpus.
			'{analyzer}/src/common/analyser_scores.js',
			// sourceText() reads each corpus file as the engine counts it.
			'{analyzer}/src/common/shortcut_typing/shortcut_typing.js',
			'{tools}/codegen/codegen-layout-analysis-data-js.cjs'
		],
		outputs: [
			'{analyzer}/_generated/analysis_data.js',
			'{analyzer}/_generated/corpus_fr_don_quichotte.js',
			'{analyzer}/_generated/corpus_fr_swann.js',
			'{analyzer}/_generated/corpus_en_don_quixote.js',
			'{analyzer}/_generated/corpus_fr_nemolivier.js',
			'{analyzer}/_generated/corpus_fr_autonomy.js',
			'{analyzer}/_generated/corpus_fr_leipzig_news.js',
			'{analyzer}/_generated/corpus_fr_leipzig_wikipedia.js',
			'{analyzer}/_generated/corpus_fr_subtitles_words.js',
			'{analyzer}/_generated/corpus_en_subtitles_words.js',
			'{analyzer}/_generated/corpus_de_subtitles_words.js',
			'{analyzer}/_generated/corpus_es_subtitles_words.js',
			'{analyzer}/_generated/corpus_it_subtitles_words.js',
			'{analyzer}/_generated/corpus_code_javascript.js',
			'{analyzer}/_generated/corpus_code_python.js',
			'{analyzer}/_generated/corpus_code_rust.js',
			'{analyzer}/_generated/corpus_fr_hugo_miserables.js',
			'{analyzer}/_generated/corpus_fr_zola_germinal.js',
			'{analyzer}/_generated/corpus_fr_verne_tour_du_monde.js',
			'{analyzer}/_generated/corpus_en_austen_pride.js',
			'{analyzer}/_generated/corpus_fr_tatoeba.js',
			'{analyzer}/_generated/corpus_en_tatoeba.js',
			'{analyzer}/_generated/corpus_fr_wikipedia.js',
			'{analyzer}/_generated/corpus_en_wikipedia.js',
			'{analyzer}/_generated/corpus_de_fontane_effi_briest.js',
			'{analyzer}/_generated/corpus_de_kafka_verwandlung.js',
			'{analyzer}/_generated/corpus_es_cervantes_quijote.js',
			'{analyzer}/_generated/corpus_es_galdos_marianela.js',
			'{analyzer}/_generated/corpus_it_collodi_pinocchio.js',
			'{analyzer}/_generated/corpus_it_de_amicis_ricordi.js',
			'{analyzer}/_generated/corpus_fr_wikipedia_1m.js',
			'{analyzer}/_generated/corpus_fr_news_1m.js',
			'{analyzer}/_generated/corpus_fr_lexique_words.js',
			'{analyzer}/_generated/corpus_en_wikipedia_1m.js',
			'{analyzer}/_generated/corpus_en_news_1m.js',
			'{analyzer}/_generated/corpus_de_wikipedia_1m.js',
			'{analyzer}/_generated/corpus_es_wikipedia_1m.js',
			'{analyzer}/_generated/corpus_it_wikipedia_1m.js',
			'{analyzer}/_generated/corpus_pt_wikipedia_1m.js',
			'{analyzer}/_generated/corpus_nl_wikipedia_1m.js',
			'{analyzer}/_generated/corpus_de_news_1m.js',
			'{analyzer}/_generated/corpus_es_news_1m.js',
			'{analyzer}/_generated/corpus_it_news_1m.js',
			'{analyzer}/_generated/corpus_fr_books_words.js',
			'{analyzer}/_generated/corpus_en_books_words.js',
			'{analyzer}/_generated/corpus_de_books_words.js',
			'{analyzer}/_generated/corpus_es_books_words.js',
			'{analyzer}/_generated/corpus_it_books_words.js',
			'{analyzer}/_generated/corpus_fr_flaubert_bovary.js',
			'{analyzer}/_generated/corpus_en_carroll_alice.js',
			'{analyzer}/_generated/corpus_en_doyle_sherlock.js',
			'{analyzer}/_generated/corpus_fr_hemon_chapdelaine.js',
			'{analyzer}/_generated/corpus_fr_renard_poil_de_carotte.js',
			'{analyzer}/_generated/corpus_fr_philippe_bubu.js',
			'{analyzer}/_generated/corpus_fr_tatoeba_all.js',
			'{analyzer}/_generated/corpus_en_tatoeba_all.js',
			'{analyzer}/_generated/corpus_de_tatoeba_all.js',
			'{analyzer}/_generated/corpus_es_tatoeba_all.js',
			'{analyzer}/_generated/corpus_it_tatoeba_all.js',
			'{analyzer}/_generated/corpus_en_norvig_words.js',
			'{analyzer}/_generated/corpus_en_taskmaster_chat.js'
		]
	},
	{
		script: 'codegen/codegen-hotstring-catalogue-js.cjs',
		outputs: ['{analyzer}/_generated/hotstring_catalogue.js']
	},
	{
		script: 'codegen/codegen-layout-editor-tables-js.cjs',
		outputs: ['{editor}/_generated/layout_editor/key_tables.js']
	},
	{
		script: 'codegen/codegen-unicode-names.cjs',
		outputs: ['{editor}/_generated/layout_editor/unicode_names.js']
	},
	{
		script: 'codegen/codegen-layout-editor-klc-js.cjs',
		outputs: ['{editor}/_generated/layout_editor/klc_generator.js']
	},
	{
		script: 'codegen/codegen-layout-editor-export-assets-js.cjs',
		outputs: ['{editor}/_generated/layout_editor/export_assets.js']
	},
	{
		script: 'codegen/codegen-key-legend-js.cjs',
		outputs: ['{ergoptia}/_shared/ui/_generated/key_legend.js']
	},
	{
		script: 'codegen/codegen-kbd-setup-stub-js.cjs',
		precommitSkip: 'needs makensis, which a development machine may lack; CI regenerates it',
		outputs: [
			'{editor}/_generated/layout_editor/ergopti-layout-setup.exe',
			'{editor}/_generated/layout_editor/kbd_setup_stub.js'
		]
	},
	{
		script: 'codegen/codegen-layout-editor-kbd-dll-js.cjs',
		outputs: ['{editor}/_generated/layout_editor/kbd_dll_writer.js']
	},
	{
		script: 'codegen/codegen-layout-composer-corpus.cjs',
		outputs: ['{ergoptia}/_shared/tests/corpus/layouts/composer/composed.keylayout']
	},
	{
		script: 'codegen/codegen-layout-composer-check.cjs',
		outputs: ['{ergoptia}/_shared/layouts/data/composer_check/composed.keylayout']
	},
	{
		script: 'codegen/codegen-windows-keyboard-layout.cjs',
		outputs: [
			'{ergoptia}/windows/layouts/native/kbdergop.c',
			'{ergoptia}/windows/layouts/native/kbdergop.h',
			'{ergoptia}/windows/layouts/native/kbdergop.rc',
			'{ergoptia}/windows/layouts/native/kbdergop.def'
		]
	},
	{
		script: 'codegen/codegen-onboarding-catalogue.cjs',
		outputs: [
			'{ergoptia}/_shared/ui/_generated/onboarding_catalogue.js',
			'{ergoptia}/_shared/ui/_generated/onboarding_catalogue.json'
		]
	},
	{
		script: 'codegen/codegen-contracts-json.cjs',
		outputs: ['{ergoptia}/_shared/core/ports/contracts.json']
	},
	{
		script: 'codegen/codegen-identifiers.cjs',
		outputs: [
			'{ergoptia}/_shared/core/text/engine/identifiers.lua',
			'{ergoptia}/_shared/ui/_generated/identifiers.js',
			'{ergoptia}/_shared/core/text/data/identifiers.sh',
			'{ergoptia}/_shared/core/text/data/identifiers.py',
			'{ergoptia}/macos/launcher/Sources/ErgoptiPlus/Identifiers.generated.swift',
			'{ergoptia}/windows/_generated/identifiers.ahk'
		]
	},
	{
		script: 'codegen/codegen-app-dirs.cjs',
		outputs: [
			'{ergoptia}/_shared/core/fs/engine/app_dirs.lua',
			'{ergoptia}/windows/_generated/app_dirs.ahk',
			'{ergoptia}/macos/launcher/Sources/ErgoptiPlus/AppDirs.generated.swift'
		]
	},
	{
		script: 'codegen/codegen-registry-constants.cjs',
		outputs: [
			'{ergoptia}/macos/_generated/registry_limits.lua',
			'{ergoptia}/windows/_generated/registry_limits.ahk',
			'{ergoptia}/macos/launcher/Sources/ErgoptiPlus/LauncherTimings.generated.swift',
			'{ergoptia}/linux/_generated/launch_timings.sh'
		]
	},
	{
		script: 'codegen/codegen-log-export.cjs',
		outputs: [
			'{ergoptia}/_shared/core/logger/engine/log_export_data.lua',
			'{ergoptia}/windows/_generated/log_export_data.ahk'
		]
	},
	{
		script: 'codegen/codegen-locale-tables.cjs',
		outputs: [
			'{ergoptia}/macos/_generated/locale_table.lua',
			'{ergoptia}/linux/_generated/locale_table.lua',
			'{ergoptia}/windows/_generated/locale_table.ahk'
		]
	},
	{
		script: 'codegen/codegen-linux-shell-messages.cjs',
		outputs: [
			'{ergoptia}/linux/_generated/shell_messages/ar.msg',
			'{ergoptia}/linux/_generated/shell_messages/cs.msg',
			'{ergoptia}/linux/_generated/shell_messages/da.msg',
			'{ergoptia}/linux/_generated/shell_messages/de.msg',
			'{ergoptia}/linux/_generated/shell_messages/en.msg',
			'{ergoptia}/linux/_generated/shell_messages/es.msg',
			'{ergoptia}/linux/_generated/shell_messages/fr.msg',
			'{ergoptia}/linux/_generated/shell_messages/he.msg',
			'{ergoptia}/linux/_generated/shell_messages/hi.msg',
			'{ergoptia}/linux/_generated/shell_messages/it.msg',
			'{ergoptia}/linux/_generated/shell_messages/ja.msg',
			'{ergoptia}/linux/_generated/shell_messages/ko.msg',
			'{ergoptia}/linux/_generated/shell_messages/nl.msg',
			'{ergoptia}/linux/_generated/shell_messages/no.msg',
			'{ergoptia}/linux/_generated/shell_messages/pl.msg',
			'{ergoptia}/linux/_generated/shell_messages/pt.msg',
			'{ergoptia}/linux/_generated/shell_messages/ru.msg',
			'{ergoptia}/linux/_generated/shell_messages/sv.msg',
			'{ergoptia}/linux/_generated/shell_messages/tr.msg',
			'{ergoptia}/linux/_generated/shell_messages/uk.msg',
			'{ergoptia}/linux/_generated/shell_messages/zh.msg'
		]
	},
	{
		script: 'codegen/codegen-gesture-emit-actions.cjs',
		outputs: ['{ergoptia}/windows/_generated/gesture_emit_actions.ahk']
	},
	{
		script: 'codegen/codegen-gesture-emit-actions-hs.cjs',
		outputs: ['{ergoptia}/macos/_generated/gesture_emit_actions.lua']
	},
	{
		script: 'codegen/codegen-gesture-emit-actions-linux.cjs',
		outputs: ['{ergoptia}/linux/_generated/gesture_emit_actions.lua']
	},
	{
		// Also splices the availability table between the README's GENERATED markers.
		script: 'codegen/codegen-action-catalogue.cjs',
		outputs: [
			'{ergoptia}/_shared/shortcuts/engine/actions/catalogue_data.lua',
			'{ergoptia}/_shared/shortcuts/data/actions/README.md',
			'{ergoptia}/macos/_generated/action_catalogue.lua',
			'{ergoptia}/linux/_generated/action_catalogue.lua',
			'{ergoptia}/windows/_generated/action_catalogue.ahk'
		]
	},
	{
		script: 'codegen/codegen-unicode-case.cjs',
		outputs: [
			'{ergoptia}/_shared/core/text/engine/unicode_case/data.lua',
			'{ergoptia}/windows/_generated/unicode_title.ahk'
		]
	},
	{
		script: 'codegen/codegen-hid-key-identity-hs.cjs',
		outputs: ['{ergoptia}/macos/_generated/hid_key_identity.lua']
	},
	{
		// Splices the tables between the document's GENERATED markers; the prose stays.
		script: 'codegen/codegen-owned-runtimes.cjs',
		outputs: ['{docs}/design/owned-runtimes.md']
	},
	{
		script: 'codegen/codegen-keystats-roi-case.cjs',
		precommitSkip: 'needs its qualified Node and Unicode versions; CI regenerates it',
		outputs: [
			'{metrics}/_generated/privacy/roi_case.lua',
			'{ergoptia}/_shared/tests/corpus/keystats/roi_lowercase_vectors.json'
		]
	},
	{
		script: 'codegen/codegen-layout-source-emulation.cjs',
		outputs: [
			'{ergoptia}/_shared/tests/corpus/layouts/source/emulation.json',
			'{ergoptia}/_shared/tests/corpus/layouts/source/source_emulation.json'
		]
	},
	{
		script: 'codegen/codegen-keystats-roi-policy.cjs',
		outputs: ['{metrics}/_generated/privacy/roi_policy_core.lua']
	},
	{
		script: 'codegen/codegen-keystats-queries.cjs',
		outputs: [
			'{metrics}/_generated/queries.lua',
			'{ergoptia}/windows/_generated/keystats_queries.ahk'
		]
	},
	{
		script: 'codegen/codegen-feature-inventory.cjs',
		outputs: [
			'{docs}/feature-inventory.md',
			'{site.routes}/ergoptia/feature-inventory.json',
			'{site.routes}/ergoptia/action-inventory.json',
			'{site.routes}/ergoptia/menu-gaps.json',
			'{site.routes}/ergoptia/input-inventory.json',
			'{site.routes}/ergoptia/behavior-inventory.json',
			'{docs}/behavior-inventory.md'
		]
	},
	{
		// Reads the action inventory above, the hotstring catalogue and the
		// analyzer library, so it runs after their generators.
		script: 'codegen/codegen-site-content.cjs',
		outputs: ['{site}/content/data/_generated/site_content.json']
	},
	{
		// 2.5 s of analyses: the pre-commit regeneration runs it only when the
		// engine, its data or the selection is staged.
		script: 'codegen/codegen-site-layout-metrics.cjs',
		precommitInputs: [
			'{site}/content/data/catalog/layout_metrics_selection.json',
			'{analyzer}/_generated/',
			'{analyzer}/src/common/analysis_engine.js',
			'{i18n}/data/locales/en.json',
			'{tools}/codegen/codegen-site-layout-metrics.cjs'
		],
		outputs: ['{site}/content/data/_generated/layout_metrics.json']
	},
	{
		// Flattens the two files above and the analyzer's weights and corpus
		// tables into the {{data:<key>}} table, so it runs after them.
		script: 'codegen/codegen-site-data-keys.cjs',
		precommitInputs: [
			'{site}/content/data/',
			'{analyzer}/_generated/',
			'{analyzer}/src/common/analysis_engine.js',
			'{layouts.registry}/index.json',
			'{ergoptia.shared}/core/timing/data/constants.toml',
			'{tools}/codegen/codegen-site-data-keys.cjs'
		],
		outputs: ['{site}/content/data/_generated/data_keys.json']
	},
	{
		// The two manifest projections below were run only by hand, so a
		// manifest change shipped them stale: the parity table broke the Linux
		// parity check on dev (2026-11-23).
		script: 'codegen/codegen-feature-requirements.cjs',
		outputs: ['{docs}/design/feature-requirements.md']
	},
	{
		script: 'codegen/codegen-platform-parity.cjs',
		outputs: ['{docs}/platform-parity-table.md']
	},
	{
		// The only binary output: it is rewritten only when its decoded pixels change.
		script: 'codegen/codegen-macos-app-icon.cjs',
		precommitInputs: [
			'{site_img}/logo/logo_simple_square.svg',
			'{tools}/codegen/codegen-macos-app-icon.cjs'
		],
		outputs: ['{site_img}/logo/logo_macos_app_icon.png']
	},
	{
		// Binary too: each .ico is rewritten only when its decoded pixels change.
		script: 'codegen/codegen-windows-app-icons.cjs',
		precommitInputs: [
			'{ergoptia}/macos/apps/App Cloner.app/Contents/Resources/AppIcon.svg',
			'{ergoptia}/macos/apps/Encryptor.app/Contents/Resources/AppIcon.svg',
			'{tools}/codegen/codegen-windows-app-icons.cjs'
		],
		outputs: ['{site_img}/apps/app-cloner.ico', '{site_img}/apps/encryptor.ico']
	},
	{
		// The Linux tray's row images: flag copies and app icons rendered at 32 px.
		script: 'codegen/codegen-linux-menu-icons.cjs',
		precommitInputs: [
			'{site_img}/flags/',
			'{ergoptia}/_shared/core/i18n/data/locales/',
			'{ergoptia}/macos/apps/App Cloner.app/Contents/Resources/AppIcon.svg',
			'{ergoptia}/macos/apps/Encryptor.app/Contents/Resources/AppIcon.svg',
			'{tools}/codegen/codegen-linux-menu-icons.cjs'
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
			].map((code) => `{ergoptia}/_shared/menu/data/row_icons/flags/${code}.png`),
			'{ergoptia}/_shared/menu/data/row_icons/apps/app-cloner.png',
			'{ergoptia}/_shared/menu/data/row_icons/apps/encryptor.png'
		]
	},
	{
		// The task-to-path map: the paths manifest's where list and every module.json.
		script: 'codegen/codegen-where.cjs',
		precommitInputs: ['manifest/', 'apps/', '{packages}/', '{tools}/codegen/codegen-where.cjs'],
		outputs: ['{docs}/WHERE.md']
	},
	{
		// @ergopti/keyviz as one classic script for the pages the app hosts inline.
		script: 'codegen/codegen-keyviz-bundle.cjs',
		precommitInputs: ['{keyviz}/src/', '{tools}/codegen/codegen-keyviz-bundle.cjs'],
		outputs: ['{ergoptia}/_shared/ui/_generated/keyviz_bundle.js']
	},
	{
		// The product and domain terms block of the glossary.
		script: 'codegen/codegen-glossary.cjs',
		precommitInputs: ['manifest/', '{tools}/codegen/codegen-glossary.cjs'],
		outputs: ['{docs}/glossary.md']
	},
	{
		// The closed commit scope list, projected for commitlint, VS Code and Zed. Its
		// transition scopes follow the app and tool folders, hence those inputs.
		script: 'codegen/codegen-commit-scopes.cjs',
		precommitInputs: [
			'manifest/',
			'apps/',
			'{packages}/',
			...(readScopeSource().transition?.areas || []).map((area) => `${area}/`)
		],
		outputs: ['.commitlintrc.json', '.vscode/settings.json', '.zed/snippets/git-commit.json']
	},
	{
		// After every generator that fills a package's _generated/ folder.
		script: 'build/build-generated-mounts.cjs',
		precommitInputs: mountInputs('generated'),
		outputs: moduleMounts.mountOutputs('generated')
	},
	{
		script: 'codegen/gen-architecture-diagram.cjs',
		note: 'runs last: it describes the tree the others have just finished writing',
		outputs: ['{ergoptia}/docs/architecture.md']
	},
	{
		script: 'codegen/gen-architecture-svg.cjs',
		note: 'the module dependency graph, from the module.json registry and the imports',
		outputs: ['{docs}/architecture.svg']
	}
];

for (const g of GENERATORS) {
	g.outputs = g.outputs.map(expand);
	if (g.precommitInputs) g.precommitInputs = g.precommitInputs.map(expand);
}

/** Every declared output path, de-duplicated. */
function allOutputs() {
	const seen = new Set();
	for (const g of GENERATORS) for (const o of g.outputs) seen.add(o);
	return [...seen].sort();
}

module.exports = { GENERATORS, allOutputs };
