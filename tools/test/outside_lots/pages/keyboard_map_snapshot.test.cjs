// tools/test/outside_lots/pages/keyboard_map_snapshot.test.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Map Snapshot Test
 * DESCRIPTION:
 * « My keyboard » shows what the driver says of each key. A snapshot it cannot
 * read whole is refused with the place that is wrong: a map that left a setting
 * out would lie. What it reads is written out here field by field.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { pageScripts, plain } = require('../support/page_scripts.cjs');

const model = pageScripts(['keyboard_map/model.js'])('KeyboardMapModel');

const row = (family, more) => ({ family, on: true, ...more });
const tap = (more) => row('tap_hold', { keys: ['tab'], action: 'copy', ...more });
const snapshot = (rows, more) => ({
	schema: 1,
	os: 'linux',
	labels: { copy: 'Copy', paste: 'Paste' },
	rows,
	...more
});
const read = (rows, more) => plain(model.read(snapshot(rows, more)));
/** The refusal of a snapshot, without its fixed beginning. */
const refusal = (given) => {
	try {
		model.read(given);
	} catch (error) {
		assert.ok(error.message.startsWith('keyboard map: '), error.message);
		return error.message.slice(14);
	}
	return 'read';
};

test('a snapshot of another shape is refused by its place', () => {
	const rows = [];
	for (const [given, message] of [
		[null, 'schema must be 1'],
		[snapshot(rows, { schema: 2 }), 'schema must be 1'],
		[snapshot(rows, { os: 'android' }), 'os « android » is unknown'],
		[snapshot({}), 'rows must be a list'],
		[snapshot(rows, { levels: { top: {} } }), 'levels.top is unknown'],
		...[
			['keyA', 'a'],
			['Key_A', 'a'],
			['1', 'a'],
			['KeyA', ''],
			['KeyA', null],
			['KeyA', 7],
			['KeyA', {}],
			['KeyA', { dead: '' }]
		].map(([code, cell]) => [
			snapshot(rows, { levels: { base: { [code]: cell } } }),
			`levels.base.${code} must be a text or a dead key`
		])
	])
		assert.equal(refusal(given), message);
	for (const os of ['windows', 'macos', 'linux']) assert.equal(read([], { os }).os, os);
	assert.deepEqual(plain(model.LEVELS), ['base', 'shift', 'altgr', 'shift_altgr']);
	for (const level of model.LEVELS)
		assert.deepEqual(
			read([], { levels: { [level]: { KeyA: 'a', Digit1: { dead: '^' } } } }).levels[level],
			{ KeyA: 'a', Digit1: { dead: '^' } }
		);
});

test('a row of another shape is refused by its place', () => {
	for (const [given, message] of [
		[null, 'rows[1] must be an object'],
		['text', 'rows[1] must be an object'],
		[tap({ family: 'other' }), 'rows[1].family « other » is unknown'],
		[tap({ scope: 'all' }), 'rows[1].scope « all » is unknown'],
		...[0, -1, 1.5, '2'].map((taps) => [tap({ taps }), 'rows[1].taps must count from 1']),
		[tap({ layer: 'nav' }), 'rows[1].layer names its own layer'],
		[row('layer', { keys: ['KeyE'], binding: 'x' }), 'rows[1].layer names its own layer'],
		[
			row('layer', { keys: ['KeyE'], layer: '', binding: 'x' }),
			'rows[1].layer names its own layer'
		],
		[row('layer', { keys: ['KeyE'], layer: 'nav' }), 'rows[1].binding is missing'],
		[tap({ on: 1 }), 'rows[1].on must be true or false'],
		[tap({ on: undefined }), 'rows[1].on must be true or false'],
		[tap({ action: undefined }), 'rows[1] needs an action, or a layer to open'],
		[tap({ action: '' }), 'rows[1] needs an action, or a layer to open'],
		[tap({ opens: 'nav' }), 'rows[1] needs an action, or a layer to open'],
		[tap({ action: 'cut' }), 'rows[1] runs « cut », which has no label'],
		[tap({ action: 'toString' }), 'rows[1] runs « toString », which has no label'],
		[tap({ keys: 'tab' }), 'rows[1].keys must be a list'],
		[tap({ keys: undefined }), 'rows[1].keys names no key'],
		[tap({ keys: [] }), 'rows[1].keys names no key'],
		[tap({ where: 'Swipe' }), 'rows[1].keys names no key'],
		[tap({ keys: [], where: 'Swipe' }), 'rows[1].where names its gesture'],
		...['Caps lock', 'caps__lock', '_caps', 'caps_', 'Caps_Lock', '1a', '', 'char:', 7].map(
			(key) => [tap({ keys: [key] }), `rows[1].keys « ${key} »`]
		),
		...[
			tap({ keys: undefined, steps: [{ key: 'tab' }] }),
			row('taps', { steps: [], action: 'copy' }),
			row('taps', { steps: 'tab', action: 'copy' })
		].map((given) => [given, 'rows[1].steps must list what is pressed']),
		[
			row('sequence', { steps: [{ key: 'tab' }, { key: 'a b' }], action: 'copy' }),
			'rows[1].steps[1] « a b »'
		]
	])
		assert.equal(refusal(snapshot([tap(), given])), message, JSON.stringify(given));
	assert.equal(
		refusal(snapshot([tap()], { labels: undefined })),
		'rows[0] runs « copy », which has no label'
	);
	assert.equal(
		refusal(snapshot([tap()], { labels: { copy: '' } })),
		'rows[0] runs « copy », which has no label'
	);
});

