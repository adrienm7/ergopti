// packages/features/tap-hold/tests/web/unit/decision_corpus.test.js

/**
 * ==============================================================================
 * MODULE: Tap-Hold Decision Corpus Replay (web)
 * DESCRIPTION:
 * Replays apps/ergoptia/_shared/tests/corpus/tap_hold/decision_vectors.json
 * through the browser engine as the Linux suite replays it through its engine
 * (tests/meta/corpus/test_corpus_tap_hold_decisions.lua): tick() at each
 * event's time, then the event; every key press of a non-modifier key is a
 * stroke, prefixed with the modifiers down. The web engine follows the Windows
 * and Linux semantics, so a vector's linux divergence, if any, is its
 * expectation, and the macOS ones are not.
 *
 * FEATURES & RATIONALE:
 * 1. The vector count is the one the shared Lua contract pins
 *    (tap_hold_decision_contract.lua M.VECTOR_COUNT), read from that file, so
 *    a truncated corpus fails both suites.
 * 2. The thumb Backspace vectors are read the way the Linux test reads them
 *    (test_engine_modifier_key.lua, thumb-backspace-vectors).
 * ==============================================================================
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import {
	TAP_HOLD_DATA,
	createTapHoldEngine,
	createOneShotResult,
	createStrokeReader,
	spellStroke,
	recommendedBindings
} from '../../../src/web/index.js';
import { SHARED, sharedJson, usText, usPlan } from './fixture.js';

// ============================
// ======= 1/ Corpus ==========
// ============================

const corpus = sharedJson('tests', 'corpus', 'tap_hold', 'decision_vectors.json');
const thumb = sharedJson('tests', 'corpus', 'tap_hold', 'thumb_backspace_vectors.json');
const CONTRACT = readFileSync(
	path.join(SHARED, 'tests', 'lua', 'keyboard', 'tap_hold_decision_contract.lua'),
	'utf8'
);
const PINNED = Number((CONTRACT.match(/M\.VECTOR_COUNT\s*=\s*(\d+)/) || [])[1]);

// The corpus names a hold's modifier key by its side (left_win, right_alt).
const SIDED_NAME = Object.freeze({ alt_gr: 'right_alt', win: 'left_win', MetaRight: 'right_win' });

/**
 * Replays one vector and reads what applications receive.
 * @param {any} vector
 * @returns {{strokes: string[], holdPresses: string[]}}
 */
function replay(vector) {
	const engine = createTapHoldEngine({
		defaults: TAP_HOLD_DATA,
		bindings: vector.bindings,
		loneTapMaxMs: vector.lone_tap_max_ms === undefined ? 0 : vector.lone_tap_max_ms,
		keyText: usText,
		planText: usPlan,
		oneShotResult: createOneShotResult(TAP_HOLD_DATA, '★')
	});
	const reader = createStrokeReader(TAP_HOLD_DATA);
	const strokes = [];
	const holdPresses = [];
	const firstBound = (vector.events.find(
		(event) => event[0] === 'down' && vector.bindings[event[1]]
	) || [])[1];
	for (const [type, key, at] of vector.events) {
		const ticked = engine.tick(at);
		for (const event of ticked)
			assert.notEqual(event.type, 'action', `${vector.id}: the corpus taps keys only`);
		strokes.push(...reader.read(ticked));
		const out = engine.process({ type, key, at });
		for (const event of out)
			assert.notEqual(event.type, 'action', `${vector.id}: the corpus taps keys only`);
		if (type === 'down' && key === firstBound && holdPresses.length === 0) {
			for (const event of out) {
				if (event.type === 'down' && TAP_HOLD_DATA.modifier_keys[event.key]) {
					holdPresses.push(SIDED_NAME[event.key] || event.key);
				}
			}
		}
		strokes.push(...reader.read(out));
	}
	return { strokes: strokes.map(spellStroke), holdPresses };
}

// ============================
// ======= 2/ Decisions =======
// ============================

test('the decision corpus holds the vector count the Lua contract pins', () => {
	assert.ok(
		Number.isInteger(PINNED) && PINNED > 0,
		'tap_hold_decision_contract.lua pins no VECTOR_COUNT'
	);
	assert.equal(corpus.vectors.length, PINNED);
});

for (const vector of corpus.vectors) {
	const divergences = vector.divergences || {};
	const expected = divergences.linux || vector.expected;
	test(`(tap-hold-decision) ${vector.id}`, () => {
		assert.deepEqual(
			divergences.windows,
			undefined,
			'the web engine has one reference: Windows and Linux agree'
		);
		const got = replay(vector);
		assert.deepEqual(got.strokes, expected.strokes, vector.description);
		if (expected.hold_presses !== undefined)
			assert.deepEqual(got.holdPresses, expected.hold_presses);
	});
}

// ============================
// ======= 3/ Thumb Backspace =
// ============================

test('the thumb Backspace corpus holds every vector the Linux suite replays', () => {
	assert.ok(thumb.vectors.length > 0);
});

for (const vector of thumb.vectors) {
	test(`(thumb-backspace) ${vector.id}`, () => {
		const preset = recommendedBindings();
		const bindings = { left_alt: preset.left_alt };
		if (vector.right_ctrl_tap === 'one_shot_shift') bindings.right_ctrl = preset.right_ctrl;
		assert.equal(bindings.left_alt.tap, 'backspace', 'the preset thumb key taps Backspace');
		const engine = createTapHoldEngine({
			defaults: TAP_HOLD_DATA,
			bindings,
			loneTapMaxMs: 0,
			keyText: usText,
			planText: usPlan,
			oneShotResult: createOneShotResult(TAP_HOLD_DATA, null)
		});
		const KEY = { left_ctrl: 'left_ctrl', shift: 'left_shift', right_ctrl: 'right_ctrl' };
		let ctrl = false;
		vector.held.forEach((name, index) => {
			engine.process({ type: 'down', key: KEY[name], at: (index + 1) * 10 });
			// A plain RCtrl or LCtrl passes through as Ctrl; the one-shot holds Shift.
			if (name === 'left_ctrl' || (name === 'right_ctrl' && !bindings.right_ctrl)) ctrl = true;
		});
		engine.process({ type: 'down', key: 'left_alt', at: 100 });
		const out = engine.process({ type: 'up', key: 'left_alt', at: 180 });
		let deleted = null;
		let previous = null;
		for (const event of out) {
			if (event.type !== 'down' && event.type !== 'up') continue;
			if (event.key === 'left_ctrl' || event.key === 'right_ctrl') ctrl = event.type === 'down';
			else if (event.type === 'down' && (event.key === 'backspace' || event.key === 'delete')) {
				deleted = { key: event.key, ctrl, afterRight: previous === 'ArrowRight' };
			}
			if (event.type === 'down') previous = event.key;
		}
		assert.ok(deleted, 'the thumb tap deletes something');
		const got =
			(deleted.ctrl ? 'word' : 'char') +
			(deleted.key === 'delete' || deleted.afterRight ? '_forward' : '_back');
		assert.equal(got, vector.expected);
	});
}
