// tools/build/generators/generators.cjs

/**
 * ==============================================================================
 * MODULE: Generator Registry
 * DESCRIPTION:
 * The one list of every generator in the repo and the files it writes. Consumed by `npm run gen`
 * (run them all) and by the no-drift gate (snapshot what they touch, regenerate, diff, restore).
 *
 * WHY OUTPUTS ARE DECLARED AND NOT GUESSED:
 * Some generators write far from any `_generated/` folder (build-domain.cjs writes the menu
 * manifest and `{docs}/architecture.md`), so a gate that snapshots directories would overwrite
 * those files and never restore them. Each entry states its own outputs, measured by running the
 * generator; one that gains an output updates this list, and both consumers follow.
 *
 * Register leaf generators only: build-domain.cjs is a build-and-validation aggregate the JS suite
 * covers. Registering it here repeats its generators and its validation on every drift probe.
 * Every output has one execution owner; the architecture diagram runs after those owners.
 *
 * PATHS ARE TEMPLATES:
 * An output may start with a manifest/paths.json id in braces
 * (`{ergoptia.windows}/_generated/x.ahk`); the registry expands it on load, so every consumer still
 * receives repository-relative paths and a folder move edits the manifest, not this list.
 * ==============================================================================
 */

'use strict';

const { expand } = require('../../lib/repo-paths.cjs');
const workflowPathFilters = require('../../codegen/repository/codegen-workflow-path-filters.cjs');
const embeddedPaths = require('../../codegen/repository/codegen-embedded-paths.cjs');
const remoteMirrors = require('../mounts/build-remote-mirrors.cjs');
const moduleMounts = require('../mounts/build-module-mounts.cjs');
const { readSource: readScopeSource } = require('../../lib/modules/commit-scopes.cjs');
const products = require('../../lib/product/products.cjs');
const { FEATURE_GENERATORS } = require('./feature-generators.cjs');
const { WEB_GENERATORS } = require('./web-generators.cjs');
const { HOTSTRING_GENERATORS } = require('./hotstring-generators.cjs');
const { SHORTCUT_GENERATORS } = require('./shortcut-generators.cjs');
const { METRICS_GENERATORS } = require('./metrics-generators.cjs');

/**
 * What makes one mount pass regenerate before a commit: the manifest, the generator and the
 * source and mount folders of that pass.
 * @param {'sources' | 'generated'} pass The pass.
 * @returns {string[]}
 */
function mountInputs(pass) {
	return [
		'manifest/paths.json',
		'{tools}/build/mounts/build-module-mounts.cjs',
		'{tools}/build/mounts/build-generated-mounts.cjs',
		...moduleMounts
			.passMounts(moduleMounts.mountList(), pass)
			.flatMap((mount) => [...mount.from, mount.to].map((dir) => `${dir}/`))
	];
}