/** An entry with what a plain tap leaves unsaid. */
const entry = (id, more) => ({
	id: `entry-${id}`,
	family: 'tap_hold',
	codes: ['Tab'],
	steps: null,
	characters: [null],
	where: null,
	scope: null,
	apps: [],
	modifiers: [],
	taps: 1,
	hold: false,
	layer: null,
	action: 'copy',
	opens: null,
	label: 'Copy',
	on: true,
	refused: false,
	ref: null,
	...more
});

test('a row keeps everything the driver said of it', () => {
	const said = {
		scope: 'only',
		apps: ['mail'],
		modifiers: ['shift', 'ctrl'],
		taps: 2,
		hold: true,
		refused: true,
		on: false,
		ref: { file: 'a', line: 3 }
	};
	assert.deepEqual(
		read([
			tap(),
			tap(said),
			tap({ action: undefined, opens: 'nav', hold: true }),
			row('layer', { keys: ['KeyE'], layer: 'nav', binding: null }),
			row('gesture', { where: 'Swipe', action: 'paste', scope: 'except' }),
			row('sequence', { where: 'unreadable', action: 'copy' }),
			tap({ hold: 1, refused: 1, taps: 1 })
		]).entries,
		[
			entry(1),
			entry(2, said),
			entry(3, { action: null, label: null, opens: 'nav', hold: true }),
			entry(4, {
				family: 'layer',
				codes: ['KeyE'],
				layer: 'nav',
				action: null,
				label: null,
				binding: null
			}),
			entry(5, {
				family: 'gesture',
				codes: [],
				characters: [],
				where: 'Swipe',
				scope: 'except',
				action: 'paste',
				label: 'Paste'
			}),
			entry(6, { family: 'sequence', codes: [], characters: [], where: 'unreadable' }),
			entry(7)
		]
	);
});

test('a map without its optional parts is empty, not broken', () => {
	const bare = {
		os: 'linux',
		paused: false,
		layout: '',
		levels: {},
		layers: {},
		entries: [],
		conflicts: []
	};
	assert.deepEqual(read([]), bare);
	assert.deepEqual(read([], { paused: 1 }), bare, 'only a true pause is one');
	const whole = {
		paused: true,
		layout: 'Ergopti',
		levels: { base: { KeyA: 'a' } },
		layers: { nav: 'Move' }
	};
	assert.deepEqual(read([], whole), { ...bare, ...whole });
});

test('every key a driver names is found on the keyboard', () => {
	for (const [key, code] of Object.entries({
		KeyA: 'KeyA',
		F13: 'F13',
		a: 'A',
		f13: 'F13',
		caps_lock: 'CapsLock',
		page_down: 'PageDown',
		left_shift: 'ShiftLeft',
		right_shift: 'ShiftRight',
		left_ctrl: 'ControlLeft',
		left_control: 'ControlLeft',
		right_ctrl: 'ControlRight',
		right_control: 'ControlRight',
		left_alt: 'AltLeft',
		left_option: 'AltLeft',
		alt_gr: 'AltRight',
		right_option: 'AltRight',
		win: 'MetaLeft',
		left_command: 'MetaLeft',
		right_command: 'MetaRight',
		spacebar: 'Space',
		return_or_enter: 'Enter',
		delete_or_backspace: 'Backspace',
		delete_forward: 'Delete',
		constructor: 'Constructor'
	}))
		assert.equal(model.codeOf(key), code, key);
	for (const key of [
		'caps-lock',
		'capsLock',
		'Key_A',
		'Key A',
		' KeyA',
		'caps_',
		'_a',
		'a__b',
		'',
		7,
		null
	])
		assert.equal(model.codeOf(key), null, String(key));
});

