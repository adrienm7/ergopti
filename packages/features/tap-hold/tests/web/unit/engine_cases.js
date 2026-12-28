// packages/features/tap-hold/tests/web/unit/engine_cases.js

/**
 * ==============================================================================
 * MODULE: Tap-Hold Engine Cases
 * DESCRIPTION:
 * Random sequences of keys over random bindings, and what the browser tap-hold
 * engine answers to each event: what the ports of this engine, in Java and in
 * the shared core, replay event for event.
 *
 * FEATURES & RATIONALE:
 * 1. The shared vectors say what is right; the random sequences find where a
 *    port differs in a corner no vector names. Their seed is fixed: a red is
 *    the same again.
 * 2. The sequences are those of hands: a key goes up only after it went down,
 *    and the time runs forward, across every threshold.
 * ==============================================================================
 */

import { createOneShotResult, createTapHoldEngine, TAP_HOLD_DATA } from '../../../src/web/index.js';
import { usPlan, usText } from './fixture.js';

// =====================================
// ======= 1/ What is drawn from =======
// =====================================

const SEED = 20261227;
const LONGEST = 24;
const MAGIC = '★';
/** What the layer of the test maps, and the keys that are nothing else. */
const LAYER_KEYS = ['KeyA', 'KeyJ', 'alt_gr'];
const PLAIN_KEYS = [...LAYER_KEYS, 'KeyQ', 'Comma', 'Period', 'ArrowRight', 'MetaRight', 'space'];
const TAPS = [
	'enter',
	'tab',
	'backspace',
	'escape',
	'delete',
	'space',
	'caps_lock',
	'one_shot_shift',
	'none'
];
const ACTIONS = ['copy', 'alt_tab_monitor'];
const PAUSES = [0, 5, 20, 45, 49, 50, 60, 90, 150, 199, 200, 201, 210, 320, 501, 600, 2100];

// ==============================
// ======= 2/ The answers =======
// ==============================

/** Numbers from 0 to 1 that are the same at each run (mulberry32). */
function numbers(seed) {
	let state = seed;
	return () => {
		state = (state + 0x6d2b79f5) | 0;
		let t = Math.imul(state ^ (state >>> 15), 1 | state);
		t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
		return ((t ^ (t >>> 14)) >>> 0) / 2 ** 32;
	};
}

/** One event, written as every replay writes its own. */
function written({ type, key, action, text, layer, active, edge, until }) {
	if (type === 'layer') return `layer ${layer} ${active}`;
	if (type === 'layer_key') return `layer_key ${layer} ${key} ${edge}`;
	if (type === 'one_shot_shift') return `${type} ${until === Infinity ? 'none' : until}`;
	return type === 'mask' ? type : `${type} ${key ?? action ?? text}`;
}

/**
 * What the browser engine answers to each event, the time before it included.
 * @param {{bindings: object, lone: number, timeout: number, events: any[][]}} one A case.
 * @returns {string[][]} One list for each event, then what letting go of everything gives.
 */
function answered({ bindings, lone, timeout, events }) {
	const engine = createTapHoldEngine({
		defaults: TAP_HOLD_DATA,
		bindings,
		loneTapMaxMs: lone,
		oneShotTimeoutMs: timeout,
		keyText: usText,
		planText: usPlan,
		oneShotResult: createOneShotResult(TAP_HOLD_DATA, MAGIC),
		layerMaps: (_, key) => LAYER_KEYS.includes(key)
	});
	const answers = events.map(([type, key, at]) =>
		[...engine.tick(at), ...engine.process({ type, key, at })].map(written)
	);
	return [...answers, engine.releaseAll().map(written)];
}

// ================================
// ======= 3/ The sequences =======
// ================================

/** A binding of one key. */
function binding(pick) {
	const one = { threshold_ms: pick([100, 200, 300]) };
	const tap = pick([undefined, pick(TAPS), pick(TAPS), pick(ACTIONS)]);
	if (tap) one.tap = tap;
	const hold = pick(['none', 'modifier', 'modifier', 'layer']);
	if (hold === 'layer') one.hold_layer = 'nav';
	if (hold === 'modifier')
		one.hold = pick([pick(TAP_HOLD_DATA.hold_picker.modifiers), 'ctrl+shift']);
	return one;
}

/** The sequence of one pair of hands. */
function sequence(random) {
	const pick = (list) => list[Math.floor(random() * list.length)];
	const ids = TAP_HOLD_DATA.catalog.map(({ id }) => id);
	const bindings = {};
	const count = 1 + Math.floor(random() * 4);
	for (let i = 0; i < count; i++) bindings[pick(ids)] = binding(pick);
	const keys = [...Object.keys(bindings), pick(PLAIN_KEYS), pick(PLAIN_KEYS), pick(ids)];
	const down = new Set();
	const events = [];
	let at = 0;
	for (let i = 0; i < LONGEST; i++) {
		at += pick(PAUSES);
		const key = pick(keys);
		const type = !down.has(key) ? 'down' : pick(['up', 'up', 'up', 'repeat']);
		if (type === 'down') down.add(key);
		if (type === 'up') down.delete(key);
		events.push([type, key, at]);
	}
	return { bindings, lone: pick([0, 500]), timeout: pick([0, 2000]), events };
}

/**
 * The random sequences, always the same ones.
 * @param {number} count How many.
 * @returns {{id: string, bindings: object, lone: number, timeout: number, events: any[][]}[]}
 */
export function randomSequences(count) {
	const random = numbers(SEED);
	return Array.from({ length: count }, (_, i) => ({ id: `random ${i}`, ...sequence(random) }));
}

/**
 * The cases with their answers, one line of JSON each.
 * @param {object[]} cases
 * @returns {string}
 */
export const answeredLines = (cases) =>
	cases.map((one) => `${JSON.stringify({ ...one, answers: answered(one) })}\n`).join('');
