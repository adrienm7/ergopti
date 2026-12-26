// tools/test/tools-codegen/h-l/layout-editor-klc-js-computed-require.test.cjs

/**
 * ==============================================================================
 * MODULE: KLC Wrapper Computed Require Scan
 * DESCRIPTION:
 * The scan drops each literal require before looking for a computed one: what a
 * dropped call leaves behind must not hide the next one.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');
const { abs } = require('#paths');

const SOURCE = abs('generator', 'src', 'common', 'windows-keyboard-layout.cjs');

test('a computed require written right after a literal one is still refused', () => {
	const { exports: generator } = load('layouts/codegen-layout-editor-klc-js.cjs', {
		files: { [SOURCE]: "// require('./kbd-dll/shortcut-keys.cjs')require(name)\n" }
	});
	assert.throws(() => generator.buildSource(), /requires a module by a computed name/);
});
