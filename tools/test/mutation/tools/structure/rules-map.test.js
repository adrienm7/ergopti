// tools/test/mutation/tools/structure/rules-map.test.js

/**
 * ==============================================================================
 * MODULE: Where The Structure Rules Send A File
 * DESCRIPTION:
 * A reader of the plan asks one question: which feature folder does this file go
 * to? Each table gives the answer for one kind of place, today's path on the left
 * and its target on the right; « stays » names the files no rule may move.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { mapPath } from '../../../../audit/structure/rules.cjs';

/** States one group of moves as a test. */
function moves(title, rows) {
	test(title, () => {
		assert.deepEqual(
			Object.fromEntries(Object.keys(rows).map((path) => [path, mapPath(path)])),
			rows
		);
	});
}

/** States one group of files that keep their place. */
function stays(title, paths) {
	moves(title, Object.fromEntries(paths.map((path) => [path, path])));
}

moves('a file of infra goes to the engine of the feature its name or folder gives', {
	// The end of a name can say more than its start.
	'windows/infra/boot_scope.ahk': 'windows/settings/engine/scope/boot_scope.ahk',
	'windows/infra/logger.ahk': 'windows/core/logger/engine/logger.ahk',
	'windows/infra/config/save.ahk': 'windows/settings/engine/save.ahk',
	'windows/infra/registry.ahk': 'windows/settings/engine/registry.ahk',
	'windows/infra/test_wpm.ahk': 'windows/metrics/engine/wpm/test_wpm.ahk',
	'windows/infra/run_wpm.ahk': 'windows/metrics/engine/wpm/run_wpm.ahk',
	'windows/infra/wpm_test.ahk': 'windows/metrics/engine/wpm/wpm_test.ahk',
	'windows/infra/version_spec.ahk': 'windows/updater/engine/version_spec.ahk',
	'windows/infra/version.test.ahk': 'windows/updater/engine/version.test.ahk'
});

moves('a folder that names a sub-module keeps its name below the feature', {
	'windows/infra/tooltip/style.ahk': 'windows/core/ui/engine/tooltip/style.ahk',
	'linux/modules/healthcheck/run.lua': 'linux/diagnostics/engine/healthcheck/run.lua',
	'windows/adapters/uia/worker.ahk': 'windows/platform/focus/uia/worker.ahk',
	'macos/platform/uia/x.lua': 'macos/platform/focus/uia/x.lua'
});

moves('a file of adapters or platform goes to the adapters of its feature', {
	'windows/adapters/clipboard.ahk': 'windows/clipboard/adapters/clipboard.ahk',
	'windows/adapters/prompt_store.ahk': 'windows/ai/adapters/prompt_store.ahk',
	'windows/infra/notifier.ahk': 'windows/platform/system/notifier.ahk',
	'macos/platform/network.lua': 'macos/core/network/adapters/network.lua',
	'macos/platform/remap.lua': 'macos/keyboard/adapters/remap.lua',
	'macos/platform/tray.lua': 'macos/tray/adapters/tray.lua'
});

moves('a platform domain takes its files without a sub-folder', {
	'windows/adapters/keyboard_hook.ahk': 'windows/platform/input/keyboard_hook.ahk',
	'windows/adapters/keyboard_hook/events.ahk': 'windows/platform/input/keyboard_hook/events.ahk',
	'linux/modules/keyboard_hook/x.lua': 'linux/platform/input/keyboard_hook/x.lua'
});

moves('a file no table places goes to the default domain of its layer', {
	'windows/platform/input': 'windows/platform/system/input',
	'windows/infra/zzz.ahk': 'windows/core/lifecycle/engine/zzz.ahk',
	'windows/infra/zzz/x.ahk': 'windows/core/lifecycle/engine/zzz/x.ahk',
	'windows/adapters/zzz.ahk': 'windows/platform/system/zzz.ahk',
	'windows/platform/zzz/x.ahk': 'windows/platform/system/zzz/x.ahk',
	'windows/platform/input.ahk': 'windows/platform/system/input.ahk'
});