test('a key asked by what it types is the first one that types it', () => {
	const levels = {
		base: { KeyQ: { dead: '^' }, KeyA: 'q', KeyB: 'q', KeyC: ':' },
		shift: { KeyD: 'Z' }
	};
	const [first, unknown, colon] = read(
		['q', 'Z', ':'].map((character) => tap({ keys: [`char:${character}`] })),
		{ levels }
	).entries;
	assert.deepEqual([first.codes, first.characters], [['KeyA'], ['q']]);
	assert.deepEqual([unknown.codes, unknown.characters], [[null], ['Z']]);
	assert.deepEqual([colon.codes, colon.characters], [['KeyC'], [':']]);
});

test('the keys of a sequence are those pressed, a modifier alone on either side', () => {
	const steps = [
		{ modifiers: ['ctrl'], key: 'tab' },
		{ modifiers: ['shift', 'win'] },
		{},
		{ key: 'tab' },
		{ key: 'char:é' }
	];
	const [one] = read([row('sequence', { steps, action: 'copy' })]).entries;
	assert.deepEqual(one.codes, ['Tab', 'ShiftLeft', 'ShiftRight', 'MetaLeft', 'MetaRight', null]);
	assert.deepEqual(one.characters, []);
	assert.deepEqual(one.steps, [
		{ modifiers: ['ctrl'], key: { code: 'Tab', character: null } },
		{ modifiers: ['shift', 'win'], key: null },
		{ modifiers: [], key: null },
		{ modifiers: [], key: { code: 'Tab', character: null } },
		{ modifiers: [], key: { code: null, character: 'é' } }
	]);
	for (const [id, codes] of Object.entries({
		ctrl: ['ControlLeft', 'ControlRight'],
		shift: ['ShiftLeft', 'ShiftRight'],
		alt: ['AltLeft'],
		option: ['AltLeft', 'AltRight'],
		cmd: ['MetaLeft', 'MetaRight'],
		win: ['MetaLeft', 'MetaRight'],
		super: ['MetaLeft', 'MetaRight'],
		hyper: []
	}))
		assert.deepEqual(
			read([row('taps', { steps: [{ modifiers: [id] }], action: 'copy' })]).entries[0].codes,
			codes,
			id
		);
});

test('what the reader is given is never changed by the map', () => {
	const given = tap({ modifiers: ['shift', 'ctrl'], apps: ['mail'] });
	const steps = [{ modifiers: ['shift'] }];
	const map = model.read(snapshot([given, row('taps', { steps, action: 'copy' })]));
	map.entries[0].modifiers.push('alt');
	map.entries[0].apps.push('web');
	map.entries[1].steps[0].modifiers.push('alt');
	assert.deepEqual(
		[given.modifiers, given.apps, steps[0].modifiers],
		[['shift', 'ctrl'], ['mail'], ['shift']]
	);
});

const hold = (key, opens) => tap({ keys: [key], action: undefined, opens, hold: true });
const layer = (key, more) => row('layer', { keys: [key], layer: 'nav', binding: 'arrow', ...more });
const pair = (a, b, more) => row('pair', { keys: [a, b], action: 'copy', ...more });
const conflicts = (...rows) => read(rows).conflicts;

test('two families asked by the same keys hide one another in their order', () => {
	const script = row('script', { keys: ['left_alt', 'KeyE'], action: 'paste' });
	assert.deepEqual(
		conflicts(hold('left_alt', 'nav'), layer('KeyE'), script, pair('left_alt', 'KeyE')),
		[{ held: 'AltLeft', code: 'KeyE', winner: 'entry-4', hidden: ['entry-2', 'entry-3'] }]
	);
	const twice = [pair('left_alt', 'KeyE'), pair('left_alt', 'KeyE', { action: 'paste' })];
	assert.deepEqual(
		conflicts(hold('left_alt', 'nav'), ...twice, layer('KeyE')),
		[{ held: 'AltLeft', code: 'KeyE', winner: 'entry-2', hidden: ['entry-4'] }],
		'of one family, the first written is the one named'
	);
	assert.deepEqual(conflicts(hold('left_alt', 'nav'), layer('KeyE'), script), [
		{ held: 'AltLeft', code: 'KeyE', winner: 'entry-3', hidden: ['entry-2'] }
	]);
	assert.deepEqual(conflicts(hold('left_alt', 'nav'), script, layer('KeyE')), [
		{ held: 'AltLeft', code: 'KeyE', winner: 'entry-2', hidden: ['entry-3'] }
	]);
});

