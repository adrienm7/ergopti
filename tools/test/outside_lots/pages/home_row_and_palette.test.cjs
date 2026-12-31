// tools/test/outside_lots/pages/home_row_and_palette.test.cjs

/**
 * ==============================================================================
 * MODULE: Home Row And Palette Parts Test
 * DESCRIPTION:
 * What home row keys write in the settings, and what the hotstring palette folds,
 * remembers, draws and sends.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { pageScripts, plain } = require('../support/page_scripts.cjs');
const { entries, node } = require('../support/page_nodes.cjs');

const BOARD = {
	fingers: { left: ['KeyA', 'KeyS'], right: ['KeyJ'] },
	hands: { left: ['KeyA', 'KeyS', 'KeyT'], right: ['KeyJ', 'KeyY'] },
	presets: {
		first: { left: [], 0: 'ctrl', 1: 'alt' },
		second: { 0: 'alt', 1: 'ctrl' }
	},
	default_preset: { linux: 'first', windows: 'second' },
	defaults: {
		enabled: false,
		layer_one_shots: true,
		one_shot_hand: 'any',
		opposite_hand: true,
		hold_ms: 200,
		prior_idle_ms: 100,
		quick_tap_ms: 50
	}
};

const homeRow = () => pageScripts(['home_row/model.js'])('HomeRowModel');

const HANDS = { KeyA: 'left', KeyS: 'left', KeyT: 'left', KeyJ: 'right', KeyY: 'right' };

const FIRST = { KeyA: 'ctrl', KeyS: 'alt', KeyJ: 'ctrl' };

const search = () =>
	pageScripts(['text', 'history'].map((name) => `hotstring_palette/search/${name}.js`))(
		'HOTSTRING_PALETTE_SEARCH_PARTS'
	);

/** The palette's page parts, on nodes made as they are asked for. */
function palette(state, more = {}) {
	const nodes = {};
	const el = (id) => (nodes[id] ??= node(id));
	const page = {
		el,
		state,
		active: 0,
		query: '',
		history: ['past'],
		busy: false,
		posted: [],
		shown: [],
		t: (key) => `t:${key}`,
		fill: (key, value) => `${key}=${value}`,
		pauseWords: () => ['pause'],
		results: () => page.shown,
		post: (message) => page.posted.push(plain(message)),
		pauseRow: (minutes) => `pause ${minutes}`,
		resultRow: (entry, index) => `${index}:${entry.id}`,
		...more
	};
	pageScripts(
		[
			...['text', 'query', 'match', 'commands', 'history'].map((name) => `search/${name}`),
			...['search', 'page/view', 'page/choice']
		].map((name) => `hotstring_palette/${name}.js`),
		{ HOTSTRING_PALETTE_PAGE: page, document: { createElement: node } }
	);
	return { page, nodes };
}

const STATE = {
	session: 's1',
	categories: [
		{ id: 'symbols', label: 'Symbols' },
		{ id: 'synonyms', label: 'Synonyms' }
	],
	keys: { modifier_label: 'Ctrl' }
};

test('home row keys write only what differs from the defaults', () => {
	const model = homeRow();
	assert.deepEqual(plain(model.keysOf(BOARD, 'first')), FIRST);
	assert.deepEqual(plain(model.boardHands(BOARD)), HANDS);
	const settings = (change) => ({ ...BOARD.defaults, keys: FIRST, hands: HANDS, ...change });
	const stored = (change, platform = 'linux') =>
		plain(model.stored(settings(change), BOARD, platform));
	assert.deepEqual(stored({}), {});
	const changed = {
		enabled: true,
		layer_one_shots: false,
		one_shot_hand: 'other',
		opposite_hand: false,
		hold_ms: 1,
		prior_idle_ms: 2,
		quick_tap_ms: 3
	};
	for (const [name, value] of Object.entries(changed))
		assert.deepEqual(stored({ [name]: value }), { [name]: value });
	// The same keys are the other system's own order, or one to name.
	assert.deepEqual(stored({}, 'windows'), { preset: 'first' });
	assert.deepEqual(stored({ keys: { KeyA: 'alt', KeyS: 'ctrl', KeyJ: 'alt' } }), {
		preset: 'second'
	});
	assert.deepEqual(stored({ keys: { KeyA: 'shift' } }), {
		keys: { KeyA: 'shift', KeyS: '', KeyJ: '' }
	});
	assert.deepEqual(stored({ hands: { ...HANDS, KeyT: 'right' } }), { hands: { KeyT: 'right' } });
});

