// tools/test/test-mutation-tap-hold-timing.cjs

/**
 * ==============================================================================
 * MODULE: Browser Tap or Hold
 * DESCRIPTION:
 * Where a press of the site's tap-hold keys stops being a tap: the shared
 * minimum, the threshold, the lone modifier window, a chord, a click, and the
 * typing keys decided by the order of the releases.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { load } = require('./lib/mutation-web-load.cjs');
const { engineOf, play } = require('./lib/mutation-tap-hold-engine.cjs');

const CAPS = { caps_lock: { tap: 'enter', hold: 'ctrl' } };
const TAB = { tab: { hold: 'ctrl' } };
const TAPPED = '+left_ctrl -left_ctrl +enter -enter';
const HELD = '+left_ctrl -left_ctrl';

/** Whether a key pressed alone and released after `ms` still tapped. */
async function tapsAt(bindings, id, ms, options) {
	const engine = await engineOf(bindings, options);
	const out = play(engine, `+${id}@0 ?@${ms} -${id}@${ms}`);
	return { out, engine };
}

test('the threshold itself is still a tap, a millisecond more is not', async () => {
	const strict = { loneTapMaxMs: 0 };
	for (const [ms, out] of [
		[49, HELD],
		[50, TAPPED],
		[200, TAPPED],
		[201, HELD]
	])
		assert.equal((await tapsAt(CAPS, 'caps_lock', ms, strict)).out, out, `${ms} ms`);
});

test('a modifier pressed alone taps up to the lone window', async () => {
	assert.equal((await tapsAt(CAPS, 'caps_lock', 500)).out, TAPPED);
	assert.equal((await tapsAt(CAPS, 'caps_lock', 501)).out, HELD);
	const { tapMaxMs } = await load('tap-hold', 'events.js');
	assert.equal(tapMaxMs(200, true, 500), 500);
	assert.equal(tapMaxMs(200, false, 500), 200);
	assert.equal(tapMaxMs(200, true, 0), 200);
	assert.equal(tapMaxMs(600, true, 500), 600);
});

test('keys outside the lone modifier rule keep their threshold', async () => {
	const cases = [
		['left_alt', { tap: 'backspace', hold_layer: 'nav' }, 'in:nav out:nav'],
		['tab', { tap: 'enter', hold: 'ctrl' }, '+left_ctrl -left_ctrl'],
		['tab', { tap: 'alt_tab_monitor' }, '+left_alt mask -left_alt'],
		['right_ctrl', { tap: 'tab' }, '+right_ctrl -right_ctrl'],
		['left_alt', { tap: 'alt_tab_monitor' }, '+left_alt mask -left_alt']
	];
	for (const [id, binding, out] of cases)
		assert.equal((await tapsAt({ [id]: binding }, id, 201)).out, out, `${id} ${binding.tap}`);
	const shift = { left_shift: { tap: 'copy', hold: 'shift' } };
	assert.equal((await tapsAt(shift, 'left_shift', 300)).out, '+left_shift -left_shift !copy');
});

test('a chord under a hold is no tap, whichever edge the other key makes', async () => {
	const scripts = {
		'+caps_lock@0 +KeyA@60 -KeyA@70 -caps_lock@100': '+left_ctrl +KeyA -KeyA -left_ctrl',
		'+KeyA@0 +caps_lock@10 -KeyA@70 -caps_lock@100': '+KeyA +left_ctrl -KeyA -left_ctrl',
		'+KeyA@0 +caps_lock@10 ~KeyA@70 -caps_lock@100': '+KeyA +left_ctrl ~KeyA -left_ctrl',
		'+caps_lock@0 ~caps_lock@60 -caps_lock@100': TAPPED
	};
	for (const [script, out] of Object.entries(scripts))
		assert.equal(play(await engineOf(CAPS), script), out, script);
});

test('a click or a wheel turn makes the hold a chord', async () => {
	const engine = await engineOf(CAPS);
	play(engine, '+caps_lock@0');
	engine.activity();
	assert.equal(play(engine, '-caps_lock@100'), '-left_ctrl');
});

test('a typing key decides by the releases only when its tap is itself', async () => {
	const other = await engineOf({ tab: { hold: 'ctrl', tap: 'enter' } });
	assert.equal(play(other, '+tab@0'), '+left_ctrl');
	const same = await engineOf({ tab: { hold: 'ctrl', tap: 'tab' } });
	assert.equal(play(same, '+tab@0'), '');
});

test('a typing key tapped alone is itself, however long it was down', async () => {
	assert.equal(play(await engineOf(TAB), '+tab@0 -tab@150'), '+tab -tab');
	assert.equal(play(await engineOf(TAB), '+tab@0 ~tab@100 -tab@900'), '+tab -tab');
});

