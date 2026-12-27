// tools/test/test-mutation-tap-hold-bindings.cjs

/**
 * ==============================================================================
 * MODULE: Browser Tap-Hold Bindings
 * DESCRIPTION:
 * What each binding the site accepts holds and taps, and every option it
 * refuses, with the reason.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { load } = require('./lib/mutation-web-load.cjs');
const { engineOf, layout, play, tapHoldData } = require('./lib/mutation-tap-hold-engine.cjs');

/** What one binding sends on a short press and on its release. */
async function pressed(id, binding, options) {
	const engine = await engineOf({ [id]: binding }, options);
	return [play(engine, `+${id}@0`), play(engine, `-${id}@100`)];
}

test('each picker modifier holds its key, RCtrl and RShift their own side', async () => {
	const cases = [
		['caps_lock', 'ctrl', 'left_ctrl'],
		['caps_lock', 'shift', 'left_shift'],
		['caps_lock', 'alt', 'left_alt'],
		['caps_lock', 'alt_gr', 'alt_gr'],
		['caps_lock', 'win', 'win'],
		['right_ctrl', 'ctrl', 'right_ctrl'],
		['right_ctrl', 'shift', 'left_shift'],
		['right_shift', 'shift', 'right_shift'],
		['right_shift', 'ctrl', 'left_ctrl']
	];
	for (const [id, hold, key] of cases) {
		const engine = await engineOf({ [id]: { hold, tap: 'none' } });
		assert.equal(play(engine, `+${id}@0`), `+${key}`, `${id} ${hold}`);
	}
});

test('a tap without a hold does what its Windows hotkey does', async () => {
	const cases = [
		['left_shift', 'copy', '+left_shift', '-left_shift !copy'],
		['left_ctrl', 'paste', '+left_ctrl', '-left_ctrl !paste'],
		['right_shift', 'cut', '+right_shift', '-right_shift !cut'],
		['alt_gr', 'enter', '+alt_gr', 'mask -alt_gr +enter -enter'],
		['tab', 'alt_tab_monitor', '+left_alt', 'mask -left_alt !alt_tab_monitor'],
		['left_alt', 'alt_tab_monitor', '+left_alt', 'mask -left_alt !alt_tab_monitor'],
		['right_ctrl', 'tab', '+right_ctrl', '-right_ctrl +tab -tab'],
		['caps_lock', 'enter', '+enter -enter', ''],
		['left_alt', 'enter', '+enter -enter', ''],
		['tab', 'copy', '!copy', ''],
		['right_ctrl', 'enter', '+enter -enter', '']
	];
	for (const [id, tap, down, up] of cases)
		assert.deepEqual(await pressed(id, { tap }), [down, up], `${id} ${tap}`);
});

test('the one-shot Shift rules of LAlt and RCtrl', async () => {
	const options = await layout();
	const tap = { tap: 'one_shot_shift' };
	assert.deepEqual(await pressed('left_alt', tap, options), ['+left_shift arm', '-left_shift']);
	assert.deepEqual(await pressed('right_ctrl', tap, options), ['', 'arm']);
	const held = await engineOf({ right_ctrl: { ...tap, hold: 'shift' } }, options);
	assert.equal(play(held, '+right_ctrl@0 -right_ctrl@300'), '+left_shift -left_shift');
});

test('a key with its own hold takes no rule of the tables', async () => {
	assert.deepEqual(await pressed('left_shift', { tap: 'copy', hold: 'ctrl' }), [
		'+left_ctrl',
		'-left_ctrl !copy'
	]);
	assert.deepEqual(await pressed('left_alt', { tap: 'enter', hold_layer: 'nav' }), [
		'in:nav',
		'out:nav +enter -enter'
	]);
});

test('an instant tap repeats with its key, then answers again', async () => {
	const engine = await engineOf({ caps_lock: { tap: 'escape' } });
	assert.equal(
		play(engine, '+caps_lock@0 ~caps_lock@300 -caps_lock@400 +caps_lock@500'),
		'+escape -escape +escape -escape +escape -escape'
	);
});

