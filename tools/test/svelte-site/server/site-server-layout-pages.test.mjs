// tools/test/svelte-site/server/site-server-layout-pages.test.mjs

/**
 * ==============================================================================
 * MODULE: Layout Pages Behavior
 * DESCRIPTION:
 * Runs lib/server/layouts.server.js with a keyboard drawing that answers what it
 * was given: what a layout's page draws, names and measures.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadServerModule } from '../support/mutation-site-server-loader.mjs';

const LAYOUTS = {
	mine: {
		name: 'Mine',
		language: 'fr',
		keys: {
			KeyQ: 'q',
			KeyW: { dead: '^' },
			KeyA: 'a',
			Semicolon: 'm',
			KeyZ: 'w',
			Comma: ';',
			Period: ':',
			Slash: '!'
		}
	},
	azerty: { name: 'Azerty', language: 'fr', keys: { KeyQ: 'a', KeyW: 'z', Space: ' ' } },
	qwerty: { name: 'Qwerty', language: 'en', keys: { KeyQ: 'q', KeyW: { dead: '¨' } } }
};
const CODES = ['KeyQ', 'KeyW', 'KeyE', 'Space'];
const seen = {};

const load = (table) =>
	loadServerModule('layouts.server.js', {
		'@ergopti/keyviz': {
			getGeometry: (id) => ({ id, keys: CODES.map((code) => ({ code })) }),
			buildViewModel: (model, geometry, options) => {
				seen.view = { model, geometry: geometry.id, options };
				return { model, geometry: geometry.id };
			},
			renderSvg: (view, options) => {
				seen.render = options;
				return `${view.model.of}@${view.geometry}`;
			},
			renderActionLegend: 'legend-of-actions'
		},
		'./data.server.js': {
			measuredLayout: (id) => LAYOUTS[id],
			metricTable: table
		},
		'./layout-keys.server.js': {
			modelOfKeys: (name, keys) => ({ of: name, keys }),
			pictureOf: (svg) => `<${svg}>`
		},
		'./pressed-boards.server.js': {
			pressedBoard: (id, geometry, language, { name }) =>
				id === 'filed' ? { svg: `${name}@${geometry}`, pressed: language } : null
		}
	});

test('a layout is drawn on the keyboard of its language, its letters row by row', async () => {
	const { layoutBoard } = await load();
	assert.equal(layoutBoard({}), undefined);
	assert.deepEqual(layoutBoard({ measured: 'mine', measuredVersion: '2' }), {
		svg: '<Mine@iso>',
		name: 'Mine 2',
		geometry: 'iso',
		rows: 'q ^ ; a m ; w ; : !'
	});
	assert.deepEqual(seen.view.options, { single: 'base' });
	assert.deepEqual(seen.render, { keyRole: 'img', id: 'layout' });
	LAYOUTS.filed = LAYOUTS.mine;
	const filed = layoutBoard({ measured: 'filed' }, 'fr');
	assert.deepEqual([filed.svg, filed.pressed], ['layout@iso', 'fr'], 'its keys can be pressed');
	const english = layoutBoard({ measured: 'qwerty' });
	assert.equal(english.name, 'Qwerty');
	assert.equal(english.geometry, 'ansi');
	assert.equal(english.svg, '<Qwerty@ansi>');
});

test('the usual layout of a language shows what its keys run', async () => {
	const { actionBoard } = await load();
	const run = { sign: 's', words: 'w', name: 'n' };
	const board = actionBoard('en', 'nav', { KeyQ: run, KeyW: run, KeyE: run });
	assert.deepEqual(board, {
		svg: '<Qwerty@ansi>',
		layout: 'qwerty',
		letters: { KeyQ: 'Q', KeyW: '¨', KeyE: '' }
	});
	assert.deepEqual(seen.view.options, {
		single: 'base',
		keys: {
			KeyQ: { action: { ...run, corner: 'Q' } },
			KeyW: { action: { ...run, corner: '¨' } },
			KeyE: { action: run }
		}
	});
	assert.deepEqual(seen.render, { keyRole: 'img', id: 'nav', actionLegend: 'legend-of-actions' });
	assert.equal(actionBoard('fr', 'nav', {}).layout, 'azerty');
});

test('a layout is measured beside the usual one of each language it was made for', async () => {
	const asked = [];
	const { layoutMeasures } = await load((...args) => {
		asked.push(args);
		return {
			rows: [
				{ id: 'other', name: 'O', values: [0, 0, 0] },
				{ id: args[3][1], name: 'Usual', values: [20, 21, 22] },
				{ id: 'mine', name: 'Mine', values: [10, 11, 12] }
			],
			metrics: [{ id: 'sfb' }, { id: 'sfs' }]
		};
	});
	assert.deepEqual(layoutMeasures('fr', { madeFor: ['fr'] }), []);
	const [fr, en] = layoutMeasures('fr', {
		measured: 'mine',
		measuredVersion: '2',
		madeFor: ['fr', 'en']
	});
	assert.deepEqual(asked[0], [
		'fr',
		'fr_wikipedia_1m',
		['sfb', 'sfs', 'lsb', 'scissors', 'redirect', 'alternation', 'home_row'],
		['mine', 'azerty']
	]);
	assert.equal(asked[1][1], 'en_wikipedia_1m');
	assert.deepEqual(asked[1][3], ['mine', 'qwerty']);
	assert.deepEqual(fr, {
		language: 'fr',
		layouts: ['Mine 2', 'Usual'],
		score: [10, 20],
		measures: [
			{ id: 'sfb', cells: [11, 21] },
			{ id: 'sfs', cells: [12, 22] }
		]
	});
	assert.equal(en.language, 'en');
});

test('a language the layout cannot type whole stops the build', async () => {
	const { layoutMeasures } = await load(() => ({ rows: [{ id: 'mine' }], metrics: [] }));
	assert.throws(
		() => layoutMeasures('en', { measured: 'mine', madeFor: ['en'] }),
		new Error('layout page: qwerty is not measured whole on en_wikipedia_1m')
	);
});