moves('the remap folder of the macOS platform splits between tap-hold and the keyboard', {
	'macos/platform/remap': 'macos/keyboard/adapters/remap',
	'macos/infra/remap/tap_hold_x.lua': 'macos/keyboard/engine/tap_hold_x.lua',
	'macos/adapters/remap/tap_hold_x.lua': 'macos/keyboard/adapters/tap_hold_x.lua',
	'macos/platform/remap/tap_hold_engine.lua': 'macos/tap_hold/engine/tap_hold_engine.lua',
	'macos/platform/remap/deep/tap_hold_engine.lua': 'macos/keyboard/engine/deep/tap_hold_engine.lua',
	'macos/platform/remap/old_tap_hold.lua': 'macos/keyboard/engine/old_tap_hold.lua',
	'macos/platform/remap/data/rules.json': 'macos/keyboard/data/rules.json',
	'macos/platform/remap/runtime_state.lua': 'macos/keyboard/adapters/runtime/runtime_state.lua',
	'macos/platform/remap/guardian.lua': 'macos/keyboard/adapters/runtime/guardian.lua',
	'macos/platform/remap/ke_cli.lua': 'macos/keyboard/adapters/karabiner/ke_cli.lua',
	'macos/platform/remap/my_guardian.lua': 'macos/keyboard/engine/my_guardian.lua',
	'macos/platform/remap/deep/runtime_state.lua': 'macos/keyboard/engine/deep/runtime_state.lua',
	'macos/platform/remap/altgr.lua': 'macos/keyboard/engine/keys/altgr.lua',
	'macos/platform/network/native_http.py': 'macos/core/network/adapters/native_http.py',
	'macos/platform/tray/icon.lua': 'macos/tray/adapters/icon.lua'
});

moves('the keymap module splits between the layouts, the expander and the owners it names', {
	'macos/modules/keymap/layout': 'macos/layouts/engine/layout',
	'macos/modules/keymap/llm/x.lua': 'macos/hotstrings/engine/expander/llm/x.lua',
	'macos/modules/keymap/init.lua': 'macos/hotstrings/engine/expander/init.lua',
	'macos/modules/keymap/zzz.lua': 'macos/hotstrings/engine/expander/zzz.lua',
	'macos/modules/keymap/registry.lua': 'macos/hotstrings/engine/expander/registry.lua',
	'macos/modules/keymap/registry_groups.lua':
		'macos/hotstrings/engine/expander/registry_groups.lua',
	'macos/modules/keymap/config_store.lua': 'macos/settings/engine/config_store.lua',
	'macos/modules/keymap/llm_bridge.lua': 'macos/ai/engine/llm_bridge.lua',
	'macos/modules/keymap/deep/llm_bridge.lua':
		'macos/hotstrings/engine/expander/deep/llm_bridge.lua',
	'macos/modules/keymap/layout/rows.lua': 'macos/layouts/engine/rows.lua',
	'macos/modules/keymap/layout/deep/rows.lua': 'macos/layouts/engine/deep/rows.lua',
	'macos/modules/keymap/keylayout/reader.lua': 'macos/layouts/engine/keylayout/reader.lua'
});

moves('a module goes to the engine of its feature, or to its adapters when it binds the OS', {
	'macos/modules/dynamic_hotstrings/fields/city.lua':
		'macos/hotstrings/engine/dynamic/fields/city.lua',
	'linux/modules/gestures/recognizer.lua': 'linux/gestures/engine/recognizer.lua',
	'linux/modules/gestures/touchpad.lua': 'linux/gestures/adapters/touchpad.lua',
	'linux/modules/metrics/deep/raw_x.lua': 'linux/metrics/adapters/deep/raw_x.lua',
	'linux/modules/wpm_live.lua': 'linux/metrics/engine/wpm/wpm_live.lua',
	// The entry point of a feature stays at its root.
	'linux/modules/gestures.lua': 'linux/gestures/gestures.lua',
	'linux/modules/healthcheck.lua': 'linux/diagnostics/healthcheck.lua',
	'linux/modules/auto_click.lua': 'linux/shortcuts/engine/actions/auto_click.lua',
	'linux/modules/ocr_capture.lua': 'linux/shortcuts/engine/actions/ocr_capture.lua'
});

stays('a module no table knows stays for review', [
	'linux/modules/zzz/run.lua',
	'linux/modules/zzz.lua',
	'linux/modules/auto_click/x.lua',
	'linux/modules/ocr_captures.lua',
	'linux/modules/my_auto_click.lua',
	'linux/modules/auto_click_lua',
	'linux/modules/auto_click.lua.bak',
	'macos/modules/keymap.lua'
]);

moves('a window goes to the ui folder of its feature', {
	'windows/ui/test_changelog/x.ahk': 'windows/core/ui/ui/test_changelog/x.ahk',
	'windows/ui/changelog/bridge.ahk': 'windows/updater/ui/changelog/bridge.ahk',
	'windows/ui/tooltip.ahk': 'windows/core/ui/ui/tooltip.ahk',
	'windows/ui/zzz/x.ahk': 'windows/core/ui/ui/zzz/x.ahk',
	'windows/ui/metrics/x.ahk': 'windows/metrics/ui/x.ahk',
	'windows/ui/shortcuts.ahk': 'windows/core/ui/ui/shortcuts.ahk',
	'windows/ui/healthcheck/x.ahk': 'windows/diagnostics/ui/healthcheck/x.ahk',
	'windows/ui/sqlite/x.ahk': 'windows/core/fs/ui/sqlite/x.ahk'
});

