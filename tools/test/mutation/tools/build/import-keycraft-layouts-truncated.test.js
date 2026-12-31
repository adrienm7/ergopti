// tools/test/mutation/tools/build/import-keycraft-layouts-truncated.test.js

/**
 * ==============================================================================
 * MODULE: keycraft Import Truncated File Tests
 * DESCRIPTION:
 * A file cut after its geometry line: the refusal names the missing rows, not an
 * unknown geometry, so that the maintainer looks at the right lines.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import loader from './lib/tool-loader.cjs';

const { loadTool, memoryFs } = loader;

test('a file of its geometry line alone is refused for its missing first row', () => {
	const stubs = { 'node:fs': memoryFs({ 'a.klf': '# someone\nrowstag\n' }) };
	const { exports } = loadTool('imports/import-keycraft-layouts.cjs', { stubs });
	assert.throws(() => exports.readKlf('a.klf'), {
		message: 'a.klf: row 1 has 0 keys, expected 12'
	});
});