test('an order is known by its keys, an empty key being none', () => {
	const model = homeRow();
	assert.equal(model.orderOf(BOARD, { ...FIRST, KeyT: '' }), 'first');
	assert.equal(model.orderOf(BOARD, { ...FIRST, KeyT: 'shift' }), null);
	assert.equal(model.orderOf(BOARD, {}), null);
	assert.equal(model.same({ a: '' }, {}), true);
	assert.equal(model.same({}, { a: 'x' }), false);
	assert.equal(model.same({ a: 'x' }, { a: 'x' }), true);
});

test('the hands of a fingering profile are read, and nothing from another text', () => {
	const model = homeRow();
	const read = (value) =>
		plain(model.handsOfProfile(typeof value === 'string' ? value : JSON.stringify(value), BOARD));
	for (const nothing of ['text', {}, { profiles: {} }, { profiles: { a: null, b: {} } }])
		assert.equal(read(nothing), null);
	const fingers = { KeyT: 'r_index', KeyJ: 'l_index', KeyY: 'thumb', KeyA: 'l_pinky', KeyZ: 'l_x' };
	assert.deepEqual(read({ profiles: { a: {}, b: { fingers }, c: { fingers: {} } } }), {
		...HANDS,
		KeyT: 'right',
		KeyJ: 'left'
	});
	assert.deepEqual(read({ profiles: { a: { fingers: { KeyT: 'middle_r' } } } }), HANDS);
});

test('a search reads like what it matches', () => {
	const { fold, triggerWord, wordOf } = search();
	assert.equal(fold('ÉÇ Œuf Æ ß Ø Ł Đ ı'), 'ec oeuf ae ss o l d i');
	assert.equal(fold('Œœ'), 'oeoe');
	assert.deepEqual([fold(null), fold(undefined), fold(0)], ['', '', '0']);
	assert.equal(fold('\u0300\u036f\u0370'), '\u0371');
	assert.equal(triggerWord(' É-2★ю '), 'e2ю');
	assert.equal(wordOf('--a--b--'), 'ab');
});

test('a pause is a word and a time of a day at most', () => {
	const { pauseMinutes, PAUSE_MAX_MINUTES } = search();
	assert.equal(PAUSE_MAX_MINUTES, 1440);
	const minutes = (query, words = ['pause', 'Arrêt']) => pauseMinutes(query, words);
	for (const [query, value] of [
		['pause 15', 15],
		[' PAUSE  15m ', 15],
		['arret 15min', 15],
		['pause 1h', 60],
		['pause 24h', 1440],
		['pause 1440', 1440],
		['pause 1', 1],
		['pause 1441', null],
		['pause 25h', null],
		['pause 0', null],
		['pause 00015', null],
		['pause 15s', null],
		['pause x15', null],
		['pause', null],
		['pause 15 m', null],
		['stop 15', null],
		['15', null]
	])
		assert.equal(minutes(query), value, query);
	assert.equal(pauseMinutes('pause 15', undefined), null);
});

test('the searches kept are the last twenty, each once', () => {
	const { remember, HISTORY_LIMIT } = search();
	assert.equal(HISTORY_LIMIT, 20);
	const kept = (...given) => plain(remember(...given));
	assert.deepEqual(kept(['a', 'b'], ' b '), ['b', 'a']);
	assert.deepEqual(kept(['a', ' ', '', 7, null, 'c'], ''), ['a', 'c']);
	assert.deepEqual(kept(undefined, undefined), []);
	assert.deepEqual(kept(null, 'a'), ['a']);
	const many = Array.from({ length: 25 }, (_, index) => `s${index}`);
	assert.deepEqual(kept(many, 'new'), ['new', ...many.slice(0, 19)]);
});

