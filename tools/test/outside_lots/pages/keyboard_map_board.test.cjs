// tools/test/outside_lots/pages/keyboard_map_board.test.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Map Board Test
 * DESCRIPTION:
 * What « My keyboard » draws on each key: what it runs in the view chosen, its
 * color, its marks and the whole name a screen reader says. The drawing itself
 * is keyviz's: a double records what the board asks of it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { pageScripts, plain } = require('../support/page_scripts.cjs');

const STRINGS = {
	'layout_editor.board.hold': 'Ho\u00adld',
	'keyboard_map.conflict.title': 'conflict'
};
const KEYS = ['KeyA', 'KeyB', 'KeyC', 'Tab', 'AltLeft', 'ControlLeft', 'ShiftLeft', 'MetaLeft'];
const NO_BREAK_SPACE = '\u00a0';

const asked = {};
const scripts = pageScripts(
	['model', 'words', 'view', 'board'].map((name) => `keyboard_map/${name}.js`),
	{
		_i18n_strings: STRINGS,
		LAYOUT_KEYVIZ: {
			shippedGeometry: (form, options) => ({
				form,
				options,
				keys: [...KEYS.map((id) => ({ id, code: id })), { id: 'knob' }]
			}),
			cellsModel: (...given) => given,
			draw: (board, given) => Object.assign(asked, { board, given })
		},
		KeyboardMapMarks: {
			draw: (board, geometry, given) =>
				Object.assign(asked, { marked: { board, geometry, given } }),
			link: (board, geometry, links) => Object.assign(asked, { linked: { board, geometry, links } })
		}
	}
);
const [model, view, board] = ['KeyboardMapModel', 'KeyboardMapView', 'KeyboardMapBoard'].map(
	scripts
);

const row = (family, keys, more) => ({ family, keys, on: true, action: 'copy', ...more });
const opens = (key, layer) =>
	row('tap_hold', [key], { action: undefined, opens: layer, hold: true });
const layer = (key, name) => ({
	family: 'layer',
	keys: [key],
	layer: name,
	binding: 'x',
	on: true
});
const shortcut = (key, ...modifiers) => row('shortcut', [key], { modifiers });

/** Every key says itself simply: « key A », « A », and what it runs by its action. */
const say = (caps) => ({
	cap: (code) => caps[code] ?? '',
	keyName: (code) => `key ${code}`,
	shortName: (code) => caps[code] || code,
	caption: ({ action, opens: to, binding }) =>
		action === 'mute'
			? { words: 'mu\u00adte' }
			: { sign: '', words: `w:${action || to || binding}`, name: `n:${action || to || binding}` }
});

/** What the page shows, from its rows and its state. */
function shownOf(rows, state, { caps = {}, levels = {} } = {}) {
	const map = model.read({
		schema: 1,
		os: 'linux',
		layout: 'Ergopti',
		labels: { copy: 'Copy', paste: 'Paste', mute: 'Mute' },
		levels,
		rows
	});
	return {
		map,
		reader: view.reader(map, { off: false }),
		say: say(caps),
		state: {
			kind: null,
			layer: null,
			modifiers: null,
			key: null,
			entry: null,
			functionRow: 'yes',
			...state
		}
	};
}

/** Draws a page; the keys as keyviz receives them, by code. */
function drawn(rows, state, more) {
	board.draw(shownOf(rows, state, more), 'the board', 'iso', () => {});
	return plain(asked.given.options.keys);
}

/** A quiet key: its name, no action. */
const quiet = (code, more) => ({
	classes: ['km-quiet'],
	name: `key ${code}`,
	tooltip: `key ${code}`,
	caption: code,
	captionSize: 'word',
	...more
});