test('a layer is hidden under each key that holds it, while it is held', () => {
	const rows = [hold('left_alt', 'nav'), hold('tab', 'nav'), layer('KeyE')];
	const both = ['left_alt', 'tab'].map((key) => pair(key, 'KeyE'));
	assert.deepEqual(conflicts(...rows, ...both), [
		{ held: 'AltLeft', code: 'KeyE', winner: 'entry-4', hidden: ['entry-3'] },
		{ held: 'Tab', code: 'KeyE', winner: 'entry-5', hidden: ['entry-3'] }
	]);
	const off = { ...hold('left_alt', 'nav'), on: false };
	const tapped = { ...hold('left_alt', 'nav'), hold: false };
	const other = hold('left_alt', 'other');
	const acting = tap({ keys: ['left_alt'], hold: true });
	for (const holder of [off, tapped, other, acting])
		assert.deepEqual(conflicts(holder, layer('KeyE'), pair('left_alt', 'KeyE')), []);
});

test('settings that hide nothing are no conflict', () => {
	const nav = hold('left_alt', 'nav');
	const shortcut = (more) =>
		row('shortcut', { keys: ['KeyE'], modifiers: ['shift', 'ctrl'], action: 'copy', ...more });
	for (const rows of [
		// The same family twice: the tap and the hold of one pair share a place.
		[pair('left_alt', 'KeyE'), pair('left_alt', 'KeyE', { action: 'paste' })],
		// The same effect: neither is missed.
		[nav, layer('KeyE', { binding: 'copy' }), pair('left_alt', 'KeyE')],
		// One of them is off.
		[nav, layer('KeyE'), pair('left_alt', 'KeyE', { on: false })],
		// Another key, the same two in another order, or a key nothing types alone.
		[nav, layer('KeyE'), pair('left_alt', 'KeyF')],
		[nav, layer('KeyE'), pair('KeyE', 'left_alt')],
		[nav, layer('char:é'), pair('left_alt', 'char:é')],
		// Three keys are no pair, and a chord has no order.
		[nav, layer('KeyE'), row('pair', { keys: ['left_alt', 'KeyF', 'KeyE'], action: 'copy' })],
		[nav, layer('KeyE'), row('chord', { keys: ['left_alt', 'KeyE'], action: 'copy' })],
		[shortcut(), shortcut({ modifiers: ['ctrl'], action: 'paste' })],
		[shortcut({ modifiers: [] }), row('key', { keys: ['KeyE'], action: 'paste' })]
	])
		assert.deepEqual(conflicts(...rows), [], JSON.stringify(rows));
	// Two layers' keys without an effect said are not the same one.
	assert.equal(
		conflicts(nav, layer('KeyE', { binding: null }), pair('left_alt', 'KeyE')).length,
		1
	);
	assert.equal(
		conflicts(nav, layer('KeyE', { binding: null }), {
			...pair('left_alt', 'KeyE'),
			action: undefined,
			opens: 'other'
		}).length,
		1,
		'an opened layer hides a key of the first one'
	);
	// A shortcut asked with the same modifiers in another order is the same place.
	assert.deepEqual(
		conflicts(
			shortcut({ modifiers: ['ctrl', 'shift'] }),
			tap({ keys: ['KeyE'], modifiers: ['shift', 'ctrl'], action: 'paste' })
		),
		[{ held: 'ctrl+shift', code: 'KeyE', winner: 'entry-2', hidden: ['entry-1'] }]
	);
});

test('a function is bound to its map, and keeps its other arguments', () => {
	const bound = model.bind('map', { join: (...words) => words.join(' ') });
	assert.equal(bound.join('a', 'b'), 'map a b');
	assert.deepEqual(Object.keys(bound), ['join']);
});