moves('a section of the tray menu goes to its feature, the builder stays', {
	'macos/ui/menu/menu_llm/models_list.lua': 'macos/ai/ui/menu/models/models_list.lua',
	'macos/ui/menu/menu_llm/zzz.lua': 'macos/ai/ui/menu/zzz.lua',
	'macos/ui/menu/menu_gestures.lua': 'macos/gestures/ui/menu/menu_gestures.lua',
	'macos/ui/menu/gesture_scope.lua': 'macos/gestures/ui/menu/gesture_scope.lua',
	'macos/ui/menu/my_menu_gestures.lua': 'macos/menu/ui/my_menu_gestures.lua',
	'macos/ui/menu/deep/menu_gestures.lua': 'macos/menu/ui/deep/menu_gestures.lua',
	'macos/ui/menu/menu_builder.lua': 'macos/menu/ui/builder/menu_builder.lua',
	'macos/ui/menu/zzz.lua': 'macos/menu/ui/zzz.lua',
	'macos/ui/menu.lua': 'macos/menu/ui/menu.lua',
	'macos/ui/tray/menu_gestures.lua': 'macos/tray/ui/menu_gestures.lua',
	'macos/ui/tray/menu_llm/x.lua': 'macos/tray/ui/menu_llm/x.lua'
});

moves('a compiled source goes to the native folder of its feature', {
	'windows/native/keyboard_layout/x/a.c': 'windows/layouts/native/keyboard_layout/x/a.c',
	'windows/native/archive_output/a.c': 'windows/updater/native/archive_output/a.c',
	'windows/native/nav_event_owner/a.c': 'windows/platform/native/nav_event_owner/a.c',
	'windows/native/script_assemblies/a.cs': 'windows/shortcuts/native/script_assemblies/a.cs',
	'windows/native/foo.cs': 'windows/shortcuts/native/foo.cs'
});

moves('a driver data file goes to the data folder of its feature, settings by default', {
	'windows/data/field_checks.json': 'windows/diagnostics/data/field_checks.json',
	'windows/data/privacy_panes.json': 'windows/onboarding/data/privacy_panes.json',
	'windows/data/generate_models.py': 'windows/ai/data/generate_models.py',
	'windows/data/my_field_checks.json': 'windows/settings/data/my_field_checks.json',
	'windows/data/my_privacy_panes.json': 'windows/settings/data/my_privacy_panes.json',
	'windows/data/my_generate_models.json': 'windows/settings/data/my_generate_models.json'
});

stays('a file outside the layers keeps its place', [
	'windows/driver.ahk',
	'windows/infra',
	'windows/zzz/x.ahk',
	'windows/zzz/infra/logger.ahk',
	'windows/native/foo/bar.cs',
	'windows/data/deep/field_x.json',
	'android/infra/logger.lua'
]);

moves('the Linux folders join their roots, and only on Linux', {
	'linux/desktop_focus/gnome/metadata.json': 'linux/platform/desktop_focus/gnome/metadata.json',
	'linux/bin/launch.sh': 'linux/install/launch.sh',
	'macos/desktop_focus/x.lua': 'macos/desktop_focus/x.lua',
	'macos/bin/launch.sh': 'macos/bin/launch.sh'
});

moves('a test follows the code it covers, in its own kind of suite', {
	'windows/tests/unit/infra/config/test_save.ahk':
		'windows/tests/unit/settings/engine/test_save.ahk',
	'windows/tests/meta/adapters/test_crypto.ahk':
		'windows/tests/meta/core/crypto/adapters/test_crypto.ahk',
	'windows/tests/integration/ui/changelog/test_x.ahk':
		'windows/tests/integration/updater/ui/changelog/test_x.ahk',
	'windows/tests/contract/modules/gestures/test_x.ahk':
		'windows/tests/contract/gestures/engine/test_x.ahk',
	'windows/tests/e2e/infra/test_wpm.ahk': 'windows/tests/e2e/metrics/engine/wpm/test_wpm.ahk',
	'windows/tests/fixtures/modules/llm/x.json': 'windows/tests/fixtures/ai/engine/x.json',
	'windows/tests/support/infra/config/x.ahk': 'windows/tests/support/settings/engine/x.ahk',
	'windows/tests/support/adapters/crypto.ahk':
		'windows/tests/support/core/crypto/adapters/crypto.ahk',
	'windows/tests/support/platform/tray/x.lua': 'windows/tests/support/tray/adapters/x.lua',
	'windows/tests/support/ui/metrics/x.ahk': 'windows/tests/support/metrics/ui/x.ahk'
});