test('a typing key past its threshold is its hold', async () => {
	const engine = await engineOf(TAB);
	assert.equal(play(engine, '+tab@0 ?@200'), '');
	assert.equal(engine.snapshot(200).undecided, 'tab');
	assert.equal(play(engine, '?@201'), '+left_ctrl');
	assert.equal(play(engine, '-tab@210'), '-left_ctrl');
});

test('the order of the releases decides a rolled typing key', async () => {
	const scripts = {
		'+tab@0 +KeyA@20 -KeyA@40 -tab@60': '+left_ctrl +KeyA -KeyA -left_ctrl',
		'+tab@0 +KeyA@20 -tab@40 -KeyA@60': '+tab -tab +KeyA -KeyA',
		'+tab@0 +KeyA@20 ~KeyA@30 -tab@40': '+tab -tab +KeyA',
		'+tab@0 +KeyA@20 +KeyB@30 -tab@40': '+tab -tab +KeyA +KeyB',
		'+KeyA@0 +tab@10 -KeyA@20 -tab@60': '+KeyA -KeyA +tab -tab',
		'+tab@0 +KeyA@20 ?@300 -tab@310': '+left_ctrl +KeyA -left_ctrl'
	};
	for (const [script, out] of Object.entries(scripts))
		assert.equal(play(await engineOf(TAB), script), out, script);
});

test('a roll held alone past the threshold without a tick still types its key', async () => {
	assert.equal(play(await engineOf(TAB), '+tab@0 -tab@5000'), '+tab -tab');
});

test('a second key struck over a typing key decides its tap at once', async () => {
	const engine = await engineOf(TAB);
	assert.equal(play(engine, '+tab@0 +KeyA@20'), '');
	assert.equal(play(engine, '+KeyB@30'), '+tab -tab +KeyA +KeyB');
});

test('a tapped typing key can be typed again', async () => {
	const engine = await engineOf(TAB);
	assert.equal(play(engine, '+tab@0 -tab@60 +tab@70 -tab@90'), '+tab -tab +tab -tab');
});

test('a key released no longer blocks a tap', async () => {
	const bindings = { left_ctrl: { tap: 'enter', hold: 'ctrl' } };
	const engine = await engineOf(bindings);
	play(engine, '+caps_lock@0 -caps_lock@5');
	assert.equal(play(engine, '+left_ctrl@10 -left_ctrl@100'), TAPPED);
});

test('a second press of a key already held changes nothing', async () => {
	const bindings = { caps_lock: { hold: 'ctrl' }, win: { hold: 'alt', tap: 'enter' } };
	const engine = await engineOf(bindings);
	play(engine, '+caps_lock@0 +win@10 +caps_lock@20');
	assert.equal(play(engine, '-win@100'), 'mask -left_alt +enter -enter');
});

test('a click while a typing key is undecided cancels its tap', async () => {
	const engine = await engineOf(TAB);
	play(engine, '+tab@0');
	engine.activity();
	assert.equal(play(engine, '-tab@100'), '');
});

test('a queued bound key is timed from its own press', async () => {
	const bindings = { ...TAB, ...CAPS };
	const out = play(await engineOf(bindings), '+tab@0 +caps_lock@100 -tab@180 -caps_lock@480');
	assert.equal(out, '+tab -tab +left_ctrl -left_ctrl +enter -enter');
});

test('LCtrl does not tap when CapsLock or LAlt was down at its press', async () => {
	const bindings = { left_ctrl: { tap: 'enter', hold: 'ctrl' } };
	for (const blocker of ['caps_lock', 'left_alt']) {
		const engine = await engineOf(bindings);
		const out = play(engine, `+${blocker}@0 +left_ctrl@10 -left_ctrl@100`);
		assert.equal(out, `+${blocker} +left_ctrl -left_ctrl`, blocker);
	}
	const free = await engineOf(bindings);
	assert.equal(play(free, '+KeyA@0 +left_ctrl@10 -left_ctrl@100'), `+KeyA ${TAPPED}`);
});

test('LAlt with a layer does not tap Backspace under CapsLock', async () => {
	const layered = { left_alt: { tap: 'backspace', hold_layer: 'nav' } };
	const script = '+caps_lock@0 +left_alt@10 -left_alt@100';
	assert.equal(play(await engineOf(layered), script), '+caps_lock in:nav out:nav');
	const plain = { left_alt: { tap: 'backspace', hold: 'ctrl' } };
	assert.equal(
		play(await engineOf(plain), script),
		'+caps_lock +left_ctrl -left_ctrl +backspace -backspace'
	);
});