test('keyviz is asked for the whole keyboard, under the name of the layout', () => {
	const pressed = [];
	const shown = shownOf([], { view: 'all', key: 'KeyB' });
	const codes = board.draw(shown, 'the board', 'iso', (code) => pressed.push(code));
	assert.deepEqual([...codes], KEYS, 'what is no key of the computer is not one of them');
	const { given } = asked;
	assert.equal(asked.board, 'the board');
	assert.deepEqual(plain(given.geometry.options), { functionRow: 'yes' });
	assert.equal(given.geometry.form, 'iso');
	assert.deepEqual(plain(given.model), ['Ergopti', {}, {}]);
	assert.equal(given.layerKeys, false);
	assert.equal(given.options.name, 'Ergopti');
	assert.equal(given.options.single, 'base');
	assert.equal(given.focusKey, 'KeyB');
	for (const id of ['KeyA', 'knob']) given.onKey({ key: { id } });
	assert.deepEqual(pressed, ['KeyA'], 'a part that is no key answers nothing');
	for (const key of [null, 'knob', 'KeyZ']) {
		board.draw(shownOf([], { view: 'all', key }), 'the board', 'iso', () => {});
		assert.equal(asked.given.focusKey, 'KeyA', 'the first key is reached first');
	}
});

test('a key with nothing to say keeps its place and its name', () => {
	const keys = drawn([], { view: 'all', key: 'Tab' }, { caps: { KeyB: 'B' } });
	assert.deepEqual(keys.KeyB, quiet('KeyB', { caption: 'B' }));
	// A key that types what the driver could not read is bare, never named by its code.
	assert.deepEqual(keys.KeyA, {
		classes: ['km-quiet'],
		name: 'key KeyA',
		tooltip: 'key KeyA',
		caption: NO_BREAK_SPACE
	});
	assert.deepEqual(keys.Tab, quiet('Tab', { classes: ['km-quiet', 'km-chosen'] }));
});

test('in the whole map a key wears its strongest kind, and says them all', () => {
	const rows = [
		row('key', ['KeyA']),
		row('taps', ['KeyA']),
		row('pair', ['Tab', 'KeyB']),
		layer('KeyB', 'nav'),
		opens('Tab', 'nav'),
		row('key', ['KeyC'], { on: false })
	];
	const keys = drawn(rows, { view: 'all' }, { caps: { KeyA: 'A' } });
	assert.deepEqual(keys.KeyA, {
		classes: ['km-marked', 'km-remap'],
		name: 'key KeyA, keyboard_map.kind.remap, keyboard_map.kind.repeat',
		tooltip: 'key KeyA',
		caption: 'A',
		captionSize: 'word'
	});
	assert.equal(
		keys.Tab.name,
		'key Tab, keyboard_map.kind.layer, keyboard_map.kind.combination, conflict'
	);
	assert.deepEqual(keys.Tab.classes, ['km-marked', 'km-layer']);
	assert.equal(keys.KeyB.name, 'key KeyB, keyboard_map.kind.combination, conflict');
	assert.deepEqual(keys.KeyC.classes, ['km-quiet']);
	const { given } = asked.marked;
	const marks = Object.fromEntries(plain([...given.marks]));
	assert.deepEqual(Object.keys(marks), KEYS);
	assert.deepEqual([marks.KeyA, marks.KeyC], [['remap', 'repeat'], []]);
	assert.deepEqual([...given.warned], ['KeyB', 'Tab']);
	assert.equal(given.numbers.size, 0);

	// Narrowed to one kind, only its keys are colored, and by it.
	const repeated = drawn(rows, { view: 'all', kind: 'repeat' });
	assert.deepEqual(repeated.KeyA.classes, ['km-marked', 'km-repeat']);
	assert.deepEqual(repeated.Tab.classes, ['km-quiet']);
});

