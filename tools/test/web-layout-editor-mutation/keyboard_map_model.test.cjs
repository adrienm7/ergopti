// tools/test/web-layout-editor-mutation/keyboard_map_model.test.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Map Model Test
 * DESCRIPTION:
 * What « My keyboard » reads of a driver's snapshot: the keys named by their
 * character or by a modifier pressed alone, the settings that hide one another,
 * and every place that cannot be read, named.
 *
 * ROOT CAUSE ENCODED:
 * A row left out, or a warning on settings that do not meet, makes the user
 * change a key that worked.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { test } = require('node:test');
const { shared } = require('../../lib/paths.cjs');

const file = shared('ui', 'keyboard_map', 'model.js');
const Model = vm.runInNewContext(
	`${fs.readFileSync(file, 'utf8')};KeyboardMapModel`,
	{},
	{ filename: file }
);
const plain = (value) => JSON.parse(JSON.stringify(value));
const LABELS = { copy: 'Copy', paste: 'Paste' };
const read = (rows, more = {}) =>
	plain(Model.read({ schema: 1, os: 'linux', labels: LABELS, rows, ...more }));
/** A row that runs, with what a case changes. */
const row = (family, keys, more = {}) => ({ family, keys, action: 'copy', on: true, ...more });
const layer = (keys, more) => ({
	family: 'layer',
	layer: 'nav',
	keys,
	binding: 'left',
	on: true,
	...more
});
const holder = (more) => ({
	family: 'tap_hold',
	keys: ['caps_lock'],
	hold: true,
	opens: 'nav',
	on: true,
	...more
});
const refused = (rows, message, more) => assert.throws(() => read(rows, more), message);

// ==================================
// ======= 1/ The keys named ========
// ==================================

test('a key asked by its character is the first one that types it alone', () => {
	const levels = { base: { KeyA: { dead: '^' }, KeyS: 'e', KeyD: 'e' }, shift: { KeyF: 'E' } };
	const keys = ['char:e', 'char:E', 'char:^', 'CapsLock'];
	const { entries } = read(
		keys.map((key) => row('key', [key])),
		{ levels }
	);
	assert.deepEqual(
		entries.map(({ codes, characters }) => [codes[0], characters[0]]),
		[
			['KeyS', 'e'],
			[null, 'E'],
			[null, '^'],
			['CapsLock', null]
		]
	);
	refused([row('key', ['char:'])], /rows\[0\]\.keys « char: »/);
});

test('a modifier pressed alone is its keys on both sides', () => {
	const expected = {
		ctrl: ['ControlLeft', 'ControlRight'],
		shift: ['ShiftLeft', 'ShiftRight'],
		alt: ['AltLeft'],
		option: ['AltLeft', 'AltRight'],
		cmd: ['MetaLeft', 'MetaRight'],
		win: ['MetaLeft', 'MetaRight'],
		super: ['MetaLeft', 'MetaRight']
	};
	for (const [id, codes] of Object.entries(expected)) {
		const steps = [{ modifiers: [id] }, { modifiers: [id] }];
		assert.deepEqual(read([row('taps', undefined, { steps })]).entries[0].codes, codes, id);
	}
	const steps = [{ modifiers: ['ctrl', 'fn'] }];
	const [entry] = read([row('taps', undefined, { steps })]).entries;
	assert.deepEqual(entry.codes, expected.ctrl, 'a modifier no key is known for adds none');
	assert.deepEqual(entry.steps[0].modifiers, ['ctrl', 'fn'], 'it is still named');
});

test('a snapshot without labels is read, and refuses the action it does not name', () => {
	const { entries } = read([holder()], { labels: undefined });
	assert.deepEqual([entries[0].opens, entries[0].label], ['nav', null]);
	refused([row('key', ['KeyA'])], /rows\[0\] runs « copy », which has no label/, {
		labels: undefined
	});
});

test('a driver id is read as its physical key, anything else as none', () => {
	const codes = { right_control: 'ControlRight', delete_forward: 'Delete', caps_lock: 'CapsLock' };
	for (const [id, code] of Object.entries(codes)) assert.equal(Model.codeOf(id), code);
	for (const value of [null, undefined, 5, '', 'a b']) assert.equal(Model.codeOf(value), null);
});

// ==================================
// ======= 2/ What hides what =======
// ==================================

const conflicts = (rows, more) => read(rows, more).conflicts;

