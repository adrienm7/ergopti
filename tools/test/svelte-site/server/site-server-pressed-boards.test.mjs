// tools/test/svelte-site/server/site-server-pressed-boards.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Pressed Boards
 * DESCRIPTION:
 * The layouts of other pages drawn with keys to press: each whose whole file is
 * in the repository, read as its registry says, and every address its keys lead
 * to is one of the drawings the site makes.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { test } from 'node:test';
import repoPaths from '../../../lib/repo-paths.cjs';
import { loadServerModule } from '../support/mutation-site-server-loader.mjs';

const read = (...parts) => JSON.parse(fs.readFileSync(repoPaths.abs(...parts), 'utf8'));
const content = read('site', 'content', 'data', '_generated', 'site_content.json');
const metrics = read('site', 'content', 'data', '_generated', 'layout_metrics.json');
const translator = (language) => ({ t: (key) => `${language}:${key}` });
const { pressedBoard, pressedDrawing, pressedDrawings } = await loadServerModule(
	'pressed-boards.server.js',
	{ './data.server.js': { content }, '../i18n/index.js': { translator } }
);
const drawings = pressedDrawings();
const has = (geometry, layout, state) =>
	drawings.some(
		(drawing) =>
			drawing.geometry === geometry && drawing.layout === layout && drawing.state === state
	);
const movesOf = (svg) => {
	const [, text] = /data-board="([^"]*)"/.exec(svg);
	return JSON.parse(text.replaceAll('&quot;', '"').replaceAll('&lt;', '<').replaceAll('&amp;', '&'))
		.moves;
};
/** What the plain drawing shows on each key that types, by its code. */
const legends = (svg) =>
	[...svg.matchAll(/<text class="keyviz-legend[^>]*keyviz-kind-(?:text|dead)[^>]*>([^<]*)</g)].map(
		([, text]) => text
	);

test('the layouts whose whole file is here can be pressed, the others stay pictures', () => {
	const layouts = [...new Set(drawings.map(({ layout }) => layout))].sort();
	assert.deepEqual(layouts, ['azerty', 'bepo', 'ergol', 'ergopti', 'optimot']);
	assert.equal(pressedBoard('qwerty', 'iso', 'en', { name: 'x' }), null);
	assert.throws(
		() => pressedBoard('bepo', 'planck', 'en', { name: 'x' }),
		/no drawing on planck/,
		'a keyboard no drawing is made for'
	);
});

test('every key pressed leads to a drawing of the same layout on the same keyboard', () => {
	assert.equal(new Set(drawings.map((drawing) => JSON.stringify(drawing))).size, drawings.length);
	for (const drawing of drawings) {
		const moves = Object.values(movesOf(pressedDrawing(drawing)));
		assert.ok(moves.length > 0, JSON.stringify(drawing));
		for (const state of moves)
			assert.ok(
				state === '' || has(drawing.geometry, drawing.layout, state),
				`${JSON.stringify(drawing)} leads to ${state}`
			);
	}
	assert.equal(pressedDrawing({ geometry: 'iso', layout: 'bepo', state: 'none' }), undefined);
	assert.equal(pressedDrawing({ geometry: 'iso', layout: 'qwerty', state: 'base' }), undefined);
	assert.equal(pressedDrawing({ geometry: 'planck', layout: 'bepo', state: 'base' }), undefined);
});

test('a page’s drawing keeps its name and its marks, and says where the others are', () => {
	const keys = { KeyA: { classes: ['same-key'] } };
	const { svg, pressed } = pressedBoard('bepo', 'iso', 'fr', { name: 'board-bepo', keys });
	assert.equal(svg.match(/same-key/g).length, 1);
	assert.match(svg, /id="board-bepo/);
	assert.equal(pressed.source, '/boards/iso/bepo');
	assert.equal(pressed.words.layers.shift.name, 'fr:board.layers.shift.name');
	assert.deepEqual(
		pressed.buttons.slice(0, 2).map(({ press }) => press),
		['shift', 'option']
	);
});

test('a layout file declared on ANSI codes puts its keys where they are measured', () => {
	const { keys } = metrics.layouts.find(({ id }) => id === 'ergol');
	const shown = legends(pressedBoard('ergol', 'iso', 'en', { name: 'x' }).svg);
	const typed = (code) => keys[code]?.dead ?? keys[code];
	assert.equal(shown[0], typed('Backquote'), 'left of 1');
});
