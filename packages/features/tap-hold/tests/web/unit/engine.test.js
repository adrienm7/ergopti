// packages/features/tap-hold/tests/web/unit/engine.test.js

/**
 * ==============================================================================
 * MODULE: Tap-Hold Web Engine Unit Tests
 * DESCRIPTION:
 * What the shared corpora do not cover and the browser relies on: the
 * generated data is fresh, KeyboardEvent codes name the catalogue keys, the
 * shipped preset runs, the layer is entered and left, the clock passed in
 * drives the rollover and the one-shot timeout, and invalid input throws.
 * ==============================================================================
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import {
	TAP_HOLD_DATA,
	createTapHoldEngine,
	createKeyNames,
	createOneShotResult,
	createStrokeReader,
	spellStroke,
	recommendedBindings
} from '../../../src/web/index.js';
import { repoPaths, require, usText, usPlan } from './fixture.js';

// ============================
// ======= 1/ Helpers =========
// ============================

/**
 * An engine with the US double for the one-shot Shift.
 * @param {object} bindings
 * @param {object} [extra]
 */
function engineOf(bindings, extra = {}) {
	return createTapHoldEngine({
		defaults: TAP_HOLD_DATA,
		bindings,
		keyText: usText,
		planText: usPlan,
		oneShotResult: createOneShotResult(TAP_HOLD_DATA, null),
		...extra
	});
}

/**
 * Plays [type, key, at] events with a tick before each and returns every output event.
 * @param {import('../../../src/web/engine.js').TapHoldEngine} engine
 * @param {[string, string, number][]} events
 */
function play(engine, events) {
	const out = [];
	for (const [type, key, at] of events) {
		out.push(...engine.tick(at));
		out.push(...engine.process({ type: /** @type {any} */ (type), key, at }));
	}
	return out;
}

/**
 * The spelled strokes of output events.
 * @param {any[]} events
 */
function strokes(events) {
	return createStrokeReader(TAP_HOLD_DATA).read(events).map(spellStroke);
}

// ============================
// ======= 2/ Data ============
// ============================

test('the generated data is what the generator makes of the shared sources', () => {
	const generator = require(repoPaths.abs('tools.build', 'gen-tap-hold-web-data.cjs'));
	assert.equal(readFileSync(generator.OUT, 'utf8'), generator.render(generator.collect()));
});

test('every catalogue key is named by its KeyboardEvent.code both ways', () => {
	const names = createKeyNames(TAP_HOLD_DATA);
	assert.ok(TAP_HOLD_DATA.catalog.length > 0);
	for (const entry of TAP_HOLD_DATA.catalog) {
		assert.equal(names.keyOfCode(entry.code), entry.id);
		assert.equal(names.codeOfKey(entry.id), entry.code);
	}
	assert.equal(names.keyOfCode('KeyA'), 'KeyA', 'a key outside the catalogue keeps its code');
	assert.equal(names.codeOfKey('KeyA'), 'KeyA', 'both ways');
	assert.throws(() => names.keyOfCode(''), TypeError);
});

test('the preset is the shipped [tap_hold.keys.*] at the global delay, as a fresh copy', () => {
	const preset = recommendedBindings();
	for (const binding of Object.values(preset)) {
		assert.equal(binding.threshold_ms, TAP_HOLD_DATA.timings.default_activation_ms);
	}
	preset.caps_lock.tap = 'escape';
	assert.notEqual(recommendedBindings().caps_lock.tap, 'escape');
});

// ============================
// ======= 3/ Preset ==========
// ============================

test('the preset runs: CapsLock taps Enter, LShift taps the copy action, chords hold Ctrl', () => {
	const engine = engineOf(recommendedBindings());
	assert.deepEqual(
		strokes(
			play(engine, [
				['down', 'caps_lock', 0],
				['up', 'caps_lock', 100]
			])
		),
		['enter']
	);
	const copy = play(engine, [
		['down', 'left_shift', 200],
		['up', 'left_shift', 300]
	]);
	assert.deepEqual(
		copy.filter((event) => event.type === 'action'),
		[{ type: 'action', action: 'copy', binding: 'tap_hold__left_shift' }]
	);
	const chord = play(engine, [
		['down', 'caps_lock', 400],
		['down', 'KeyA', 420],
		['up', 'KeyA', 450],
		['up', 'caps_lock', 480]
	]);
	assert.deepEqual(strokes(chord), ['ctrl+KeyA']);
});

