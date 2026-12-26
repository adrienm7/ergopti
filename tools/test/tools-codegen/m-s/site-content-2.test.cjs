// tools/test/tools-codegen/m-s/site-content-2.test.cjs

/**
 * ==============================================================================
 * MODULE: Site Content Model Generator Tests
 * DESCRIPTION:
 * Runs a copy of codegen-site-content.cjs in a temporary tree whose readers are
 * fixtures, and states what the model must hold: the joins between sources,
 * availability and reasons per OS, the explicit gaps, the counts and every
 * refusal.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { model } = require('../helpers/site-content-fixture.cjs');

// =========================
// =========================
// ======= 1/ Counts =======
// =========================
// =========================

test('the quoted counts are computed from the model and the tracked files', (t) => {
	assert.deepEqual(model(t).counts, {
		hotstrings: 42,
		hotstring_sections: 3,
		hotstring_families: 2,
		actions: 3,
		actions_per_os: { windows: 2, macos: 2, linux: 2 },
		settings: 2,
		settings_per_os: { windows: 1, macos: 0, linux: 1 },
		settings_modules: 2,
		layouts: 2,
		ui_languages: ['en', 'fr', 'pt-BR'],
		hotstring_languages: ['de', 'en', 'fr'],
		tests: {
			js_checks: 3,
			windows_ahk_files: 2,
			macos_lua_files: 1,
			linux_lua_files: 3,
			shared_lua_files: 4
		}
	});
});
