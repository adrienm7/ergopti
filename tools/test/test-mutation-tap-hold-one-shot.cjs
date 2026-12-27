// tools/test/test-mutation-tap-hold-one-shot.cjs

/**
 * ==============================================================================
 * MODULE: Browser One-Shot Shift
 * DESCRIPTION:
 * What arms the site's one-shot Shift, which key spends it, what that key
 * types and until when.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { load } = require('./lib/mutation-web-load.cjs');
const { engineOf, layout, play, tapHoldData } = require('./lib/mutation-tap-hold-engine.cjs');

const ARM = { caps_lock: { tap: 'one_shot_shift' } };
const SHIFTED_A = '+left_shift +KeyA';

/** An engine with its one-shot Shift armed at 0. */
async function armed(over = {}, options = {}, bindings = ARM) {
	const engine = await engineOf(bindings, { ...(await layout(over)), ...options });
	play(engine, '+caps_lock@0 -caps_lock@0');
	return engine;
}

test('the next letter is shifted once, until its release', async () => {
	const engine = await armed();
	assert.equal(play(engine, '+KeyA@10'), SHIFTED_A);
	assert.equal(play(engine, '+KeyA@15'), '');
	const held = await armed();
	play(held, '+KeyA@10');
	assert.equal(play(held, '~KeyA@20 -KeyA@30'), '~KeyA -KeyA -left_shift');
	assert.equal(play(engine, '-KeyA@30'), '-left_shift');
	assert.equal(play(engine, '+KeyB@40 -KeyB@50'), '+KeyB -KeyB');
});

test('a second letter struck over it is not shifted', async () => {
	const engine = await armed();
	play(engine, '+KeyA@10');
	assert.equal(play(engine, '+KeyB@20'), '-left_shift +KeyB');
	assert.equal(play(engine, '-KeyA@30 -KeyB@40'), '-KeyA -KeyB');
});

test('a Shift hold taken after the letters is not dropped by a later key', async () => {
	const engine = await armed({}, {}, { ...ARM, tab: { hold: 'shift', tap: 'none' } });
	play(engine, '+KeyA@10 +KeyB@20');
	assert.equal(play(engine, '+tab@30 ?@400'), '+left_shift');
	assert.equal(play(engine, '+F5@410'), '+F5');
});

test('a modifier or a bound key under the shifted letter', async () => {
	const engine = await armed();
	play(engine, '+KeyA@10');
	assert.equal(play(engine, '+left_ctrl@20 -left_ctrl@30'), '+left_ctrl -left_ctrl');
	const bound = await armed({}, {}, { ...ARM, tab: { hold: 'alt' } });
	play(bound, '+KeyA@10');
	assert.equal(play(bound, '+tab@20'), '-left_shift');
});

test('the Shift lasts up to its timeout included', async () => {
	assert.equal(play(await armed(), '+KeyA@2000'), SHIFTED_A);
	assert.equal(play(await armed(), '+KeyA@2001'), '+KeyA');
	assert.equal(play(await armed({}, { oneShotTimeoutMs: 100 }), '+KeyA@101'), '+KeyA');
	assert.equal(play(await armed({}, { oneShotTimeoutMs: 0 }), '+KeyA@9000000'), SHIFTED_A);
});

test('the arm says until when', async () => {
	const at = async (options) => {
		const engine = await engineOf(ARM, { ...(await layout()), ...options });
		return engine.process({ type: 'down', key: 'caps_lock', at: 7 });
	};
	assert.deepEqual(await at({}), [{ type: 'one_shot_shift', until: 2007 }]);
	assert.deepEqual(await at({ oneShotTimeoutMs: 0 }), [
		{ type: 'one_shot_shift', until: Infinity }
	]);
});