test('the family asked first wins, whatever the order of the rows', () => {
	const held = { modifiers: ['shift', 'ctrl'] };
	assert.deepEqual(
		conflicts([
			row('shortcut', ['KeyA'], held),
			row('script', ['KeyA'], { ...held, action: 'paste' })
		]),
		[{ held: 'ctrl+shift', code: 'KeyA', winner: 'entry-2', hidden: ['entry-1'] }]
	);
});

test('the first of two winners is named', () => {
	const pair = ['CapsLock', 'KeyH'];
	const rows = [holder(), row('pair', pair), row('pair', pair, { hold: true }), layer(['KeyH'])];
	assert.deepEqual(conflicts(rows), [
		{ held: 'CapsLock', code: 'KeyH', winner: 'entry-2', hidden: ['entry-4'] }
	]);
});

test('only a key held now, and switched on, opens the layer it hides', () => {
	const rows = (opener) => [opener, row('pair', ['CapsLock', 'KeyH']), layer(['KeyH'])];
	assert.equal(conflicts(rows(holder())).length, 1);
	assert.deepEqual(conflicts(rows(holder({ on: false }))), [], 'a hold switched off');
	assert.deepEqual(conflicts(rows(holder({ hold: false }))), [], 'a tap that opens the layer');
	assert.deepEqual(
		conflicts([holder(), row('pair', ['CapsLock', 'KeyH'], { on: false }), layer(['KeyH'])]),
		[]
	);
});

test('settings that do the same, or meet nowhere known, hide nothing', () => {
	const held = ['CapsLock', 'KeyH'];
	assert.deepEqual(conflicts([row('pair', held), row('script', held)]), []);
	assert.deepEqual(
		conflicts([
			row('pair', ['CapsLock', 'char:§']),
			row('script', ['CapsLock', 'char:¤'], { action: 'paste' })
		]),
		[],
		'two characters no key types'
	);
	assert.deepEqual(
		conflicts([row('tap_hold', ['KeyA']), row('key', ['KeyA'], { action: 'paste' })]),
		[]
	);
});

test('two holds that open layers do not do the same', () => {
	const open = (family, opens) =>
		row(family, ['CapsLock', 'KeyH'], { action: undefined, opens, hold: true });
	assert.equal(conflicts([open('pair', 'nav'), open('script', 'symbols')]).length, 1);
});

// ==================================
// ======= 3/ What is refused =======
// ==================================

test('a row that cannot be read is named, never left out', () => {
	const good = row('key', ['KeyA']);
	const at = (bad, message) => refused([good, bad], message);
	at(null, /rows\[1\] must be an object/);
	at('KeyA', /rows\[1\] must be an object/);
	at(row('key', 'KeyA'), /rows\[1\]\.keys must be a list/);
	at(row('key', ['KeyA'], { taps: 0 }), /rows\[1\]\.taps must count from 1/);
	at(layer(['KeyA'], { binding: undefined }), /rows\[1\]\.binding is missing/);
	at(row('key', ['KeyA'], { action: 'toString' }), /which has no label/);
	at(row('key', ['KeyA'], { scope: 'never' }), /rows\[1\]\.scope/);
	for (const steps of ['ab', []])
		at(row('taps', undefined, { steps }), /rows\[1\]\.steps must list/);
	const step = { modifiers: ['ctrl'], key: 'KeyA' };
	at(row('chord', undefined, { steps: [step] }), /rows\[1\]\.steps must list/);
	at(row('taps', undefined, { steps: [step, { key: 'a b' }] }), /rows\[1\]\.steps\[1\] « a b »/);
});

test('what is allowed is read', () => {
	const [entry, opened] = read([
		row('key', ['KeyA'], { taps: 1, scope: 'except', apps: ['Mail'] }),
		holder({ action: '' })
	]).entries;
	assert.deepEqual([entry.taps, entry.scope, entry.apps], [1, 'except', ['Mail']]);
	assert.deepEqual([opened.action, opened.opens], [null, 'nav'], 'an empty action is none');
	assert.equal(read([]).layout, '');
});

test('a snapshot or a level that cannot be read is refused', () => {
	refused({}, /rows must be a list/);
	refused([], /levels\.caps is unknown/, { levels: { caps: {} } });
	const cells = { keya: 'a', KeyA: '', KeyB: null, KeyC: {}, KeyD: { dead: '' }, KeyE: 5 };
	for (const [code, cell] of Object.entries(cells))
		refused([], new RegExp(`levels\\.base\\.${code} must be`), {
			levels: { base: { [code]: cell } }
		});
	const levels = { shift_altgr: { KeyA: 'æ', KeyB: { dead: '^' } } };
	assert.deepEqual(read([], { levels }).levels, levels);
});
