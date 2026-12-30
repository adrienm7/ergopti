// tools/test/mutation/tools/structure/rules-names.test.js

/**
 * ==============================================================================
 * MODULE: The Name A Moved File Takes
 * DESCRIPTION:
 * A source file drops the prefix its new folder already says
 * (metrics/…/keystats_walker.ahk becomes walker.ahk), as long as the name left
 * still says something. A module whose name is built at run time is pinned.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { pinnedModules, strippedName } from '../../../../audit/structure/rules.cjs';

/** States one group of names, each file with the name it takes. */
function names(title, rows) {
	test(title, () => {
		assert.deepEqual(
			Object.fromEntries(Object.keys(rows).map((path) => [path, strippedName(path)])),
			rows
		);
	});
}

names('a prefix that repeats the feature, its singular or a synonym goes', {
	'ai/engine/ai_store.lua': 'store.lua',
	'core/timing/engine/timing_store.lua': 'store.lua',
	'core/i18n/engine/locale_store.lua': 'store.lua',
	'metrics/engine/metrics_store.lua': 'store.lua',
	'metrics/engine/keystats_store.ahk': 'store.ahk',
	'metrics/engine/keystat_store.ahk': 'store.ahk',
	'layouts/engine/layout_store.lua': 'store.lua',
	'layouts/engine/layouts_store.lua': 'store.lua',
	'ai/engine/llm_store.lua': 'store.lua',
	'ai/llm_store.lua': 'store.lua'
});

names('a prefix that repeats a folder on the way goes, the longest first', {
	'metrics/engine/walker/walker_frames.lua': 'frames.lua',
	'metrics/engine/readers/reader_frames.lua': 'frames.lua',
	'metrics/engine/walker/keystats_walker_frames.lua': 'frames.lua',
	'metrics/engine/tap/tap_hold/tap_hold_state.lua': 'state.lua',
	'core/logger/engine/logger_sink.lua': 'sink.lua',
	'core/logger/engine/core_sink.lua': 'core_sink.lua',
	'platform/input/input_reader.lua': 'reader.lua'
});

names('a prefix that says something new stays', {
	'menu/ui/men_rows.lua': 'men_rows.lua',
	'metrics/engine/engine_store.lua': 'engine_store.lua',
	'metrics/engine/healthcheck_x1.lua': 'healthcheck_x1.lua',
	'metrics/engine/store_metrics.lua': 'store_metrics.lua',
	'metrics/engine/metricsstore.lua': 'metricsstore.lua',
	'diagnostics/engine/healthcheck_view.lua': 'healthcheck_view.lua',
	'ai/ui/menu_rows.lua': 'menu_rows.lua',
	'ai/ui/a/a_rows.lua': 'a_rows.lua',
	'ai/ui/ab/ab_rows.lua': 'rows.lua'
});

names('a name left too short, reserved or starting with a digit is not taken', {
	'metrics/engine/metrics_a.lua': 'metrics_a.lua',
	'metrics/engine/metrics_ab.lua': 'ab.lua',
	'metrics/engine/metrics_2x.lua': 'metrics_2x.lua',
	'metrics/engine/metrics_x2.lua': 'x2.lua',
	'metrics/engine/metrics_init.lua': 'metrics_init.lua',
	'metrics/engine/metrics_core.lua': 'metrics_core.lua'
});

names('a test keeps the mark its runner looks for', {
	'tests/unit/metrics/engine/test_keystats_store.lua': 'test_store.lua',
	'tests/unit/metrics/engine/run_keystats_store.lua': 'run_store.lua',
	'tests/unit/metrics/engine/keystats_test_store.lua': 'test_store.lua',
	'tests/unit/metrics/test_metrics_store.lua': 'test_store.lua',
	'tests/unit/core/logger/engine/test_logger_sink.lua': 'test_sink.lua',
	'tests/unit/test_metrics_store.lua': 'test_metrics_store.lua'
});

names('a file outside a feature folder keeps its name', {
	'metrics_store.lua': 'metrics_store.lua',
	'zzz/zzz_store.lua': 'zzz_store.lua',
	'zzz/engine/zzz_store.lua': 'zzz_store.lua',
	'core/core_store.lua': 'core_store.lua',
	'core/logger_store.lua': 'logger_store.lua',
	'platform/input_store.lua': 'input_store.lua'
});

names('data, generated and third-party files, and other languages, keep their name', {
	'metrics/engine/metrics_store.py': 'metrics_store.py',
	'metrics/data/metrics_store.lua': 'metrics_store.lua',
	'metrics/_generated/metrics_store.lua': 'metrics_store.lua',
	'metrics/vendor/metrics_store.lua': 'metrics_store.lua',
	'metrics/mydata/metrics_store.lua': 'store.lua',
	'data/metrics_store.lua': 'metrics_store.lua'
});

test('the modules a running script names are pinned by their old name and by their file', () => {
	const pinned = pinnedModules();
	for (const pin of [
		'linux|modules.llm.profiles',
		'linux|stem:profiles',
		'macos|ui.menu.menu_llm.trigger_panel',
		'macos|stem:trigger_panel',
		'macos|modules.keymap'
	])
		assert.ok(pinned.has(pin), pin);
	for (const free of ['macos|modules.llm.profiles', 'macos|stem:profiles', 'linux|modules.keymap'])
		assert.ok(!pinned.has(free), free);
});