test('editing keys spend it unshifted, modifiers and silent keys keep it', async () => {
	for (const key of ['backspace', 'enter', 'NumpadEnter', 'delete', 'tab', 'escape']) {
		const engine = await armed();
		assert.equal(play(engine, `+${key}@10 -${key}@20 +KeyA@30`), `+${key} -${key} +KeyA`, key);
	}
	for (const key of ['left_shift', 'alt_gr']) {
		const engine = await armed();
		play(engine, `+${key}@10 -${key}@20`);
		assert.equal(engine.snapshot(30).oneShotArmed, true, key);
	}
	const silent = await armed({ keyText: (key) => (key === 'KeyA' ? 'a' : '') });
	assert.equal(play(silent, '+F5@10 -F5@20 +KeyA@30'), `+F5 -F5 ${SHIFTED_A}`);
});

test('Caps Lock and modifiers never spend it, whatever they type', async () => {
	for (const key of ['caps_lock', 'right_shift']) {
		const engine = await engineOf(
			{ tab: { tap: 'one_shot_shift' } },
			await layout({ keyText: () => 'a' })
		);
		play(engine, '+tab@0');
		assert.equal(play(engine, `+${key}@10 -${key}@20`), `+${key} -${key}`);
		assert.equal(engine.snapshot(30).oneShotArmed, true, key);
	}
});

test('a shared result replaces the capital', async () => {
	const engine = await armed({ planText: () => null });
	assert.equal(play(engine, '+space@10 ~space@20 -space@30'), '"-"');
	assert.equal(play(engine, '+space@40 -space@50'), '+space -space');
	const period = await armed({ planText: () => null });
	assert.equal(play(period, '+Period@10'), '" :"');
});

test('a character with no capital spends it and stays itself', async () => {
	const engine = await armed();
	assert.equal(play(engine, '+Digit1@10 -Digit1@20 +KeyA@30'), '+Digit1 -Digit1 +KeyA');
});

test('a capital the layout types elsewhere is typed as its strokes', async () => {
	const plans = {
		otherKey: [{ key: 'KeyB', mods: ['shift'] }],
		altGr: [{ key: 'KeyA', mods: ['altgr'] }],
		both: [{ key: 'KeyA', mods: ['shift', 'altgr'] }],
		bare: [{ key: 'KeyA', mods: [] }],
		two: [
			{ key: 'KeyA', mods: ['shift'] },
			{ key: 'KeyB', mods: [] }
		]
	};
	const typed = {
		otherKey: '+left_shift +KeyB -KeyB -left_shift',
		altGr: '+alt_gr +KeyA -KeyA -alt_gr',
		both: '+left_shift +alt_gr +KeyA -KeyA -alt_gr -left_shift',
		bare: '+KeyA -KeyA',
		two: '+left_shift +KeyA -KeyA -left_shift +KeyB -KeyB'
	};
	for (const [name, plan] of Object.entries(plans)) {
		const engine = await armed({ planText: () => plan });
		assert.equal(play(engine, '+KeyA@10'), typed[name], name);
	}
	const unknown = await armed({ planText: () => [{ key: 'KeyA', mods: ['hyper'] }] });
	assert.throws(() => play(unknown, '+KeyA@10'), /level modifier hyper/);
});

test('Caps Lock is lifted around typed strokes', async () => {
	const engine = await armed({}, { capsLocked: () => true });
	assert.equal(
		play(engine, '+KeyA@10'),
		'+caps_lock -caps_lock +left_shift +KeyA -KeyA -left_shift +caps_lock -caps_lock'
	);
	const truthy = await armed({}, { capsLocked: () => 1 });
	assert.equal(play(truthy, '+KeyA@10'), SHIFTED_A);
});

test('the level keys held are lifted around typed strokes, then restored', async () => {
	const engine = await armed({ planText: () => [{ key: 'KeyB', mods: [] }] });
	assert.equal(
		play(engine, '+right_shift@1 +alt_gr@2 +KeyA@10'),
		'+right_shift +alt_gr -right_shift( -alt_gr( +KeyB -KeyB +alt_gr) +right_shift)'
	);
	const hold = await armed(
		{ planText: () => [{ key: 'KeyB', mods: [] }] },
		{},
		{
			...ARM,
			tab: { hold: 'shift', tap: 'none' }
		}
	);
	assert.equal(
		play(hold, '+tab@1 ?@300 +KeyA@310'),
		'+left_shift -left_shift( +KeyB -KeyB +left_shift)'
	);
});

