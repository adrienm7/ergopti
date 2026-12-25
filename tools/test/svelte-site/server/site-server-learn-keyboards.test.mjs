// tools/test/svelte-site/server/site-server-learn-keyboards.test.mjs

/**
 * ==============================================================================
 * MODULE: Learn Keyboards Behaviour
 * DESCRIPTION:
 * Runs lib/server/learn-keyboards.server.js over a layout written here and a
 * drawing that answers what it was given: legends, tints, figures and tables.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadServerModule } from '../support/mutation-site-server-loader.mjs';

const LAYOUT = {
	id: 'mine',
	dead: { circ: { ' ': '^' }, none: {} },
	rows: {
		KeyA: ['a', 'A'],
		KeyB: [',', ';'],
		KeyC: [{ dead: 'circ' }, '¨'],
		KeyD: [null, 'D'],
		KeyE: [{ dead: 'missing' }],
		KeyF: ['é', 'É']
	}
};
const CODES = ['KeyA', 'KeyB', 'KeyC', 'KeyD', 'KeyE', 'KeyF', 'KeyG'];
const drawn = {};

const load = () =>
	loadServerModule('learn-keyboards.server.js', {
		'./analyzer.server.js': {
			analyzer: { engine: { libraryLayouts: () => [LAYOUT, { id: 'qwerty', rows: {} }] } }
		},
		'@ergopti/keyviz': {
			LAYOUT_CODES: CODES,
			getGeometry: (id) => ({ id, keys: CODES.slice(0, 4).map((code) => ({ code })) }),
			buildViewModel: (model, board, options) => {
				Object.assign(drawn, { model, board: board.id, options });
				return 'view';
			},
			renderSvg: (view, options) => `${view}:${options.keyRole}:${options.id}`
		},
		'./layout-keys.server.js': { pictureOf: (svg) => `[${svg}]` }
	});

test('a keycap prints the capital of a letter, else what the key types alone', async () => {
	const { keycap, layoutOf, engine } = await load();
	assert.equal(engine.libraryLayouts()[0], LAYOUT);
	assert.equal(layoutOf('mine'), LAYOUT);
	assert.throws(() => layoutOf('nope'), new Error('learn: the layout library has no nope'));
	assert.equal(keycap('mine', 'KeyA'), 'A');
	assert.equal(keycap('mine', 'KeyF'), 'É');
	assert.equal(keycap('mine', 'KeyB'), ',');
	assert.equal(keycap('mine', 'KeyC'), '^');
	assert.equal(keycap('mine', 'KeyD'), undefined);
	assert.equal(keycap('mine', 'KeyE'), undefined);
	assert.equal(keycap('mine', 'KeyG'), undefined);
});

test('a drawing shows its layout on the board it is sold on', async () => {
	const { drawKeyboard } = await load();
	const svg = drawKeyboard({
		id: 'd',
		layout: 'mine',
		keys: { KeyA: { classes: ['x'] }, KeyG: { classes: ['unseen'] } }
	});
	assert.equal(svg, '[view:img:d]');
	assert.equal(drawn.board, 'iso');
	assert.deepEqual(drawn.model, {
		name: 'mine',
		convention: 'iso',
		layers: ['base'],
		combinations: [],
		deadKeys: {},
		unmappedCodes: [],
		keys: Object.fromEntries(
			[
				['KeyA', 'A'],
				['KeyB', ','],
				['KeyC', '^'],
				['KeyF', 'É']
			].map(([code, text]) => [code, { base: { kind: 'text', text } }])
		)
	});
	assert.deepEqual(drawn.options, { single: 'base', keys: { KeyA: { classes: ['x'] } } });
	drawKeyboard({ id: 'q', layout: 'qwerty', legend: () => undefined });
	assert.equal(drawn.board, 'ansi');
	assert.deepEqual(drawn.model.keys, {});
	assert.deepEqual(drawn.options.keys, {});
	drawKeyboard({ id: 'q', layout: 'qwerty', geometry: 'ortho', legend: () => 'z' });
	assert.equal(drawn.board, 'ortho');
});

test('a tinted key keeps its edge in the whole accent at the deepest tint', async () => {
	const { tinted, DEEPEST_TINT, BETWEEN, ARROW } = await load();
	assert.equal(DEEPEST_TINT, 40);
	assert.equal(BETWEEN, '\u00a0· ');
	assert.equal(ARROW, '\u00a0→\u00a0');
	assert.deepEqual(tinted(20), {
		'--face': 'color-mix(in oklab, var(--accent) 20%, var(--raised))',
		'--glow': 'color-mix(in oklab, var(--accent) 50%, var(--edge))'
	});
});

test('a figure names its drawing and captions it, its text made safe', async () => {
	const { figure, escape } = await load();
	assert.equal(escape('<a b="c&d">'), '&#60;a b=&#34;c&#38;d&#34;&#62;');
	assert.equal(
		figure('<svg/>', 'a<b', 'c>d'),
		'<figure class="board"><div class="keyviz-root" role="img" aria-label="a&#60;b"><svg/></div><figcaption>c&#62;d</figcaption></figure>\n'
	);
});

test('a measure has a bar at its share of the greatest one', async () => {
	const { measureCells } = await load();
	const print = (value) => `${value}!`;
	assert.deepEqual(measureCells([2, -4, 1], print), [
		{ text: '2!', share: 0.5 },
		{ text: '-4!', share: 1 },
		{ text: '1!', share: 0.25 }
	]);
	assert.deepEqual(measureCells([0, 0], print), [
		{ text: '0!', share: undefined },
		{ text: '0!', share: undefined }
	]);
	assert.deepEqual(measureCells([2], print, false), [{ text: '2!', share: undefined }]);
});

test('a table names its rows and marks the columns of measures', async () => {
	const { table } = await load();
	const html = table(
		'Cap & co',
		['N', 'Text', 'Bar', 'Plain'],
		[['a<', 'x>', { text: '1&', share: 0.125 }, { text: '2' }]]
	);
	assert.equal(
		html,
		'<div class="scroll" role="region" tabindex="0" aria-label="Cap &#38; co"><table><caption>Cap &#38; co</caption><thead><tr>' +
			'<th scope="col">N</th><th scope="col">Text</th><th scope="col" class="measure gauged">Bar</th><th scope="col" class="measure">Plain</th>' +
			'</tr></thead><tbody><tr><th scope="row">a&#60;</th><td>x&#62;</td>' +
			'<td class="measure gauged"><span>1&#38;</span><span class="gauge" aria-hidden="true" style="--share:12.5%"></span></td>' +
			'<td class="measure"><span>2</span></td></tr></tbody></table></div>\n'
	);
	assert.match(
		table('c', ['a'], [['1'], ['2']]),
		/<\/tr><tr><th scope="row">2<\/th><\/tr><\/tbody>/
	);
});