moves('loose test data goes to the feature its name starts with', {
	'windows/tests/fixtures/keystats_a.json': 'windows/tests/fixtures/metrics/keystats_a.json',
	'windows/tests/support/test_ollama_stub.lua': 'windows/tests/support/ai/test_ollama_stub.lua',
	'windows/tests/support/fixture_ollama.lua': 'windows/tests/support/ai/fixture_ollama.lua',
	'windows/tests/support/spec_ollama.lua': 'windows/tests/support/ai/spec_ollama.lua',
	'windows/tests/hardware/touchpad_run.py': 'windows/tests/hardware/gestures/touchpad_run.py'
});

stays('test files that name no layer and no feature keep their place', [
	'windows/tests/run_all.ahk',
	'windows/tests/unit/test_x.ahk',
	'windows/tests/e2e/zzz/test_x.ahk',
	'windows/tests/fixtures/zzz.json',
	'windows/tests/fixtures/deep/keystats.json',
	'windows/tests/hardware/infra/config/x.ahk',
	'windows/tests/fixtures/zzz/infra/config/x.ahk',
	'windows/tests/zzz/ai/x.ahk',
	'windows/old/tests/unit/infra/logger.ahk',
	'windows/old/tests/fixtures/infra/config/x.ahk',
	'windows/old/tests/fixtures/keystats_a.json'
]);

moves('a file split out of a crowded folder is found by its name', {
	'windows/infra/config/nullconfig_save.ahk': 'windows/settings/engine/nullconfig_save.ahk',
	'windows/infra/metrics/keystats_walker.ahk': 'windows/metrics/engine/walker/keystats_walker.ahk',
	'windows/infra/metrics/my_keystats_walker.ahk': 'windows/metrics/engine/my_keystats_walker.ahk',
	'windows/infra/config/config_migrate.test.ahk':
		'windows/settings/engine/migration/config_migrate.test.ahk',
	'macos/modules/llm/llm_api_x.lua': 'macos/ai/engine/api/llm_api_x.lua',
	'macos/modules/llm/llm_request_plan.lua': 'macos/ai/engine/llm_request_plan.lua',
	// The installers share one folder: each finds the others beside itself.
	'macos/modules/llm/ensure-ollama.sh': 'macos/ai/engine/ensure-ollama.sh'
});

moves('a folder entry point is never split away from its folder', {
	'windows/infra/network/init.ahk': 'windows/core/network/engine/init.ahk',
	'macos/modules/remap/init.lua': 'macos/keyboard/engine/init.lua',
	'macos/modules/remap/init.ahk': 'macos/keyboard/engine/init.ahk',
	'macos/modules/remap/init.txt': 'macos/keyboard/engine/runtime/init.txt',
	'macos/modules/remap/init.lua.txt': 'macos/keyboard/engine/runtime/init.lua.txt',
	'macos/ui/menu/init.lua': 'macos/menu/ui/init.lua'
});

stays('a file already in its feature folder is never moved twice', [
	'windows/platform/native/a.c',
	'windows/platform/desktop_focus/x.ahk',
	'windows/tests/unit/platform/native/test_x.ahk',
	'windows/tests/fixtures/platform/native/x.json',
	'_shared/tap_hold/engine/x.ahk',
	'windows/core/logger/x.ahk',
	'windows/platform/input/x.ahk',
	'windows/ai/x.ahk',
	'macos/apps/bundled/Foo.app/x',
	'windows/tests/unit/ai/test_x.ahk',
	'windows/tests/hardware/metrics/x.ahk',
	'_shared/core/ports/x.json',
	'_shared/core/features.json',
	'_shared/tests/corpus/x',
	'_shared/tests/fixtures/x',
	'_shared/tests/conformance/x',
	'_shared/tests/lua/metrics/x.lua',
	'_shared/tests/lua/x.lua'
]);