test('the presses show the short one over the long one', () => {
	const rows = [
		row('tap_hold', ['KeyA']),
		row('tap_hold', ['KeyA'], { action: 'mute', hold: true }),
		row('key', ['KeyB'], { action: 'paste' }),
		opens('KeyC', 'nav'),
		row('taps', ['Tab']),
		row('tap_hold', ['Tab'], { taps: 2 }),
		shortcut('AltLeft', 'ctrl')
	];
	const keys = drawn(rows, { view: 'presses' }, { caps: { KeyA: 'A', KeyB: 'Esc' } });
	assert.deepEqual(keys.KeyA, {
		classes: ['km-marked', 'km-press'],
		name: 'key KeyA, n:copy, Hold: mute',
		tooltip: 'n:copy',
		action: { words: 'w:copy', name: 'n:copy', corner: 'A', held: 'mute' }
	});
	// A name of several letters is no corner: the key would be unreadable.
	assert.deepEqual(keys.KeyB, {
		classes: ['km-marked', 'km-remap'],
		name: 'key KeyB, n:paste',
		tooltip: 'n:paste',
		action: { words: 'w:paste', name: 'n:paste' }
	});
	// Held alone, the key still types what it types.
	assert.deepEqual(keys.KeyC, {
		classes: ['km-marked', 'km-layer'],
		name: 'key KeyC, key KeyC, Hold: w:nav',
		tooltip: 'key KeyC',
		action: { words: 'KeyC', name: 'key KeyC', held: 'w:nav' }
	});
	for (const code of ['Tab', 'AltLeft'])
		assert.deepEqual([keys[code].classes, keys[code].action], [['km-quiet'], undefined], code);
	assert.equal(keys.Tab.name, 'key Tab, keyboard_map.kind.repeat');
	assert.deepEqual([asked.marked.given.marks.size, asked.marked.given.warned.size], [0, 0]);
});

test('an action without a name is said by its words, whole', () => {
	const keys = drawn([row('key', ['KeyA'], { action: 'mute' })], { view: 'presses' });
	assert.equal(keys.KeyA.name, 'key KeyA, mute');
	assert.equal(keys.KeyA.tooltip, 'key KeyA');
});

test('a layer shows its keys, and the ones that hold it', () => {
	const rows = [
		opens('Tab', 'nav'),
		layer('KeyA', 'nav'),
		layer('KeyB', 'sym'),
		row('key', ['KeyC'])
	];
	const keys = drawn(rows, { view: 'layers', layer: 'nav' }, { caps: { KeyA: 'A' } });
	assert.deepEqual(keys.Tab, {
		classes: ['km-marked', 'km-held'],
		name: 'key Tab, Hold',
		tooltip: 'key Tab',
		action: { words: 'Ho\u00adld' }
	});
	assert.deepEqual(keys.KeyA, {
		classes: ['km-marked', 'km-layer'],
		name: 'key KeyA, n:x',
		tooltip: 'n:x',
		action: { words: 'w:x', name: 'n:x', corner: 'A' }
	});
	for (const code of ['KeyB', 'KeyC']) assert.deepEqual(keys[code].classes, ['km-quiet'], code);
});

test('a level of the layout shows what each key types', () => {
	const levels = { base: { KeyC: 'c' }, shift: { KeyA: 'A', KeyB: { dead: '^' } } };
	const keys = drawn([row('key', ['KeyA'])], { view: 'layers', layer: 'shift' }, { levels });
	assert.deepEqual(keys, {}, 'keyviz writes the level itself');
	assert.deepEqual(plain(asked.given.model), [
		'Ergopti',
		{
			KeyA: { base: { kind: 'text', text: 'A' } },
			KeyB: { base: { kind: 'dead', state: '^', terminator: '^' } }
		},
		{}
	]);
	// The name of a level means a level in the view of the layers alone.
	const others = drawn([], { view: 'presses', layer: 'shift' }, { levels });
	assert.deepEqual(Object.keys(others), KEYS);
	assert.deepEqual(plain(asked.given.model)[1], {});
});

