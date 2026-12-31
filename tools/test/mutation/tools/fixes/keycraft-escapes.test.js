// tools/test/mutation/tools/fixes/keycraft-escapes.test.js

/**
 * ==============================================================================
 * MODULE: Keycraft Escape Lookup
 * DESCRIPTION:
 * A key named like an inherited object property is a long key, not an escape.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import loader from '../build/lib/tool-loader.cjs';

const { loadTool, memoryFs } = loader;

test('a key named « constructor » is refused like any long key', () => {
	const rows = [
		'constructor q w e r t y u i o p [',
		'2 a s d f g h j k l ; ]',
		"3 z x c v b n m , . / '",
		'4 5 6 7 8 9'
	];
	const files = memoryFs({ 'a.klf': ['rowstag', ...rows].join('\n') });
	const { exports } = loadTool('imports/import-keycraft-layouts.cjs', {
		stubs: { 'node:fs': files }
	});
	assert.throws(() => exports.readKlf('a.klf'), {
		message: 'a.klf: key "constructor" is not one ASCII character'
	});
});
