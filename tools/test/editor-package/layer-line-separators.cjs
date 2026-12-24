// tools/test/editor-package/layer-line-separators.cjs

/**
 * ==============================================================================
 * MODULE: Layer Editor Line Separator Tests
 * DESCRIPTION:
 * Checks that U+2028 and U+2029, which a JavaScript regular expression takes for
 * line ends, are ordinary characters of a layer file, as they are for TOML and for
 * the Lua and AutoHotkey loaders.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Model, DATA, rootOf, refused } = require('../lib/editor-mutation-layer.cjs');
const { createSuite } = require('../lib/editor-mutation-workspace-suite.cjs');

const { test, run } = createSuite('layer editor line separator tests');

const SEPARATORS = ['\u2028', '\u2029'];

test('a value, a key and a comment hold a line separator (layer-reader-u2028)', () => {
	for (const c of SEPARATORS) {
		assert.deepEqual(rootOf(`a = "x${c}y"`), { a: `x${c}y` });
		assert.deepEqual(rootOf(`a = 'x${c}y'`), { a: `x${c}y` });
		assert.deepEqual(rootOf(`"k${c}" = 1\n'l${c}' = 2`), { [`k${c}`]: 1, [`l${c}`]: 2 });
		assert.deepEqual(rootOf(`[t] # a${c}b\na = 1 # a${c}b`), { t: { a: 1 } });
		for (const value of ['"x"', "'x'", 'true', '1', '1.5'])
			assert.equal(Object.keys(rootOf(`a = ${value} # a${c}b`)).length, 1, value);
	}
});

test('what the editor writes, it reads back', () => {
	const doc = { layers: { nav: { all: { KeyA: 'keystroke:\u2028', 'Key\u2029': 'none' } } } };
	assert.deepEqual(Model.readLayerFile(Model.serialize(doc, DATA), DATA), { doc, problem: null });
});

test('a line separator is neither a blank nor an escape', () => {
	for (const c of SEPARATORS) {
		refused(`a = true${c}`, /^line 1: a value is a one-line string/);
		refused(`[a]${c}`, /^line 1: a table header names bare keys only/);
		refused(`a = "\\${c}"`, /^line 1: .* is not a TOML escape$/s);
	}
});

run();