test('a binding that changes nothing leaves the key alone', async () => {
	const engine = await engineOf({
		caps_lock: {},
		tab: { hold: 'ctrl', enabled: false },
		space: { hold: 'ctrl', enabled: true },
		enter: { tap: 'none' }
	});
	const handled = ['caps_lock', 'tab', 'space', 'enter'].map((key) => engine.handles(key));
	assert.deepEqual(handled, [false, false, true, true]);
	assert.equal(play(engine, '+caps_lock@0 -caps_lock@10'), '+caps_lock -caps_lock');
	assert.equal(play(engine, '+enter@20 -enter@30'), '');
});

test('each invalid binding is refused with its reason', async () => {
	const cases = [
		[{ nope: {} }, /'nope' is no tap-hold catalogue key/],
		[{ tab: null }, /must be an object/],
		[{ tab: { threshold_ms: 200, hold: '' } }, /hold must be a non-empty string/],
		[{ tab: { threshold_ms: 200, hold: 4 } }, /hold must be a non-empty string/],
		[{ tab: { threshold_ms: 200, hold: 'hyper' } }, /'hyper' is not a hold-picker modifier/],
		[{ tab: { threshold_ms: 200, hold: 'ctrl+hyper' } }, /'hyper' is not a hold-picker modifier/],
		[{ tab: { threshold_ms: 200, hold_layer: 'fn' } }, /'fn' is not a hold-picker layer/],
		[
			{ tab: { threshold_ms: 200, hold: 'ctrl', hold_layer: 'nav' } },
			/both a modifier and a layer/
		],
		[{ tab: { threshold_ms: 200, tap: '' } }, /tap must be a non-empty string/],
		[{ tab: { threshold_ms: 200, tap: 3 } }, /tap must be a non-empty string/],
		[
			{ tab: { threshold_ms: 200, tap: 'one_shot_shift' } },
			/needs keyText, planText and oneShotResult/
		]
	];
	const { createTapHoldEngine } = await load('tap-hold', 'engine.js');
	const defaults = await tapHoldData();
	for (const [bindings, reason] of cases)
		assert.throws(() => createTapHoldEngine({ defaults, bindings }), reason);
});

test('thresholds and options are bounded', async () => {
	for (const threshold_ms of [0, 10001, 1.5, undefined, '200'])
		await assert.rejects(
			engineOf({ tab: { hold: 'ctrl', threshold_ms } }),
			/tab\.threshold_ms must be a whole number of ms from 1 to 10000/,
			String(threshold_ms)
		);
	for (const threshold_ms of [1, 10000]) await engineOf({ tab: { hold: 'ctrl', threshold_ms } });
	await assert.rejects(engineOf({}, { keyText: 'a' }), /keyText must be a function/);
	await engineOf({}, { keyText: null });
	for (const bindings of [undefined, null, 'tab']) {
		const { compileBindings } = await load('tap-hold', 'bindings.js');
		assert.throws(() => compileBindings(bindings), /options.bindings must be an object/);
	}
});

test('a one-shot Shift needs all three layout callbacks', async () => {
	const bindings = { caps_lock: { tap: 'one_shot_shift' } };
	const all = await layout();
	for (const missing of ['keyText', 'planText', 'oneShotResult'])
		await assert.rejects(engineOf(bindings, { ...all, [missing]: null }), /layout's to say/);
	await engineOf(bindings, all);
});

test('the tap keys the engine types by name', async () => {
	const { KEY_TAPS } = await load('tap-hold', 'bindings.js');
	for (const key of 'enter tab backspace escape delete space caps_lock'.split(' ')) {
		const engine = await engineOf({ right_shift: { hold: 'shift', tap: key } });
		const out = play(engine, '+right_shift@0 -right_shift@100');
		assert.equal(out, `+right_shift -right_shift +${key} -${key}`);
		assert.equal(KEY_TAPS[key], key);
	}
});
