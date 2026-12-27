// tools/test/mutation/tools/build/import-kla-layouts-lost.test.js

/**
 * ==============================================================================
 * MODULE: KLA Import Loss Tests
 * DESCRIPTION:
 * What an import may not lose: a layout that would lose even one character on
 * the library's keyboards is listed as not imported instead of being imported
 * without it, and a rerun keeps what was stated by hand on an entry.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { plain } from './lib/load-build-tool.cjs';
import { DIR, kla, classify, left, setup } from './lib/kla-world.cjs';

test('a single character the board cannot hold leaves the whole file out', () => {
	const lone = kla('a', {}, [{ what: 'key', detail: '105 (z)' }]);
	assert.deepEqual(classify({ 'standard.demo': lone }), {
		imported: [],
		notImported: [
			left('standard.demo', "characters on keys the library's keyboards have no code for: z")
		],
		credits: {}
	});
});

test('a rerun keeps every field stated by hand, whatever its name', () => {
	// An empty name is a JSON key like any other.
	const earlier = { id: 'demo', source: 'kla', '': 'by hand', dead_keys: { acute: 1 } };
	const { load } = setup(
		{ 'standard.demo': kla('a') },
		{ library: { sources: {}, layouts: [earlier] } }
	);
	const { library } = load().exports.importInto(DIR, { credits: {} });
	const [kept] = plain(library.layouts);
	assert.deepEqual([kept[''], kept.dead_keys], ['by hand', { acute: 1 }]);
});