moves('the shared Lua sources join the engine of their feature', {
	'_shared/lua/test_updater/x.lua': '_shared/updater/engine/test_updater/x.lua',
	'_shared/lua/keymap/rows.lua': '_shared/layouts/engine/rows.lua',
	'_shared/lua/dynamic_hotstrings/date.lua': '_shared/hotstrings/engine/dynamic/date.lua',
	'_shared/lua/hotstring_engine/trie.lua': '_shared/hotstrings/engine/matcher/trie.lua',
	'_shared/lua/hotstring_engine.lua': '_shared/hotstrings/engine/matcher/hotstring_engine.lua',
	'_shared/lua/dynamic_hotstrings.lua': '_shared/hotstrings/engine/dynamic/dynamic_hotstrings.lua',
	'_shared/lua/llm/api_x.lua': '_shared/ai/engine/api/api_x.lua',
	'_shared/lua/healthcheck/x.lua': '_shared/diagnostics/engine/healthcheck/x.lua',
	'_shared/lua/json.lua': '_shared/core/text/engine/json.lua',
	'_shared/lua/personal_toml/x.lua': '_shared/settings/engine/personal_toml/x.lua',
	'_shared/lua/test_wpm/x.lua': '_shared/metrics/engine/test_wpm/x.lua'
});

moves('the shared Lua contracts join the shared test tree, by feature', {
	'_shared/lua/test/keystats_contract.lua': '_shared/tests/lua/metrics/keystats_contract.lua',
	'_shared/lua/test/logger_x.lua': '_shared/tests/lua/core/logger_x.lua',
	'_shared/lua/test/timings_x.lua': '_shared/tests/lua/core_timing/timings_x.lua',
	'_shared/lua/test/zzz.lua': '_shared/tests/lua/zzz.lua',
	'_shared/lua/test/deep/keystats.lua': '_shared/tests/lua/deep/keystats.lua'
});

moves('the shared data joins the data folder of its feature', {
	'_shared/modules/hotstrings/a/b.toml': '_shared/hotstrings/data/catalogue/a/b.toml',
	'_shared/modules/hotstrings.json': '_shared/hotstrings/data/hotstrings.json',
	'_shared/modules/llm/x.json': '_shared/ai/data/x.json',
	'_shared/modules/actions/x.toml': '_shared/shortcuts/data/actions/x.toml',
	'_shared/modules/personal_info/x.toml': '_shared/hotstrings/data/personal_info/x.toml',
	'_shared/data/hotstrings/x.toml': '_shared/hotstrings/data/autocorrection/x.toml',
	'_shared/data/llm/x.json': '_shared/ai/data/llm/x.json',
	'_shared/data/timings.json': '_shared/core/timing/data/timings.json',
	'_shared/data/locales/en.json': '_shared/core/i18n/data/locales/en.json',
	'_shared/core/config_schema/m/x.toml': '_shared/settings/data/config_schema/m/x.toml',
	'_shared/core/domain/x.toml': '_shared/core/text/data/domain/x.toml',
	'_shared/keymap/x.json': '_shared/layouts/data/x.json',
	'_shared/tap_hold/x.json': '_shared/tap_hold/data/x.json',
	'_shared/assets/icon.png': '_shared/tray/data/icon.png'
});

moves('the shared sources of other languages join the feature they serve', {
	'_shared/ahk/tap_hold/x.ahk': '_shared/tap_hold/engine/x.ahk',
	'_shared/ahk/zzz.ahk': '_shared/settings/engine/zzz.ahk',
	'_shared/python/network_proxy.py': '_shared/core/network/adapters/python/network_proxy.py',
	'_shared/python/my_network_proxy.py': '_shared/ai/adapters/python/my_network_proxy.py',
	'_shared/go/native_http/go.mod': '_shared/core/network/native/go/native_http/go.mod',
	'_shared/native/http/x.c': '_shared/core/network/native/x.c'
});

stays('the shared pages and what no table knows keep their place', [
	'_shared/data/test_timings/x.json',
	'_shared/ui/changelog/x.js',
	'_shared/lua/test_support/x.lua',
	'_shared/lua/tests/x.lua',
	'_shared/lua/keymap.lua',
	'_shared/lua/zzz.lua',
	'_shared/lua/zzz/x.lua',
	'_shared/modules/zzz/x.json',
	'_shared/data/zzz.json',
	'_shared/core/zzz.json',
	'_shared/zzz/x'
]);

moves('a shared file in a folder of its own keeps that folder and its name', {
	'_shared/keymap/a/b.json': '_shared/layouts/data/a/b.json',
	'_shared/assets/a/icon.png': '_shared/tray/data/a/icon.png',
	'_shared/ahk/a/b.ahk': '_shared/settings/engine/a/b.ahk',
	'_shared/python/a/b.py': '_shared/ai/adapters/python/a/b.py',
	'_shared/python/network_proxy/b.py': '_shared/core/network/adapters/python/network_proxy/b.py',
	'_shared/native/x.c': '_shared/core/network/native/x.c'
});
