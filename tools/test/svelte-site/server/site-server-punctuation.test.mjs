// tools/test/svelte-site/server/site-server-punctuation.test.mjs

/**
 * ==============================================================================
 * MODULE: French Punctuation Drawings Behaviour
 * DESCRIPTION:
 * Runs punctuationBoards() of lib/server/board-use.server.js over a few keys:
 * with Shift a sign brings its no-break space, with AltGr it comes alone.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadServerModule } from '../support/mutation-site-server-loader.mjs';

const SIGNS = [';', ':', '?', '!'];
/** Four keys, each a sign with its space on Shift and the sign alone on AltGr. */
const keys = () =>
	Object.fromEntries([
		...SIGNS.map((sign, i) => [
			`K${i}`,
			{ shift: `${i % 2 ? '\u202f' : '\u00a0'}${sign}`, option: sign }
		]),
		['Other', { shift: 'A', option: 'é' }]
	]);

const load = (texts, drawn = []) =>
	loadServerModule('board-use.server.js', {
		'@ergopti/keyviz': { getGeometry: () => ({ keys: [] }) },
		'../keyboard/siteGeometry.js': { SITE_GEOMETRY: 'x' },
		'./data.server.js': {
			keyTexts: () => texts,
			markedBoard: (id, marks, layer) => {
				drawn.push({ id, marks, layer });
				return `svg ${id}`;
			}
		},
		'./driver-files.server.js': { readJson: () => ({}), repoPaths: {} }
	});

test('each layer’s signs are brought forward on its own drawing', async () => {
	const drawn = [];
	const { punctuationBoards } = await load(keys(), drawn);
	assert.deepEqual(punctuationBoards(), [
		{ id: 'shift', svg: 'svg punctuation-shift' },
		{ id: 'option', svg: 'svg punctuation-option' }
	]);
	assert.deepEqual(
		drawn.map(({ layer }) => layer),
		['shift', 'option']
	);
	for (const { marks } of drawn) {
		const forward = Object.entries(marks).filter(([, { style }]) => /40%/.test(style['--face']));
		assert.deepEqual(
			forward.map(([code]) => code),
			['K0', 'K1', 'K2', 'K3']
		);
		assert.match(marks.Other.style['--face'], / 0%/);
		assert.equal('badge' in marks.K0, false);
	}
});

test('a layer that no longer types a sign so stops the build', async () => {
	for (const [layer, typed] of [
		['shift', ';'],
		['shift', 'x\u00a0;'],
		['shift', '\u00a0;x'],
		['option', '\u00a0;'],
		['option', ';x'],
		['option', 'x;']
	]) {
		const texts = keys();
		texts.K0[layer] = typed;
		const { punctuationBoards } = await load(texts);
		assert.throws(
			punctuationBoards,
			new Error(`board: the ${layer} layer no longer types ; as the page says`),
			JSON.stringify(typed)
		);
	}
});