test("the layer hold is entered at key-down and left at release; a mapped key is the layer's", () => {
	const engine = engineOf(recommendedBindings(), {
		layerMaps: (layer, key) => layer === 'nav' && key === 'KeyJ'
	});
	const out = play(engine, [
		['down', 'left_alt', 0],
		['down', 'KeyJ', 30],
		['up', 'KeyJ', 60],
		['down', 'KeyQ', 70],
		['up', 'KeyQ', 80],
		['up', 'left_alt', 120]
	]);
	assert.deepEqual(out, [
		{ type: 'layer', layer: 'nav', active: true },
		{ type: 'layer_key', layer: 'nav', key: 'KeyJ', edge: 'down' },
		{ type: 'layer_key', layer: 'nav', key: 'KeyJ', edge: 'up' },
		{ type: 'down', key: 'KeyQ' },
		{ type: 'up', key: 'KeyQ' },
		{ type: 'layer', layer: 'nav', active: false }
	]);
});

test('the layer swallows LAlt tapping Backspace while another key holds it', () => {
	const bindings = recommendedBindings();
	bindings.caps_lock = {
		hold_layer: 'nav',
		threshold_ms: TAP_HOLD_DATA.timings.default_activation_ms
	};
	const out = play(engineOf(bindings), [
		['down', 'caps_lock', 0],
		['down', 'left_alt', 30],
		['up', 'left_alt', 90],
		['up', 'caps_lock', 150]
	]);
	assert.deepEqual(out, [
		{ type: 'layer', layer: 'nav', active: true },
		{ type: 'layer', layer: 'nav', active: false }
	]);
});

test('a layer key tapping Backspace waits for CapsLock only when it is LAlt', () => {
	const events = [
		['down', 'caps_lock', 0],
		['down', 'thumb', 10],
		['up', 'thumb', 100]
	];
	const typed = (id) =>
		strokes(
			play(
				engineOf({ [id]: { tap: 'backspace', hold_layer: 'nav', threshold_ms: 200 } }),
				events.map(([type, key, at]) => [type, key === 'thumb' ? id : key, at])
			)
		);
	assert.deepEqual(typed('left_alt'), ['caps_lock'], 'CapsLock is down at the release: no tap');
	assert.deepEqual(typed('right_ctrl'), ['caps_lock', 'backspace']);
});

test('the snapshot names the layer held, and none once it is left', () => {
	const engine = engineOf(recommendedBindings());
	assert.equal(engine.snapshot(0).layer, null);
	play(engine, [['down', 'left_alt', 0]]);
	assert.equal(engine.snapshot(10).layer, 'nav');
	play(engine, [['up', 'left_alt', 400]]);
	assert.equal(engine.snapshot(400).layer, null);
});

test('on a layer, another key that would hold it is an ordinary key', () => {
	const hold = { hold_layer: 'nav', threshold_ms: TAP_HOLD_DATA.timings.default_activation_ms };
	const engine = engineOf({ caps_lock: hold, left_ctrl: hold });
	const out = play(engine, [
		['down', 'caps_lock', 0],
		['down', 'left_ctrl', 30],
		['up', 'left_ctrl', 400],
		['up', 'caps_lock', 500]
	]);
	assert.deepEqual(out, [
		{ type: 'layer', layer: 'nav', active: true },
		{ type: 'down', key: 'left_ctrl' },
		{ type: 'up', key: 'left_ctrl' },
		{ type: 'layer', layer: 'nav', active: false }
	]);
	assert.equal(engine.snapshot(510).layer, null);
});

test('a one-shot Shift is no longer armed once its time is over', () => {
	const engine = engineOf(
		{ caps_lock: { tap: 'one_shot_shift', hold: 'shift', threshold_ms: 200 } },
		{ oneShotTimeoutMs: 1000 }
	);
	assert.equal(engine.snapshot(0).oneShotArmed, false);
	play(engine, [
		['down', 'caps_lock', 0],
		['up', 'caps_lock', 100]
	]);
	assert.equal(engine.snapshot(200).oneShotArmed, true);
	assert.equal(engine.snapshot(5000).oneShotArmed, false);
});

test('a lone Alt hold is masked before its release, then its tap is typed', () => {
	const out = play(engineOf({ left_alt: { tap: 'backspace', hold: 'alt', threshold_ms: 200 } }), [
		['down', 'left_alt', 0],
		['up', 'left_alt', 100]
	]);
	assert.deepEqual(
		out.map((event) => event.type + (event.key ? ':' + event.key : '')),
		['down:left_alt', 'mask', 'up:left_alt', 'down:backspace', 'up:backspace']
	);
});

// ============================
// ======= 4/ Clock ===========
// ============================

test('tick() past the threshold makes an undecided typing key its hold and replays the key under it', () => {
	const engine = engineOf({ space: { hold: 'shift', threshold_ms: 200 } });
	const out = play(engine, [
		['down', 'space', 0],
		['down', 'KeyA', 50]
	]);
	assert.deepEqual(out, [], 'both keys wait while Space is undecided');
	assert.equal(engine.snapshot(100).undecided, 'space');
	assert.deepEqual(strokes(engine.tick(250)), ['shift+KeyA']);
});