test('a tap that types a key reaches the armed Shift as that key would', async () => {
	const bindings = { ...ARM, right_ctrl: { tap: 'space' } };
	const special = await armed({}, {}, bindings);
	assert.equal(play(special, '+right_ctrl@10 -right_ctrl@20'), '"-"');
	const shifted = await armed(
		{ keyText: () => 'a', planText: () => [{ key: 'space', mods: ['shift'] }] },
		{},
		{ ...ARM, tab: { tap: 'space' } }
	);
	assert.equal(play(shifted, '+tab@10'), '+left_shift +space -space -left_shift');
	const plain = await armed({ keyText: () => '1' }, {}, { ...ARM, tab: { tap: 'space' } });
	assert.equal(play(plain, '+tab@10'), '+space -space');
});

test('title case raises the first letter of each word', async () => {
	const { titleCase } = await load('tap-hold', 'one_shot.js');
	assert.equal(titleCase('éCOLE du\tSOIR\nà nuit'), 'École Du\tSoir\nÀ Nuit');
	assert.equal(titleCase(''), '');
	const own = await armed({}, { titleCase: () => 'Z' });
	assert.equal(play(own, '+KeyA@10'), '"Z"');
});

test('the results: the magic key first, then the shared table', async () => {
	const { createOneShotResult } = await load('tap-hold', 'one_shot.js');
	const data = await tapHoldData();
	const lookup = createOneShotResult(data, '★');
	assert.deepEqual(['★', '.', 'toString', 'a'].map(lookup), ['J', ' :', null, null]);
	assert.equal(createOneShotResult(data, '.')('.'), 'J');
	assert.equal(createOneShotResult(data, null)('★'), null);
	for (const bad of [undefined, {}, { one_shot_shift: {} }])
		assert.throws(() => createOneShotResult(bad, null), /no one_shot_shift table/);
	for (const magic of ['', 5])
		assert.throws(() => createOneShotResult(data, magic), /character or null/);
});

test('RCtrl holds Shift only once past its threshold', async () => {
	const bindings = { right_ctrl: { tap: 'one_shot_shift' } };
	const tapped = await engineOf(bindings, await layout());
	assert.equal(play(tapped, '+right_ctrl@0 ?@200 -right_ctrl@200'), 'arm');
	const held = await engineOf(bindings, await layout());
	assert.equal(play(held, '+right_ctrl@0 ?@201 ?@300'), '+left_shift');
	assert.equal(play(held, '-right_ctrl@310'), '-left_shift');
});

test('LAlt arms at its press and does nothing more at its release', async () => {
	const bindings = { left_alt: { tap: 'one_shot_shift' } };
	const engine = await engineOf(bindings, await layout());
	assert.equal(play(engine, '+left_alt@0'), '+left_shift arm');
	assert.equal(play(engine, '-left_alt@10'), '-left_shift');
	const blocked = await engineOf(bindings, await layout());
	assert.equal(play(blocked, '+caps_lock@0 +left_alt@1 ~left_alt@2 -left_alt@9'), '+caps_lock');
	const chord = await engineOf(bindings, await layout());
	assert.equal(
		play(chord, '+left_ctrl@0 +left_alt@1 -left_alt@2'),
		'+left_ctrl +left_alt -left_alt'
	);
});

test('LAlt skips while RCtrl waits for its threshold', async () => {
	const engine = await engineOf(
		{ left_alt: { tap: 'one_shot_shift' }, right_ctrl: { tap: 'one_shot_shift' } },
		await layout()
	);
	assert.equal(play(engine, '+right_ctrl@0 +left_alt@10 -right_ctrl@100 -left_alt@110'), '');
});
