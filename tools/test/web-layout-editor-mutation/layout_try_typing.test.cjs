// tools/test/web-layout-editor-mutation/layout_try_typing.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Try Typing Test
 * DESCRIPTION:
 * What a layout types in the « Essayer » page, on a layout small enough to know
 * whole: its levels, Caps Lock, its dead keys and the keys that type nothing.
 *
 * ROOT CAUSE ENCODED:
 * A visitor chooses a layout from what they type here. A dead key lost, or a
 * digit shifted by Caps Lock, would be believed of the layout itself.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { test } = require('node:test');
const { shared } = require('../../lib/paths.cjs');

const file = path.join(shared('ui'), 'layout_try', 'typing.js');
const Typing = vm.runInNewContext(
	`${fs.readFileSync(file, 'utf8')};LAYOUT_TRY_TYPING`,
	{},
	{ filename: file }
);
const plain = (value) => JSON.parse(JSON.stringify(value));
const dead = (state) => ({ dead: state });

const LAYOUT = {
	id: 'tiny',
	rows: {
		Space: [' ', ' ', ' ', ' '],
		KeyE: ['e', 'E', '€', ''],
		KeyA: ['a', 'A', 'æ', 'Æ'],
		KeyN: ['n', 'N', 'ŋ', null],
		Digit1: ['1', '!', '¹', '¡'],
		Quote: [dead('acute'), 'Q', dead('grave'), dead('bare')],
		KeyC: [dead('chained'), dead('lost'), null, null]
	},
	dead: {
		acute: {
			' ': '´',
			e: 'é',
			'dead:acute': '˝',
			'dead:grave': dead('both'),
			'dead:chained': dead('gone')
		},
		grave: { ' ': '`', e: 'è' },
		both: { ' ': '^', e: 'ế' },
		bare: { e: 'ė' },
		chained: { ' ': '¸' }
	}
};
const ALTGR = { altgr: true };
const BOTH = { altgr: true, shift: true };
const CAPS = { caps: true };

/** What some presses type on a fresh typist, and the dead key left waiting. */
function typed(...presses) {
	const typist = Typing.create(LAYOUT);
	const text = presses.map(([code, held]) => typist.press(code, held).text).join('');
	return [text, typist.pending()];
}
const ACUTE = ['Quote'];
const GRAVE = ['Quote', ALTGR];

test('two dead keys give their own rule, a character or another dead key', () => {
	assert.deepEqual(typed(ACUTE, ACUTE), ['˝', null]);
	assert.deepEqual(typed(ACUTE, GRAVE), ['', '^']);
	assert.deepEqual(typed(ACUTE, GRAVE, ['KeyE']), ['ế', null]);
	assert.deepEqual(typed(GRAVE, ACUTE), ['`', '´'], 'no rule: the first types, the second waits');
	assert.deepEqual(typed(GRAVE, ACUTE, ['KeyE']), ['`é', null]);
});

test('a dead key without a character of its own types none', () => {
	assert.deepEqual(typed(['Quote', BOTH]), ['', '']);
	assert.deepEqual(typed(['Quote', BOTH], ['KeyA']), ['a', null]);
	assert.deepEqual(typed(['Quote', BOTH], ['KeyE']), ['ė', null]);
});

test('a key that types nothing on its level leaves the dead key waiting', () => {
	for (const nothing of [
		['KeyE', BOTH],
		['KeyN', BOTH]
	])
		assert.deepEqual(typed(ACUTE, nothing, ['KeyE']), ['é', null]);
	assert.deepEqual(typed(['KeyN', BOTH]), ['', null]);
});

test('Caps Lock shifts a letter on both of its levels, and nothing else', () => {
	assert.deepEqual(typed(['KeyA', CAPS], ['KeyA', { ...CAPS, ...ALTGR }]), ['AÆ', null]);
	assert.deepEqual(typed(['KeyA', { ...CAPS, shift: true }]), ['A', null]);
	assert.deepEqual(typed(['Digit1', CAPS], ['KeyN', { ...CAPS, ...ALTGR }]), ['1ŋ', null]);
	assert.deepEqual(typed(['Quote', CAPS]), ['', '´'], 'a dead key is no letter');
});

test('an undeclared dead key is refused as soon as it is reached', () => {
	const undeclared = (state) => new RegExp(`tiny names the undeclared dead key ${state}`);
	/** The last of some presses, the dead keys before it already typed. */
	const last = (...presses) => {
		const typist = Typing.create(LAYOUT);
		const final = presses.pop();
		for (const [code, held] of presses) typist.press(code, held);
		return () => typist.press(...final);
	};
	assert.throws(last(['KeyC', { shift: true }]), undeclared('lost'));
	assert.throws(last(ACUTE, ['KeyC']), undeclared('gone'));
	assert.throws(last(GRAVE, ['KeyC', { shift: true }]), undeclared('lost'));
});

test('a key shows what it types on a level, a dead key its own character', () => {
	const { legend, level } = Typing.create(LAYOUT);
	const shown = (code) =>
		['base', 'shift', 'altgr', 'shift_altgr'].map((name) => legend(code, name));
	assert.deepEqual(shown('Quote'), ['´', 'Q', '`', '']);
	assert.deepEqual(shown('KeyN'), ['n', 'N', 'ŋ', '']);
	assert.deepEqual(shown('Tab'), ['', '', '', ''], 'a key the layout does not hold');
	assert.throws(() => legend('KeyE', 'fn'), /no level fn/);
	assert.deepEqual([level(), level(BOTH)], ['base', 'shift_altgr']);
});

test('a layout without its identity or its rows is refused', () => {
	const refused = [
		null,
		undefined,
		{ rows: {} },
		{ id: 'a' },
		{ id: 'a', rows: null },
		{ id: 'a', rows: 'x' }
	];
	for (const layout of refused)
		assert.throws(() => Typing.create(layout), /a layout needs an id and its rows/);
	const { press } = Typing.create({ id: 'a', rows: {} });
	assert.deepEqual(plain(press('KeyE')), { owned: false, text: '', pending: null });
});