test('a one-shot timeout of 0 has no time limit', () => {
	const engine = engineOf(
		{ caps_lock: { tap: 'one_shot_shift', hold: 'shift', threshold_ms: 200 } },
		{ oneShotTimeoutMs: 0 }
	);
	const out = play(engine, [
		['down', 'caps_lock', 0],
		['up', 'caps_lock', 100]
	]);
	assert.deepEqual(
		out.filter((event) => event.type === 'one_shot_shift'),
		[{ type: 'one_shot_shift', until: Infinity }]
	);
	assert.equal(engine.snapshot(1e9).oneShotArmed, true);
	assert.deepEqual(
		strokes(
			play(engine, [
				['down', 'a', 1e9],
				['up', 'a', 1e9 + 50]
			])
		),
		['shift+a']
	);
});

test('the one-shot Shift types the shared result of Space through the layout', () => {
	const engine = engineOf({
		caps_lock: { tap: 'one_shot_shift', hold: 'shift', threshold_ms: 200 }
	});
	const out = play(engine, [
		['down', 'caps_lock', 0],
		['up', 'caps_lock', 100],
		['down', 'space', 200],
		['up', 'space', 230]
	]);
	assert.equal(TAP_HOLD_DATA.one_shot_shift.results[' '], '-');
	assert.deepEqual(strokes(out), ['Minus']);
});

test('a click under a hold key makes its release no tap', () => {
	const engine = engineOf(recommendedBindings());
	engine.process({ type: 'down', key: 'caps_lock', at: 0 });
	engine.activity();
	assert.deepEqual(strokes(engine.process({ type: 'up', key: 'caps_lock', at: 100 })), []);
});

test('releaseAll() lifts every hold and leaves the layer', () => {
	const engine = engineOf(recommendedBindings());
	play(engine, [
		['down', 'caps_lock', 0],
		['down', 'left_alt', 10]
	]);
	assert.deepEqual(engine.releaseAll(), [
		{ type: 'up', key: 'left_ctrl' },
		{ type: 'layer', layer: 'nav', active: false }
	]);
	assert.deepEqual(engine.snapshot(20).held, []);
});

// ============================
// ======= 5/ Fail fast =======
// ============================

test('invalid configuration and events throw', () => {
	assert.throws(
		() => engineOf({ fn: { tap: 'enter', hold: 'ctrl', threshold_ms: 200 } }),
		/catalogue/
	);
	assert.throws(
		() => engineOf({ caps_lock: { tap: 'enter', hold: 'ctrl', threshold_ms: 0 } }),
		RangeError
	);
	assert.throws(
		() => engineOf({ caps_lock: { hold: 'hyper', threshold_ms: 200 } }),
		/hold-picker modifier/
	);
	assert.throws(
		() => engineOf({ caps_lock: { hold: 'ctrl', hold_layer: 'nav', threshold_ms: 200 } }),
		/both/
	);
	assert.throws(
		() => engineOf({}, { loneTapMaxMs: TAP_HOLD_DATA.lone_modifier_tap_max_ms.max + 1 }),
		RangeError
	);
	assert.throws(
		() =>
			createTapHoldEngine({
				defaults: TAP_HOLD_DATA,
				bindings: { caps_lock: { tap: 'one_shot_shift', hold: 'shift', threshold_ms: 200 } }
			}),
		/one-shot Shift needs/
	);
	assert.throws(() => createTapHoldEngine({ bindings: {} }), /TAP_HOLD_DATA/);
	const engine = engineOf({});
	engine.process({ type: 'down', key: 'KeyA', at: 100 });
	assert.throws(() => engine.process({ type: 'up', key: 'KeyA', at: 50 }), /went back/);
	assert.throws(() => engine.process({ type: 'press', key: 'KeyA', at: 200 }), TypeError);
	assert.throws(() => engine.tick(Number.NaN), TypeError);
	assert.throws(() => engine.process({ type: 'down', key: '', at: 200 }), /names its key/);
	assert.throws(() => engine.process(/** @type {any} */ (null)), TypeError);
	assert.throws(() => createTapHoldEngine(/** @type {any} */ (undefined)), /needs options/);
	assert.throws(() => recommendedBindings(/** @type {any} */ ({})), /no preset/);
	assert.throws(() => createKeyNames(/** @type {any} */ ({})), /TAP_HOLD_DATA/);
	assert.throws(() => createKeyNames(TAP_HOLD_DATA).codeOfKey(''), /key name/);
});
