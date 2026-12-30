// tools/test/svelte-site/server/site-server-board-use.test.mjs

/**
 * ==============================================================================
 * MODULE: Board Use And Board Layers Behavior
 * DESCRIPTION:
 * Runs lib/server/board-use.server.js over a small keyboard and corpus, and
 * lib/server/board-layers.server.js over a small list of layers.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadServerModule } from '../support/mutation-site-server-loader.mjs';

// Code: hand, finger, row, what it types alone and with Shift.
const BOARD = [
	['P', 'left', 'pinky', 1, 'a', 'A'],
	['R', 'left', 'ring', 1, 'b', 'B'],
	['M', 'left', 'middle', 1, 'c', 'C'],
	['I', 'left', 'index', 1, 'd', 'D'],
	['UP', 'left', 'ring', 0, 'u', 'U'],
	['RI', 'right', 'index', 1, 'h', 'H'],
	['RM', 'right', 'middle', 1, 'j', 'J'],
	['RR', 'right', 'ring', 1, 'k', 'K'],
	['T', 'left', 'thumb', 1, 't', 'T'],
	['SAME', 'right', 'pinky', 3, '1', '1']
];
const texts = Object.fromEntries(BOARD.map(([code, , , , base, shift]) => [code, { base, shift }]));
const geometry = {
	keys: [
		...BOARD.map(([code, hand, finger, y]) => ({ code, hand, finger, y })),
		// A key the layout does not fill, on a finger that rolls.
		{ code: 'NONE', hand: 'left', finger: 'index', y: 1 }
	]
};

const chars = { a: 30, A: 10, b: 20, c: 5, C: 3, d: 2, h: 10, 1: 15, z: 5, ' ': 900, '\n': 50 };
const bigrams = {
	ab: 50,
	ba: 40,
	bc: 30,
	cd: 20,
	hj: 60,
	jk: 10,
	dc: 9,
	kj: 1,
	ac: 500, // two fingers apart
	aa: 500, // one finger twice
	au: 500, // another row
	dj: 500, // another hand, the neighboring finger
	ta: 500, // a thumb
	az: 500, // a character no key types
	'a ': 700
};
const trigrams = { abc: 8, dcb: 9, bcd: 7, hjk: 6, aba: 500, abd: 500, abu: 500, ' ab': 700 };
const corpus = { chars, bigrams, trigrams };

const boards = [];
const reads = [];
const use = await loadServerModule('board-use.server.js', {
	'@ergopti/keyviz': {
		getGeometry: (id) => {
			assert.equal(id, 'site-geometry');
			return geometry;
		}
	},
	'../keyboard/siteGeometry.js': { SITE_GEOMETRY: 'site-geometry' },
	'./data.server.js': {
		keyTexts: () => texts,
		markedBoard: (id, keys) => {
			boards.push([id, keys]);
			return `svg ${id}`;
		}
	},
	'./driver-files.server.js': {
		readJson: (path) => {
			reads.push(path);
			return corpus;
		},
		repoPaths: { abs: (...parts) => parts.join('/') }
	}
});

const words = {
	t: (key, vars) => (vars ? `${key} ${JSON.stringify(vars)}` : key),
	number: (value, options) => `${value}|${JSON.stringify(options)}`
};
const tint = (amount) => ({
	'--face': `color-mix(in oklab, var(--accent) ${amount}%, var(--raised))`,
	'--glow': 'var(--edge)'
});
// Every character but the spaces and line ends.
const CHARS = 100;
const sum = (counts) =>
	Object.entries(counts)
		.filter(([text]) => !/[ \n]/.test(text))
		.reduce((total, [, count]) => total + count, 0);

test('the frequency drawing tints each key by its share of the busiest', () => {
	const draw = use.useBoards().get('frequency');
	assert.equal(draw(), 'svg frequency');
	const [id, keys] = boards.at(-1);
	assert.equal(id, 'frequency');
	assert.deepEqual(keys, {
		P: { style: tint(40) },
		R: { style: tint(20) },
		M: { style: tint(8) },
		I: { style: tint(2) },
		UP: { style: tint(0) },
		RI: { style: tint(10) },
		RM: { style: tint(0) },
		RR: { style: tint(0) },
		T: { style: tint(0) },
		SAME: { style: tint(15) }
	});
	assert.ok(reads.includes('corpus.languages/french/frequency/leipzig/fr_wikipedia_2021_1M.json'));
});

test('the groups name the busiest keys and the most frequent rolls', () => {
	const [first, rolls] = use.useGroups(words);
	const percent = (share) => `${share}|{"style":"percent"}`;
	assert.deepEqual(first, {
		id: 'use',
		layers: [
			{
				id: 'frequency',
				name: 'board.layers.frequency.name',
				caption: `board.layers.frequency.caption ${JSON.stringify({
					first: `A\u00a0(${percent(40 / CHARS)})`,
					second: `B\u00a0(${percent(20 / CHARS)})`,
					third: `1\u00a0(${percent(15 / CHARS)})`
				})}`
			}
		]
	});
	assert.equal(rolls.id, 'rolls');
	assert.deepEqual(
		rolls.layers.map(({ id }) => id),
		[
			'roll-dcb',
			'roll-abc',
			'roll-bcd',
			'roll-hj',
			'roll-ab',
			'roll-ba',
			'roll-bc',
			'roll-cd',
			'roll-jk'
		]
	);
	const share = (count, kind) =>
		`${count / sum(kind)}|{"style":"percent","maximumFractionDigits":1}`;
	assert.deepEqual(rolls.layers[0], {
		id: 'roll-dcb',
		name: 'D C B',
		caption: `board.roll_caption.triple ${JSON.stringify({
			letters: 'D, C, B',
			share: share(9, trigrams)
		})}`
	});
	assert.deepEqual(rolls.layers[3], {
		id: 'roll-hj',
		name: 'H J',
		caption: `board.roll_caption.pair ${JSON.stringify({
			letters: 'H, J',
			share: share(60, bigrams)
		})}`
	});
});

test('each roll draws its keys numbered in the order pressed', () => {
	const all = use.useBoards();
	assert.deepEqual([...all.keys()].slice(0, 3), ['frequency', 'roll-dcb', 'roll-abc']);
	assert.equal(all.size, 10);
	assert.equal(all.get('roll-dcb')(), 'svg roll-dcb');
	const [id, keys] = boards.at(-1);
	assert.equal(id, 'roll-dcb');
	const expected = Object.fromEntries(Object.keys(texts).map((code) => [code, { style: tint(0) }]));
	expected.I = { style: tint(40), badge: '1' };
	expected.M = { style: tint(40), badge: '2' };
	expected.R = { style: tint(40), badge: '3' };
	assert.deepEqual(keys, expected);
});

const LAYERS = [
	{ id: 'base', dead: null },
	{ id: 'shift', dead: null },
	{ id: 'dead-grave', dead: 'grave' },
	{ id: 'all', dead: null }
];
const workBoards = new Map([['roll-ab', () => 'roll svg']]);
let language;
const layers = await loadServerModule('board-layers.server.js', {
	'#lib/i18n/index.js': {
		translator: (asked) => {
			language = asked;
			return words;
		}
	},
	'#lib/navigation.js': { ROUTES: { layout: '/layout' } },
	'./board-states.server.js': {
		boardWords: (t, names) => ({ said: t('x'), names }),
		startButtons: (model, given) => [{ model, given }]
	},
	'./board-use.server.js': {
		useBoards: () => workBoards,
		useGroups: (given) => {
			assert.equal(given, words);
			return [{ id: 'use', layers: [] }];
		}
	},
	'./data.server.js': {
		boardLayers: () => LAYERS,
		deadKeyNames: () => ({ s1_grave: 'grave' }),
		drawnLayers: () => [...LAYERS.map(({ id }) => id), 'dead-grave-base'],
		layoutModel: () => 'model',
		layerBoard: (id) => (LAYERS.some((layer) => layer.id === id) ? `layer ${id}` : undefined)
	}
});

test('drawingIds and drawing cover the layers then the layout at work', () => {
	assert.deepEqual(layers.drawingIds(), [
		'base',
		'shift',
		'dead-grave',
		'all',
		'dead-grave-base',
		'roll-ab'
	]);
	assert.equal(layers.drawing('shift'), 'layer shift');
	assert.equal(layers.drawing('roll-ab'), 'roll svg');
	assert.equal(layers.drawing('nothing'), undefined);
});

test('layeredBoard sorts the layers into their groups', () => {
	const plain = (id) => ({
		id,
		name: `board.layers.${id}.name`,
		caption: `board.layers.${id}.caption`
	});
	const dead = {
		id: 'dead-grave',
		name: 'board.dead.grave',
		caption: 'board.dead_caption {"name":"board.dead.grave"}'
	};
	assert.deepEqual(layers.layeredBoard('fr'), {
		shown: [
			{ width: 'wide', ...plain('all'), svg: 'layer all' },
			{ width: 'narrow', ...plain('base'), svg: 'layer base' }
		],
		groups: [
			{ id: 'keys', layers: [plain('base'), plain('shift')] },
			{ id: 'dead', layers: [dead] },
			{ id: 'whole', layers: [plain('all')] },
			{ id: 'use', layers: [] }
		],
		pressed: layers.pressedKeys('fr')
	});
	assert.equal(language, 'fr');
});

test('the keys to press have the drawings of the layout, their words and their buttons', () => {
	const said = { said: 'x', names: { s1_grave: 'board.dead.grave' } };
	assert.deepEqual(layers.pressedKeys('en'), {
		source: '/layout/layers',
		words: said,
		buttons: [{ model: 'model', given: said }]
	});
	assert.equal(language, 'en');
});
