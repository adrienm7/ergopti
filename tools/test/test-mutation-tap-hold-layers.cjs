// tools/test/test-mutation-tap-hold-layers.cjs

/**
 * ==============================================================================
 * MODULE: Browser Tap-Hold Layers and Held Modifiers
 * DESCRIPTION:
 * What other keys do under a held layer or a held modifier, and how the held
 * keys go back up, in every order.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { engineOf, layout, play, spell } = require('./lib/mutation-tap-hold-engine.cjs');

const LAYER = { caps_lock: { hold_layer: 'nav' } };
const mapsA = { layerMaps: (layer, key) => layer === 'nav' && key === 'KeyA' };

test('a key the layer maps stays the layer key until its release', async () => {
	const engine = await engineOf(LAYER, mapsA);
	assert.equal(
		play(engine, '+caps_lock@0 +KeyA@10 +KeyA@15 ~KeyA@20 +KeyB@30 -KeyB@40'),
		'in:nav nav+KeyA nav~KeyA +KeyB -KeyB'
	);
	assert.equal(play(engine, '-caps_lock@50 ~KeyA@60 -KeyA@70'), 'out:nav nav~KeyA nav-KeyA');
	assert.equal(play(engine, '+KeyA@80 -KeyA@90'), '+KeyA -KeyA');
});

test('no layer map is read while no layer is held', async () => {
	const engine = await engineOf(LAYER, { layerMaps: () => true });
	assert.equal(play(engine, '+KeyA@0 -KeyA@10'), '+KeyA -KeyA');
});

test('a released hold leaves nothing for releaseAll', async () => {
	const engine = await engineOf({ caps_lock: { hold: 'ctrl+shift' }, tab: { hold: 'alt' } });
	play(engine, '+caps_lock@0 -caps_lock@900');
	assert.equal(spell(engine.releaseAll()), '');
	const two = await engineOf({ caps_lock: { hold: 'ctrl' }, win: { hold: 'alt' } });
	play(two, '+caps_lock@0 +win@10 -caps_lock@900');
	assert.equal(spell(two.releaseAll()), '-left_alt');
});

test('a repeated physical modifier stays held', async () => {
	const engine = await engineOf({ tab: { hold: 'alt', tap: 'none' } });
	assert.equal(
		play(engine, '+left_shift@0 ~left_shift@10 +tab@20'),
		'+left_shift ~left_shift +tab'
	);
});

test('a layer map that does not answer true maps nothing', async () => {
	for (const layerMaps of [() => 'yes', undefined]) {
		const engine = await engineOf(LAYER, { layerMaps });
		assert.equal(play(engine, '+caps_lock@0 +KeyA@10'), 'in:nav +KeyA');
	}
});

test('a bound key under the layer is the layer key, or itself', async () => {
	const bindings = { ...LAYER, space: { hold: 'ctrl' }, tab: { hold: 'alt' } };
	const maps = { layerMaps: (layer, key) => key === 'space' };
	const engine = await engineOf(bindings, maps);
	assert.equal(play(engine, '+caps_lock@0 +space@10 -space@20'), 'in:nav nav+space nav-space');
	assert.equal(play(engine, '+tab@30 ~tab@40 -tab@50 -caps_lock@60'), '+tab ~tab -tab out:nav');
	assert.equal(play(engine, '+tab@70 -tab@80'), '+tab -tab');
});

test('LAlt tapping Backspace is swallowed under another key layer', async () => {
	const bindings = { ...LAYER, left_alt: { tap: 'backspace', hold_layer: 'nav' } };
	const engine = await engineOf(bindings, { layerMaps: () => true });
	const script = '+caps_lock@0 +left_alt@10 ~left_alt@20 -left_alt@70';
	assert.equal(play(engine, script), 'in:nav');
	const other = { ...LAYER, left_alt: { tap: 'enter', hold_layer: 'nav' } };
	const passed = await engineOf(other);
	assert.equal(
		play(passed, '+caps_lock@0 +left_alt@10 -left_alt@70'),
		'in:nav +left_alt -left_alt'
	);
});

test('a bound key pressed under the layer makes the holder a chord', async () => {
	const bindings = { caps_lock: { tap: 'enter', hold_layer: 'nav' }, tab: { hold: 'alt' } };
	const engine = await engineOf(bindings);
	assert.equal(
		play(engine, '+caps_lock@0 +tab@10 -tab@60 -caps_lock@100'),
		'in:nav +tab -tab out:nav'
	);
});

test('a typing key can hold a layer by the order of the releases', async () => {
	const engine = await engineOf({ space: { hold_layer: 'nav' } }, mapsA);
	assert.equal(
		play(engine, '+space@0 +KeyA@10 -KeyA@20 -space@30'),
		'in:nav nav+KeyA nav-KeyA out:nav'
	);
});

test('two holds go back up in either order', async () => {
	const bindings = {
		caps_lock: { hold: 'ctrl', tap: 'none' },
		left_alt: { hold: 'shift', tap: 'none' }
	};
	const down = '+caps_lock@0 +left_alt@10';
	const first = await engineOf(bindings);
	assert.equal(
		play(first, `${down} -caps_lock@300 -left_alt@310`),
		'+left_ctrl +left_shift -left_ctrl -left_shift'
	);
	const second = await engineOf(bindings);
	assert.equal(
		play(second, `${down} -left_alt@300 -caps_lock@310`),
		'+left_ctrl +left_shift -left_shift -left_ctrl'
	);
});

test('several modifiers of one hold come up in reverse', async () => {
	const engine = await engineOf({ caps_lock: { hold: 'ctrl+shift+win' } });
	assert.equal(
		play(engine, '+caps_lock@0 -caps_lock@900'),
		'+left_ctrl +left_shift +win mask -win -left_shift -left_ctrl'
	);
});

test('a modifier two holds share goes up with the last one', async () => {
	const bindings = {
		caps_lock: { hold: 'ctrl', tap: 'none' },
		left_alt: { hold: 'ctrl', tap: 'none' }
	};
	for (const [a, b] of [
		['caps_lock', 'left_alt'],
		['left_alt', 'caps_lock']
	]) {
		const engine = await engineOf(bindings);
		assert.equal(play(engine, '+caps_lock@0 +left_alt@10'), '+left_ctrl');
		assert.equal(play(engine, `-${a}@300`), '');
		assert.equal(play(engine, `-${b}@310`), '-left_ctrl');
	}
});

test('a modifier the hand holds is neither pressed nor released again', async () => {
	const engine = await engineOf({ caps_lock: { hold: 'ctrl', tap: 'none' } });
	assert.equal(play(engine, '+left_ctrl@0 +caps_lock@10 -caps_lock@300'), '+left_ctrl');
	assert.equal(play(engine, '-left_ctrl@310'), '-left_ctrl');
	const other = await engineOf({ caps_lock: { hold: 'ctrl', tap: 'none' } });
	assert.equal(
		play(other, '+caps_lock@0 +left_ctrl@10 -left_ctrl@20 -caps_lock@300'),
		'+left_ctrl -left_ctrl'
	);
});

test('a lone Alt or Super hold is masked, a used one is not', async () => {
	for (const [hold, key] of [
		['alt', 'left_alt'],
		['alt_gr', 'alt_gr'],
		['win', 'win']
	]) {
		const bindings = { caps_lock: { hold } };
		const lone = await engineOf(bindings);
		assert.equal(play(lone, '+caps_lock@0 -caps_lock@900'), `+${key} mask -${key}`);
		const used = await engineOf(bindings);
		assert.equal(play(used, '+caps_lock@0 +KeyA@10 -caps_lock@900'), `+${key} +KeyA -${key}`);
		const hand = await engineOf(bindings);
		assert.equal(play(hand, `+${key}@0 +caps_lock@10 -caps_lock@900`), `+${key}`);
	}
	const shared = await engineOf({
		caps_lock: { hold: 'alt', tap: 'none' },
		win: { hold: 'alt', tap: 'none' }
	});
	assert.equal(play(shared, '+caps_lock@0 +win@10 -win@900 -caps_lock@910'), '+left_alt -left_alt');
});

test('a second key pressed makes a hold a chord before anything is released', async () => {
	const enter = { hold: 'ctrl', tap: 'enter' };
	const cases = [
		[{ hold: 'win', tap: 'none' }, '+left_ctrl +win -left_ctrl'],
		[{ tap: 'escape' }, '+left_ctrl +escape -escape -left_ctrl']
	];
	for (const [other, out] of cases) {
		const engine = await engineOf({ caps_lock: enter, left_alt: other });
		assert.equal(play(engine, '+caps_lock@0 +left_alt@10 -caps_lock@100'), out);
	}
	const native = await engineOf({ caps_lock: enter, tab: { hold: 'alt' } });
	assert.equal(play(native, '+caps_lock@0 +tab@10 -caps_lock@100'), '+left_ctrl +tab -left_ctrl');
	const layer = { caps_lock: { hold_layer: 'nav', tap: 'enter' }, tab: { hold: 'alt' } };
	const under = await engineOf(layer);
	assert.equal(play(under, '+caps_lock@0 +tab@10 -caps_lock@100'), 'in:nav +tab out:nav');
});

test('a layer key still down after its layer blocks the one-shot Shift', async () => {
	for (const key of ['left_shift', 'left_ctrl']) {
		const engine = await engineOf(
			{ ...LAYER, left_alt: { tap: 'one_shot_shift' } },
			{ ...(await layout()), layerMaps: (layer, pressed) => pressed === key }
		);
		play(engine, `+caps_lock@0 +${key}@10 -caps_lock@300`);
		assert.equal(play(engine, '+left_alt@310 -left_alt@320'), '', key);
	}
});

test('a native key goes back to its binding once released', async () => {
	const engine = await engineOf({ tab: { hold: 'alt', tap: 'none' } });
	play(engine, '+left_shift@0 +tab@10');
	assert.equal(play(engine, '~tab@20 -tab@30 -left_shift@40'), '~tab -tab -left_shift');
	assert.equal(play(engine, '+tab@50'), '+left_alt');
});

test('a released hold can be taken again', async () => {
	const engine = await engineOf({ caps_lock: { hold: 'ctrl', tap: 'none' } });
	assert.equal(
		play(engine, '+caps_lock@0 -caps_lock@900 +caps_lock@910'),
		'+left_ctrl -left_ctrl +left_ctrl'
	);
});

test('keys that are themselves under a held modifier stay native', async () => {
	const keys = 'escape backspace tab enter space delete context_menu'.split(' ');
	for (const key of keys) {
		const bindings = { [key]: { hold: 'alt', tap: 'none' }, caps_lock: { hold: 'ctrl' } };
		const physical = await engineOf(bindings);
		assert.equal(
			play(physical, `+left_shift@0 +${key}@10 -${key}@20 -left_shift@30`),
			`+left_shift +${key} -${key} -left_shift`,
			key
		);
		const emitted = await engineOf(bindings);
		assert.equal(play(emitted, `+caps_lock@0 +${key}@10`), `+left_ctrl +${key}`, key);
	}
	const released = await engineOf({ tab: { hold: 'alt', tap: 'none' } });
	assert.equal(
		play(released, '+left_shift@0 -left_shift@5 +tab@10 ?@900'),
		'+left_shift -left_shift +left_alt'
	);
});

test('a native press under a modifier makes the holds chords', async () => {
	const bindings = { tab: { hold: 'alt' }, caps_lock: { hold: 'ctrl', tap: 'enter' } };
	const engine = await engineOf(bindings);
	assert.equal(
		play(engine, '+caps_lock@0 +tab@10 -tab@60 -caps_lock@100'),
		'+left_ctrl +tab -tab -left_ctrl'
	);
});

test('a key that is not down comes through its release', async () => {
	const engine = await engineOf({ caps_lock: { hold: 'ctrl' } });
	assert.equal(play(engine, '-caps_lock@0'), '-caps_lock');
	assert.equal(play(engine, '+caps_lock@10 +caps_lock@20 ~caps_lock@30'), '+left_ctrl');
});

test('releaseAll lets go of everything, latest first, and forgets', async () => {
	const bindings = { caps_lock: { hold: 'ctrl+shift' }, left_alt: { hold_layer: 'nav' } };
	const engine = await engineOf(bindings, mapsA);
	play(engine, '+caps_lock@0 +KeyB@5 +left_alt@10 +KeyA@20');
	assert.equal(spell(engine.releaseAll()), '-left_shift -left_ctrl nav-KeyA out:nav');
	assert.equal(spell(engine.releaseAll()), '');
	assert.equal(play(engine, '+KeyA@30'), '+KeyA');
});

test('releaseAll leaves what the hand still holds', async () => {
	const engine = await engineOf({ caps_lock: { hold: 'ctrl' } });
	play(engine, '+left_ctrl@0 +caps_lock@10');
	assert.equal(spell(engine.releaseAll()), '');
});

test('a tap types its key lifted and back when that key is already down', async () => {
	const options = await layout();
	const engine = await engineOf({ caps_lock: { tap: 'tab' } }, options);
	assert.equal(play(engine, '+tab@0 +caps_lock@10'), '+tab -tab( +tab)');
});