test('the palette draws what the search found, and names the active one', () => {
	const { page, nodes } = palette(STATE);
	page.shown = entries('a', 'b');
	page.active = 5;
	let into;
	page.el('result-1').scrollIntoView = (given) => (into = plain(given));
	page.render();
	assert.equal(page.active, 1);
	assert.deepEqual(nodes.results.children, ['0:a', '1:b']);
	assert.equal(nodes.status.text, 'hotstring_palette.count=2');
	assert.deepEqual([nodes.results.text, nodes.pills.text], ['', ''], 'emptied before it is drawn');
	assert.deepEqual(into, { block: 'nearest' });
	assert.deepEqual(nodes.results.attributes, { 'aria-activedescendant': 'result-1' });
	assert.deepEqual(nodes.search.attributes, {}, 'the field points once it moved');
	page.fieldPoints = true;
	page.active = -3;
	page.render();
	assert.equal(page.active, 0);
	assert.deepEqual(nodes.search.attributes, { 'aria-activedescendant': 'result-0' });
	assert.deepEqual(nodes.results.children, ['0:a', '1:b'], 'drawn anew, not twice');
	page.shown = [];
	page.render();
	assert.deepEqual([page.active, nodes.status.text], [0, 't:hotstring_palette.no_match']);
	assert.ok(!('null' in nodes), 'no row is looked for when there is none');
	assert.deepEqual([nodes.search.attributes, nodes.results.attributes], [{}, {}]);
	page.query = 'pause 15';
	page.render();
	assert.deepEqual(nodes.results.children, ['pause 15']);
	assert.equal(nodes.status.text, '');
	assert.deepEqual(nodes.results.attributes, { 'aria-activedescendant': 'result-pause' });
	page.state = { ...STATE, notice: 'refused' };
	page.render();
	assert.equal(nodes.status.text, 't:refused');
	page.state = null;
	page.render();
	assert.equal(nodes.status.text, '');
});

test('the pills offer the categories a « # » begins', () => {
	const { page, nodes } = palette(STATE);
	page.query = '#sy';
	page.render();
	const [label, ...pills] = nodes.pills.children;
	assert.equal(label, nodes['pills-label']);
	assert.equal(nodes.pills.hidden, false);
	assert.deepEqual(
		pills.map((pill) => [pill.tag, pill.type, pill.className, pill.dataset.id, pill.text]),
		[
			['button', 'button', 'pill first', 'symbols', '#Symbols'],
			['button', 'button', 'pill', 'synonyms', '#Synonyms']
		]
	);
	page.query = 'word';
	page.render();
	assert.deepEqual([nodes.pills.hidden, nodes.pills.children.length], [true, 1]);
	page.state = null;
	page.query = '#sy';
	page.render();
	assert.equal(nodes.pills.hidden, true);
	page.renderHint();
	assert.equal(nodes.hint.text, '');
	page.state = STATE;
	page.renderHint();
	assert.equal(nodes.hint.text, 'hotstring_palette.hint=Ctrl');
});

test('the palette sends one action, with its session and its history', () => {
	const sent = (act, more = {}, state = STATE) => {
		const { page } = palette(state, more);
		page.shown = entries('a', 'b');
		page.active = 1;
		act(page);
		assert.equal(page.busy, page.posted.length > 0 || more.busy === true);
		act(page);
		return page.posted;
	};
	const history = ['word', 'past'];
	assert.deepEqual(
		sent((page) => page.act('copy', { id: 'x' }), { query: 'word' }),
		[{ action: 'copy', session: 's1', id: 'x', history }]
	);
	assert.deepEqual(
		sent((page) => page.choose(), { query: 'word' }),
		[{ action: 'insert', session: 's1', id: 'b', history }]
	);
	assert.deepEqual(
		sent((page) => page.choose(), { query: 'pause 2h' }),
		[{ action: 'pause', session: 's1', minutes: 120, history: ['past'] }]
	);
	assert.deepEqual(
		sent((page) => page.cancel(), { query: 'word' }),
		[{ action: 'cancel', session: 's1', history: ['past'] }]
	);
	assert.deepEqual(
		sent((page) => page.cancel(), {}, null),
		[{ action: 'cancel', session: '', history: ['past'] }]
	);
	for (const act of [(page) => page.act('copy', { id: 'x' }), (page) => page.choose()]) {
		assert.deepEqual(sent(act, {}, null), []);
		assert.deepEqual(sent(act, { busy: true }), []);
	}
	assert.deepEqual(
		sent((page) => page.cancel(), { busy: true }),
		[]
	);
	assert.deepEqual(
		sent((page) => page.act('copy', undefined)),
		[]
	);
});