/** @type {{script: string, outputs: string[], note?: string}[]} paths from tools/ and the repo root */
const GENERATORS = [
	{
		// First, so a generator reading a mounted path reads the package's bytes.
		script: 'build/mounts/build-module-mounts.cjs',
		precommitInputs: mountInputs('sources'),
		outputs: [...moduleMounts.mountOutputs('sources'), moduleMounts.ROOTS_OUTPUT]
	},
	{
		script: 'codegen/repository/codegen-repo-paths.cjs',
		outputs: [
			'{tools.lib}/_generated/repo_paths.py',
			'{tools.lib}/_generated/paths.env',
			'{ergoptia.shared}/core/text/_generated/repo_paths.lua',
			'manifest/_generated/paths.lua',
			'manifest/_generated/paths.env',
			'{ergoptia.linux}/_generated/repo_folders.sh',
			'{ergoptia.windows}/_generated/repo_paths.ahk',
			'{docs.tooling}/repo-paths.md'
		]
	},
	{ script: 'codegen/repository/codegen-embedded-paths.cjs', outputs: embeddedPaths.outputs() },
	{
		script: 'codegen/codegen-module-tests.cjs',
		precommitInputs: ['{packages}/', '{tools.lib}/drivers/driver-tests.cjs'],
		outputs: [
			'{ergoptia.windows}/tests/support/_generated/module_tests.ahk',
			'{ergoptia.windows}/tests/support/_generated/key_combinations_test.ahk',
			'{ergoptia.windows}/tests/support/_generated/process_lease_test.ahk',
			'{ergoptia.windows}/tests/support/_generated/terminal_registration_fixtures.ahk'
		]
	},
	// Copies of remote contracts at the paths installed clients fetch, once their folder has moved.
	...(remoteMirrors.mirrorOutputs().length
		? [{ script: 'build/mounts/build-remote-mirrors.cjs', outputs: remoteMirrors.mirrorOutputs() }]
		: []),
	{
		// Rewrites only the marked on.*.paths blocks of these workflows.
		script: 'codegen/repository/codegen-workflow-path-filters.cjs',
		outputs: workflowPathFilters.outputs()
	},
	{
		script: 'codegen/network/codegen-managed-python-release.cjs',
		outputs: [
			'{ai.package}/_generated/macos/engine/managed-python-release.sh',
			'{ai.package}/_generated/macos/engine/managed-python-downloads.json',
			'{ergoptia.shared}/core/lifecycle/_generated/managed_python_locator.lua'
		]
	},
	{
		script: 'codegen/network/codegen-bootstrap-retry.cjs',
		outputs: [
			'{ai.package}/_generated/macos/engine/network-retry.sh',
			'{ai.package}/_generated/macos/engine/bootstrap/retry_generated.lua'
		]
	},
	{
		// Patches the proxy expansions of release_stage.sh in place; network-retry.sh,
		// owned by the generator above, takes the same projection from it.
		script: 'codegen/network/codegen-proxy-precedence.cjs',
		outputs: ['{updater.package}/_generated/macos/adapters/release_stage.sh']
	},
	{
		script: 'codegen/network/codegen-native-http-failure-stages.cjs',
		outputs: [
			'{ergoptia.macos}/launcher/Sources/ErgoptiPlus/ManagedHTTPWorker.swift',
			'{ergoptia.macos}/core/network/adapters/native_http.py',
			'{ergoptia.shared}/core/network/native/go/native_http/transport.go'
		]
	},
	{
		script: 'codegen/network/codegen-managed-bootstrap.cjs',
		outputs: [
			'{ergoptia.macos}/launcher/Sources/ErgoptiPlus/_generated/ManagedBootstrapPolicy.generated.swift',
			'{ergoptia.shared}/core/network/native/go/native_http/managed_ollama_bootstrap.json',
			'{ergoptia.shared}/core/network/native/go/native_http/proxy_policy.json',
			'{ergoptia.shared}/core/network/native/go/native_http/managed_ollama_environment.json'
		]
	},
	{
		script: 'codegen/network/codegen-linux-native-runtime.cjs',
		outputs: [
			'{ergoptia.linux}/_generated/native_runtime.lua',
			'{ergoptia.linux}/install.sh',
			'{tools}/build/linux/build-linux-deb.sh',
			'{tools}/build/linux/build-linux-rpm.sh',
			'{tools}/build/linux/PKGBUILD',
			'{tools}/build/nix/flake.nix',
			'{tools}/build/linux/templates/linux-portable-runtime-env.sh'
		]
	},
	...HOTSTRING_GENERATORS,
	{
		script: 'codegen/menu/codegen-window-titles.cjs',
		outputs: [
			'{ergoptia.shared}/core/ui/_generated/window_titles.lua',
			'{ergoptia.windows}/_generated/window_titles.ahk',
			'{ergoptia.macos}/launcher/Sources/ErgoptiPlus/_generated/WindowTitles.generated.swift'
		]
	},
	{
		script: 'build/generators/build-features-manifest.js',
		outputs: [
			'{ergoptia.shared}/_generated/config_template.toml',
			'{ergoptia.shared}/settings/_generated/manifest_data.lua',
			'{ergoptia.linux}/_generated/config_template.toml',
			'{ergoptia.linux}/_generated/features_manifest.lua',
			'{ergoptia.macos}/_generated/config_template.toml',
			'{ergoptia.macos}/_generated/features_manifest.lua',
			'{ergoptia.windows}/_generated/config_template.toml',
			'{ergoptia.windows}/_generated/features_manifest.ahk'
		]
	},
	{
		script: 'build/generators/build-menu-manifest.js',
		outputs: [
			'{ergoptia.shared}/menu/_generated/menu_manifest.json',
			'{ergoptia.shared}/menu/_generated/startup_tray_projection.ahk'
		]
	},
	{
		// Reads menu_manifest.json, so it runs after the menu build above.
		script: 'codegen/settings/codegen-config-keys.cjs',
		outputs: [
			'{ergoptia.shared}/settings/_generated/keys.lua',
			'{ergoptia.shared}/ui/_generated/config_keys.js',
			'{tools}/lib/_generated/config_keys.cjs',
			'{ergoptia.windows}/_generated/config_keys.ahk'
		]
	},
	{
		script: 'build/generators/gen-metrics-category-aliases.cjs',
		outputs: [
			'{metrics}/_generated/metrics_general_category_aliases.json',
			'{metrics}/_generated/web/metrics_general_category_aliases.js'
		]
	},
	{
		script: 'codegen/settings/codegen-config-migration-ops.cjs',
		outputs: ['{ergoptia.windows}/_generated/config_migration_ops.ahk']
	},
	{
		script: 'codegen/layouts/codegen-key-names.cjs',
		outputs: [
			'{ergoptia.shared}/platform/_generated/key_names_data.lua',
			'{ergoptia.windows}/_generated/key_names.ahk',
			'{ergoptia.shared}/ui/_generated/key_names.js'
		]
	},
	{
		script: 'codegen/actions/codegen-home-row-hotkeys.cjs',
		outputs: ['{ergoptia.windows}/_generated/home_row_hotkeys.ahk']
	},
	{
		script: 'codegen/hotstrings/codegen-hotstring-template-registry.cjs',
		outputs: ['{ergoptia.shared}/ui/_generated/hotstring_template_registry.js']
	},
	{
		script: 'codegen/hotstrings/codegen-hotstring-import-sources.cjs',
		outputs: [
			'{ergoptia.shared}/ui/_generated/hotstring_import_sources.js',
			'{ergoptia.shared}/ui/_generated/remap_import_catalog.js',
			'{ergoptia.shared}/ui/_generated/hotstring_import_words.js'
		]
	},
	...SHORTCUT_GENERATORS,
	{
		script: 'codegen/actions/codegen-game-keys.cjs',
		outputs: [
			'{layouts}/_generated/common/engine/emulation/game_keys_data.lua',
			'{ergoptia.windows}/_generated/game_keys_names.ahk'
		]
	},
	{
		script: 'codegen/codegen-emulation-defaults-lua.cjs',
		outputs: ['{layouts}/_generated/common/engine/emulation/emulation_defaults.lua']
	},
	{
		script: 'codegen/hotstrings/codegen-terminators.cjs',
		outputs: [
			'{ergoptia.windows}/_generated/terminators.ahk',
			'{ergoptia.shared}/ui/_generated/terminators.js',
			'{layouts}/_generated/common/engine/layers/terminators_catalogue.lua'
		]
	},
	{
		script: 'codegen/ai/codegen-prompt-builder-ahk.cjs',
		outputs: ['{ergoptia.windows}/_generated/prompt_builder.ahk']
	},
	{
		script: 'codegen/codegen-ai-tables-lua.cjs',
		outputs: ['{ai.package}/_generated/common/engine/tables_data.lua']
	},
	{
		script: 'codegen/ai/codegen-llm-profiles-data-ahk.cjs',
		outputs: ['{ergoptia.windows}/_generated/llm_profiles_data.ahk']
	},
	{
		script: 'codegen/layouts/codegen-keycode-data-js.cjs',
		outputs: ['{metrics}/_generated/web/metrics_typing/keycode_data.js']
	},
	{
		script: 'codegen/layouts/codegen-studio-ngrams-contract.cjs',
		outputs: ['{metrics}/_generated/view/studio_ngrams_contract.lua']
	},
	{
		script: 'codegen/site/codegen-video-captions.cjs',
		outputs: [
			'{site_media}/film/captions.en.vtt',
			'{site_media}/film/captions.fr.vtt',
			'{site}/content/data/_generated/film-captions.json'
		]
	},
	...METRICS_GENERATORS,
	{
		script: 'codegen/hotstrings/codegen-hotstring-families.cjs',
		outputs: [
			'{metrics}/_generated/privacy/hotstring_family_data.lua',
			'{metrics}/_generated/web/metrics_hotstring_families.js',
			'{ergoptia.windows}/_generated/hotstring_families.ahk'
		]
	},
	{
		script: 'codegen/network/codegen-update-channels.cjs',
		outputs: [
			'{ergoptia.shared}/ui/_generated/update_channel_registry.js',
			'{ergoptia.windows}/_generated/update_channels.ahk',
			'{ergoptia.macos}/launcher/Sources/ErgoptiPlus/_generated/UpdateChannels.generated.swift'
		]
	},
	{
		script: 'codegen/app/codegen-exe-version-info.cjs',
		outputs: ['{ergoptia.windows}/_generated/exe_version_info.ahk']
	},
	{
		script: 'codegen/network/codegen-update-schedule.cjs',
		outputs: ['{ergoptia.windows}/_generated/update_schedule.ahk']
	},
	{
		script: 'codegen/settings/codegen-value-schema.cjs',
		outputs: [
			'{ergoptia.windows}/_generated/value_schema.ahk',
			'{ergoptia.shared}/settings/_generated/value_schema_data.lua',
			'{ergoptia.shared}/ui/_generated/value_check.js'
		]
	},
	{
		script: 'codegen/actions/codegen-touchpad-registry.cjs',
		outputs: ['{ergoptia.windows}/_generated/touchpad_registry.ahk']
	},
	{
		script: 'codegen/app/codegen-web-theme-scale.cjs',
		outputs: [
			'{ergoptia.shared}/ui/_generated/theme_scale.css',
			'{ergoptia.windows}/_generated/page_background.ahk',
			'{ergoptia.linux}/_generated/page_canvas.lua'
		]
	},
	{
		script: 'codegen/site/codegen-subject-hues.cjs',
		outputs: ['{ergoptia.shared}/ui/_generated/subject_hues.css']
	},
	{
		script: 'codegen/app/codegen-native-theme.cjs',
		outputs: [
			'{ergoptia.shared}/core/ui/_generated/native_theme_data.lua',
			'{ergoptia.windows}/_generated/native_theme.ahk'
		]
	},
	{
		script: 'codegen/actions/codegen-brightness-actions.cjs',
		outputs: ['{actions}/_generated/common/brightness_actions_data.lua']
	},
	{
		script: 'codegen/actions/codegen-program-provider-rules.cjs',
		outputs: [
			'{apps.package}/_generated/engine/program_provider_rules_data.lua',
			'{ergoptia.windows}/_generated/program_provider_rules.ahk'
		]
	},
	{
		script: 'codegen/app/codegen-secure-apps.cjs',
		outputs: [
			'{apps.package}/_generated/engine/secure_apps_data.lua',
			'{apps.package}/_generated/engine/linux_app_identities_data.lua'
		]
	},
	{
		script: 'codegen/app/codegen-adapter-errors.cjs',
		outputs: ['{ergoptia.shared}/diagnostics/_generated/adapter_errors.lua']
	},
	{
		script: 'codegen/menu/codegen-menu-row-order.cjs',
		outputs: [
			'{ergoptia.shared}/menu/engine/_generated/row_order_data.lua',
			'{ergoptia.windows}/_generated/menu_row_order.ahk'
		]
	},
	{
		script: 'codegen/menu/codegen-menu-section-header.cjs',
		outputs: [
			'{ergoptia.shared}/menu/engine/_generated/section_header_data.lua',
			'{ergoptia.windows}/_generated/menu_section_header.ahk'
		]
	},
	{
		script: 'codegen/menu/codegen-menu-capabilities.cjs',
		outputs: ['{ergoptia.shared}/menu/engine/_generated/capability_names.lua']
	},
	{
		script: 'codegen/app/codegen-file-system-ports.cjs',
		outputs: ['{ergoptia.windows}/_generated/file_system_ports.ahk']
	},
	{
		script: 'codegen/layouts/codegen-layer-editor-data-js.cjs',
		outputs: ['{editor}/_generated/layer_editor/layer_data.js']
	},
	{
		script: 'codegen/layouts/codegen-layout-composer-data-js.cjs',
		outputs: ['{editor}/_generated/layout_composer/composer_data.js']
	},
	// The data the browser engines of the packages read, in web-generators.cjs.
	...WEB_GENERATORS,
	{
		script: 'codegen/hotstrings/codegen-hotstring-catalogue-js.cjs',
		outputs: ['{analyzer}/_generated/hotstring_catalogue.js']
	},
	{
		script: 'codegen/layouts/codegen-layout-editor-tables-js.cjs',
		outputs: ['{editor}/_generated/layout_editor/key_tables.js']
	},
	{
		script: 'codegen/hotstrings/codegen-unicode-names.cjs',
		outputs: ['{editor}/_generated/layout_editor/unicode_names.js']
	},
	{
		script: 'codegen/layouts/codegen-layout-editor-klc-js.cjs',
		outputs: ['{editor}/_generated/layout_editor/klc_generator.js']
	},
	{
		script: 'codegen/layouts/codegen-layout-editor-export-assets-js.cjs',
		outputs: ['{editor}/_generated/layout_editor/export_assets.js']
	},
	{
		script: 'codegen/layouts/codegen-key-legend-js.cjs',
		outputs: ['{ergoptia.shared}/ui/_generated/key_legend.js']
	},
	{
		script: 'codegen/layouts/codegen-kbd-setup-stub-js.cjs',
		precommitSkip: 'needs makensis, which a development machine may lack; CI regenerates it',
		outputs: [
			'{editor}/_generated/layout_editor/ergopti-layout-setup.exe',
			'{editor}/_generated/layout_editor/kbd_setup_stub.js'
		]
	},
	{
		script: 'codegen/layouts/codegen-layout-editor-kbd-dll-js.cjs',
		outputs: ['{editor}/_generated/layout_editor/kbd_dll_writer.js']
	},
	{
		script: 'codegen/layouts/codegen-layout-composer-corpus.cjs',
		outputs: ['{ergoptia.shared}/tests/corpus/layouts/composer/_generated/composed.keylayout']
	},
	{
		script: 'codegen/layouts/codegen-layout-composer-check.cjs',
		outputs: ['{layouts}/_generated/common/data/composer_check/composed.keylayout']
	},
	{
		script: 'codegen/layouts/codegen-windows-keyboard-layout.cjs',
		outputs: [
			'{layouts}/_generated/windows/native/kbdergop.c',
			'{layouts}/_generated/windows/native/kbdergop.h',
			'{layouts}/_generated/windows/native/kbdergop.rc',
			'{layouts}/_generated/windows/native/kbdergop.def'
		]
	},
	{
		script: 'codegen/settings/codegen-onboarding-catalogue.cjs',
		outputs: [
			'{ergoptia.shared}/ui/_generated/onboarding_catalogue.js',
			'{ergoptia.shared}/ui/_generated/onboarding_catalogue.json'
		]
	},
	{
		script: 'codegen/settings/codegen-contracts-json.cjs',
		outputs: ['{ergoptia.shared}/core/ports/_generated/contracts.json']
	},
	{
		script: 'codegen/app/codegen-identifiers.cjs',
		outputs: [
			'{ergoptia.shared}/core/text/_generated/identifiers.lua',
			'{ergoptia.shared}/ui/_generated/identifiers.js',
			'{ergoptia.shared}/core/text/_generated/identifiers.sh',
			'{ergoptia.shared}/core/text/_generated/identifiers.py',
			'{ergoptia.macos}/launcher/Sources/ErgoptiPlus/_generated/Identifiers.generated.swift',
			'{ergoptia.windows}/_generated/identifiers.ahk'
		]
	},
	{
		script: 'codegen/app/codegen-app-dirs.cjs',
		outputs: [
			'{ergoptia.shared}/core/fs/_generated/app_dirs.lua',
			'{ergoptia.windows}/_generated/app_dirs.ahk',
			'{ergoptia.macos}/launcher/Sources/ErgoptiPlus/_generated/AppDirs.generated.swift'
		]
	},
	{
		script: 'codegen/app/codegen-registry-constants.cjs',
		outputs: [
			'{ergoptia.macos}/_generated/registry_limits.lua',
			'{ergoptia.windows}/_generated/registry_limits.ahk',
			'{ergoptia.macos}/launcher/Sources/ErgoptiPlus/_generated/LauncherTimings.generated.swift',
			'{ergoptia.linux}/_generated/launch_timings.sh'
		]
	},
	{
		script: 'codegen/metrics/codegen-log-export.cjs',
		outputs: [
			'{ergoptia.shared}/core/logger/_generated/log_export_data.lua',
			'{ergoptia.windows}/_generated/log_export_data.ahk'
		]
	},
	{
		script: 'codegen/app/codegen-locale-tables.cjs',
		outputs: [
			'{ergoptia.macos}/_generated/locale_table.lua',
			'{ergoptia.linux}/_generated/locale_table.lua',
			'{ergoptia.windows}/_generated/locale_table.ahk'
		]
	},
	{
		script: 'codegen/app/codegen-sent-secret-limits.cjs',
		outputs: [
			'{ergoptia.shared}/diagnostics/_generated/sent_secret_limits.lua',
			'{ergoptia.windows}/_generated/sent_secret_limits.ahk'
		]
	},
	{
		script: 'codegen/app/codegen-second-launch.cjs',
		outputs: ['{ergoptia.windows}/_generated/second_launch.ahk']
	},
	{
		script: 'codegen/app/codegen-linux-shell-messages.cjs',
		outputs: [
			'{ergoptia.linux}/_generated/shell_messages/ar.msg',
			'{ergoptia.linux}/_generated/shell_messages/cs.msg',
			'{ergoptia.linux}/_generated/shell_messages/da.msg',
			'{ergoptia.linux}/_generated/shell_messages/de.msg',
			'{ergoptia.linux}/_generated/shell_messages/en.msg',
			'{ergoptia.linux}/_generated/shell_messages/es.msg',
			'{ergoptia.linux}/_generated/shell_messages/fr.msg',
			'{ergoptia.linux}/_generated/shell_messages/he.msg',
			'{ergoptia.linux}/_generated/shell_messages/hi.msg',
			'{ergoptia.linux}/_generated/shell_messages/it.msg',
			'{ergoptia.linux}/_generated/shell_messages/ja.msg',
			'{ergoptia.linux}/_generated/shell_messages/ko.msg',
			'{ergoptia.linux}/_generated/shell_messages/nl.msg',
			'{ergoptia.linux}/_generated/shell_messages/no.msg',
			'{ergoptia.linux}/_generated/shell_messages/pl.msg',
			'{ergoptia.linux}/_generated/shell_messages/pt.msg',
			'{ergoptia.linux}/_generated/shell_messages/ru.msg',
			'{ergoptia.linux}/_generated/shell_messages/sv.msg',
			'{ergoptia.linux}/_generated/shell_messages/tr.msg',
			'{ergoptia.linux}/_generated/shell_messages/uk.msg',
			'{ergoptia.linux}/_generated/shell_messages/zh.msg'
		]
	},
	{
		script: 'codegen/actions/codegen-gesture-emit-actions.cjs',
		outputs: ['{ergoptia.windows}/_generated/gesture_emit_actions.ahk']
	},
	{
		script: 'codegen/actions/codegen-gesture-emit-actions-hs.cjs',
		outputs: ['{ergoptia.macos}/_generated/gesture_emit_actions.lua']
	},
	{
		script: 'codegen/actions/codegen-gesture-emit-actions-linux.cjs',
		outputs: ['{ergoptia.linux}/_generated/gesture_emit_actions.lua']
	},
	{
		script: 'codegen/actions/codegen-action-catalogue.cjs',
		outputs: [
			'{actions}/_generated/common/catalogue_data.lua',
			'{actions.catalog}/_generated/availability.md',
			'{actions}/_generated/common/refused_actions.lua',
			'{ergoptia.macos}/_generated/action_catalogue.lua',
			'{ergoptia.linux}/_generated/action_catalogue.lua',
			'{ergoptia.windows}/_generated/action_catalogue.ahk'
		]
	},
	{
		script: 'codegen/hotstrings/codegen-unicode-case.cjs',
		outputs: [
			'{ergoptia.shared}/core/text/_generated/unicode_case_data.lua',
			'{ergoptia.windows}/_generated/unicode_title.ahk'
		]
	},
	{
		script: 'codegen/layouts/codegen-hid-key-identity-hs.cjs',
		outputs: ['{ergoptia.macos}/_generated/hid_key_identity.lua']
	},
	{
		// Splices the tables between the document's GENERATED markers; the prose stays.
		script: 'codegen/network/codegen-owned-runtimes.cjs',
		outputs: ['{ergoptia.docs}/design/owned-runtimes.md']
	},
	{
		script: 'codegen/metrics/codegen-keystats-roi-case.cjs',
		precommitSkip: 'needs its qualified Node and Unicode versions; CI regenerates it',
		outputs: [
			'{metrics}/_generated/privacy/roi_case.lua',
			'{ergoptia.shared}/tests/corpus/keystats/_generated/roi_lowercase_vectors.json'
		]
	},
	{
		script: 'codegen/layouts/codegen-layout-source-emulation.cjs',
		outputs: [
			'{ergoptia.shared}/tests/corpus/layouts/source/_generated/emulation.json',
			'{ergoptia.shared}/tests/corpus/layouts/source/_generated/source_emulation.json',
			'{ergoptia.shared}/tests/corpus/layouts/source/_generated/neo2_emulation.json',
			'{ergoptia.shared}/tests/corpus/layouts/source/_generated/context_emulation.json',
			'{ergoptia.shared}/tests/corpus/layouts/source/_generated/ergopti_emulation.json'
		]
	},
	{
		script: 'codegen/metrics/codegen-keystats-roi-policy.cjs',
		outputs: ['{metrics}/_generated/privacy/roi_policy_core.lua']
	},
	{
		script: 'codegen/metrics/codegen-keystats-queries.cjs',
		outputs: [
			'{metrics}/_generated/queries.lua',
			'{ergoptia.windows}/_generated/keystats_queries.ahk'
		]
	},
	{
		script: 'codegen/settings/codegen-feature-inventory.cjs',
		outputs: [
			'{ergoptia.docs}/_generated/feature-inventory.md',
			'{ergoptia.docs}/_generated/behavior-inventory.md'
		]
	},
	{
		script: 'codegen/site/codegen-site-tokens.cjs',
		outputs: ['{site}/lib/design/_generated/tokens.css']
	},
	...FEATURE_GENERATORS,
	{
		// 2.5 s of analyses: the pre-commit regeneration runs it only when the
		// engine, its data or the selection is staged.
		script: 'codegen/site/codegen-site-layout-metrics.cjs',
		precommitInputs: [
			'{site}/content/data/catalog/layout_metrics_selection.json',
			'{analyzer}/_generated/',
			'{analyzer}/src/common/analysis_engine.js',
			'{i18n}/data/locales/en.json',
			'{tools}/codegen/site/codegen-site-layout-metrics.cjs',
			'{tools.lib}/site/site-analyzer-data.cjs'
		],
		outputs: ['{site}/content/data/_generated/layout_metrics.json']
	},
	{
		// Flattens the two files above and the analyzer's weights and corpus
		// tables into the {{data:<key>}} table, so it runs after them.
		script: 'codegen/site/codegen-site-data-keys.cjs',
		precommitInputs: [
			'{site}/content/data/',
			'{analyzer}/_generated/',
			'{analyzer}/src/common/analysis_engine.js',
			'{layouts.registry}/index.json',
			'{ergoptia.shared}/core/timing/data/constants.toml',
			'{editor}/src/common/layout_composer/reference_layouts.js',
			'{analyzer}/catalog/common/layout_library.json',
			'{tools}/codegen/site/codegen-site-data-keys.cjs',
			'{tools.lib}/layouts/analysis/hand-use.cjs',
			'{tools.lib}/layouts/analysis/key-use.cjs',
			'{tools.lib}/layouts/analysis/layout-ranks.cjs',
			'{tools.lib}/layouts/analysis/letter-chance.cjs',
			'{tools.lib}/layouts/analysis/letter-places.cjs',
			'{tools.lib}/site/site-keyboard-facts.cjs',
			'{tools.lib}/site/site-layout-facts.cjs',
			'{tools.lib}/site/site-reader-facts.cjs',
			'{tools.lib}/layouts/analysis/text-use.cjs',
			'{tools.lib}/site/site-analyzer-data.cjs'
		],
		outputs: ['{site}/content/data/_generated/data_keys.json']
	},
	{
		// The two manifest projections below were run only by hand, so a
		// manifest change shipped them stale: the parity table broke the Linux
		// parity check on dev (2026-11-23).
		script: 'codegen/settings/codegen-feature-requirements.cjs',
		outputs: ['{ergoptia.docs}/_generated/feature-requirements.md']
	},
	{
		script: 'codegen/settings/codegen-platform-parity.cjs',
		outputs: ['{ergoptia.docs}/_generated/platform-parity-table.md']
	},
	{
		script: 'codegen/settings/codegen-phone-parity.cjs',
		outputs: ['{ergoptia.docs}/_generated/phone-parity-table.md']
	},
	{
		// The only binary output: it is rewritten only when its decoded pixels change.
		script: 'codegen/app/codegen-macos-app-icon.cjs',
		precommitInputs: [
			'{site_img}/logo/logo_simple_square.svg',
			'{tools}/codegen/app/codegen-macos-app-icon.cjs'
		],
		outputs: ['{site_img}/logo/logo_macos_app_icon.png']
	},
	{
		// Binary too: each .ico is rewritten only when its decoded pixels change.
		script: 'codegen/app/codegen-windows-app-icons.cjs',
		precommitInputs: [
			'{ergoptia.macos}/apps/App Cloner.app/Contents/Resources/AppIcon.svg',
			'{ergoptia.macos}/apps/Encryptor.app/Contents/Resources/AppIcon.svg',
			'{tools}/codegen/app/codegen-windows-app-icons.cjs'
		],
		outputs: ['{site_img}/apps/app-cloner.ico', '{site_img}/apps/encryptor.ico']
	},
	{
		// Binary too: the pause badge on the paused tray logos, rewritten only when pixels change.
		script: 'codegen/menu/codegen-tray-paused-icons.cjs',
		precommitInputs: [
			'{site_img}/logo/logo_simple.svg',
			'{site_img}/logo/logo_simple_disabled.png',
			'{site_img}/logo/logo_black.png',
			'{tools}/codegen/menu/codegen-tray-paused-icons.cjs'
		],
		outputs: [
			'{ergoptia.shared}/tray/_generated/ergopti_tray_paused.png',
			'{ergoptia.shared}/tray/_generated/ergopti_tray_black.png',
			'{site_img}/logo/logo_simple_disabled.ico'
		]
	},
	{
		// The Linux tray's row images: flag copies and app icons rendered at 32 px.
		script: 'codegen/menu/codegen-linux-menu-icons.cjs',
		precommitInputs: [
			'{site_img}/flags/',
			'{ergoptia.shared}/core/i18n/data/locales/',
			'{ergoptia.macos}/apps/App Cloner.app/Contents/Resources/AppIcon.svg',
			'{ergoptia.macos}/apps/Encryptor.app/Contents/Resources/AppIcon.svg',
			'{tools}/codegen/menu/codegen-linux-menu-icons.cjs'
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
			].map((code) => `{ergoptia.shared}/menu/_generated/row_icons/flags/${code}.png`),
			'{ergoptia.shared}/menu/_generated/row_icons/apps/app-cloner.png',
			'{ergoptia.shared}/menu/_generated/row_icons/apps/encryptor.png'
		]
	},
	{
		// The task-to-path map: the paths manifest's where list and every module.json.
		script: 'codegen/repository/codegen-where.cjs',
		precommitInputs: [
			'manifest/',
			'apps/',
			'{packages}/',
			'{tools}/codegen/repository/codegen-where.cjs'
		],
		outputs: ['{docs}/WHERE.md']
	},
	{
		script: 'codegen/layouts/codegen-keyviz-bundle.cjs',
		precommitInputs: ['{keyviz}/src/', '{tools}/codegen/layouts/codegen-keyviz-bundle.cjs'],
		outputs: ['bundle.js', 'drawing.js', 'drawing.css'].map(
			(part) => `{ergoptia.shared}/ui/_generated/keyviz_${part}`
		)
	},
	{
		// The product and domain terms block of the glossary.
		script: 'codegen/repository/codegen-glossary.cjs',
		precommitInputs: ['manifest/', '{tools}/codegen/repository/codegen-glossary.cjs'],
		outputs: ['{docs}/glossary.md']
	},
	{
		// The closed commit scope list, projected for commitlint, VS Code and Zed. Its
		// transition scopes follow the app and tool folders, hence those inputs.
		script: 'codegen/repository/codegen-commit-scopes.cjs',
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
		script: 'build/mounts/build-generated-mounts.cjs',
		precommitInputs: mountInputs('generated'),
		outputs: moduleMounts.mountOutputs('generated')
	},
	{
		script: 'codegen/repository/gen-architecture-diagram.cjs',
		note: 'runs last: it describes the tree the others have just finished writing',
		outputs: ['{ergoptia}/docs/_generated/architecture.md']
	},
	{
		script: 'codegen/repository/gen-architecture-svg.cjs',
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