test('the shortcuts show their last key, their modifiers held', () => {
	const rows = [
		shortcut('KeyA', 'ctrl', 'shift'),
		shortcut('KeyB', 'ctrl'),
		row('script', ['KeyC', 'KeyB'], { action: 'paste' }),
		row('gesture', [], { where: 'Swipe' })
	];
	const keys = drawn(rows, { view: 'shortcuts', modifiers: 'ctrl+shift' });
	for (const code of ['ControlLeft', 'ShiftLeft'])
		assert.deepEqual(keys[code].classes, ['km-marked', 'km-held'], code);
	assert.deepEqual(keys.KeyA.classes, ['km-marked', 'km-shortcut']);
	assert.equal(keys.KeyA.action.words, 'w:copy');
	assert.deepEqual(keys.KeyB.classes, ['km-quiet']);
	const chord = drawn(rows, { view: 'shortcuts', modifiers: 'KeyC' });
	assert.deepEqual(
		chord.KeyC.classes,
		['km-marked', 'km-held'],
		'a script chord holds its first key'
	);
	assert.equal(chord.KeyB.action.words, 'w:paste', 'and is asked by its last one');
	assert.equal(chord.KeyA.action, undefined);
	const none = drawn(rows, { view: 'shortcuts', modifiers: '' });
	assert.ok(KEYS.every((code) => !none[code].classes.includes('km-held')));
	for (const [id, code] of Object.entries({
		ctrl: 'ControlLeft',
		shift: 'ShiftLeft',
		alt: 'AltLeft',
		option: 'AltLeft',
		cmd: 'MetaLeft',
		super: 'MetaLeft',
		win: 'MetaLeft'
	})) {
		const held = drawn([shortcut('KeyA', id)], { view: 'shortcuts', modifiers: id });
		const found = KEYS.filter((each) => held[each].classes.includes('km-held'));
		assert.deepEqual(found, [code], id);
	}
	// A key is colored by the shortcut, not by what else it does, and warns of nothing here.
	const both = [
		row('key', ['KeyA']),
		shortcut('KeyA', 'ctrl'),
		row('pair', ['Tab', 'KeyB']),
		layer('KeyB', 'nav'),
		opens('Tab', 'nav')
	];
	const colored = drawn(both, { view: 'shortcuts', modifiers: 'ctrl' });
	assert.deepEqual(colored.KeyA.classes, ['km-marked', 'km-shortcut']);
	assert.match(colored.KeyB.name, /conflict/);
	assert.equal(asked.marked.given.warned.size, 0);
	// Modifiers mean nothing in another view.
	const presses = drawn(rows, { view: 'presses', modifiers: 'ctrl' });
	assert.deepEqual(presses.ControlLeft.classes, ['km-quiet']);
});

test('the combinations are colored, numbered and linked', () => {
	const rows = [
		row('pair', ['KeyA', 'KeyB']),
		row('chord', ['KeyB', 'KeyC']),
		row('release', ['KeyC', 'Tab']),
		row('key', ['KeyA'])
	];
	const keys = drawn(rows, { view: 'combinations' });
	assert.deepEqual(keys.KeyA.classes, ['km-marked', 'km-combination']);
	for (const code of ['KeyA', 'KeyB']) assert.equal(keys[code].action, undefined, code);
	assert.deepEqual(keys.AltLeft.classes, ['km-quiet']);
	assert.deepEqual(Object.fromEntries(plain([...asked.marked.given.numbers])), {
		KeyA: [1],
		KeyB: [1, 2],
		KeyC: [2, 3],
		Tab: [3]
	});
	assert.equal(asked.marked.given.marks.size, 0);
	assert.deepEqual(plain(asked.linked.links), [
		{ codes: ['KeyA', 'KeyB'], ordered: true },
		{ codes: ['KeyB', 'KeyC'], ordered: false },
		{ codes: ['KeyC', 'Tab'], ordered: false }
	]);
	assert.equal(asked.linked.geometry.form, 'iso');

	const shown = shownOf(rows, { view: 'combinations', entry: 'entry-1' });
	const linked = (pointed) => {
		board.link(shown, 'the board', 'ansi', pointed);
		return plain(asked.linked.links).map(({ codes }) => codes.join());
	};
	assert.deepEqual(linked({ entry: null, key: 'KeyC' }), ['KeyB,KeyC', 'KeyC,Tab']);
	assert.deepEqual(linked(null), ['KeyA,KeyB'], 'once nothing is pointed at, the one chosen');
	assert.equal(asked.linked.geometry.form, 'ansi');
	delete asked.linked;
	drawn(rows, { view: 'all' });
	assert.equal(asked.linked, undefined, 'no other view has links');
});
