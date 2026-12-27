/**
 * ==============================================================================
 * MODULE: Tap-Hold Cases For Java
 * DESCRIPTION:
 * Writes the sequences of keys the Java tap-hold engine must answer as the browser
 * engine does, event for event: every shared decision vector with the strokes it
 * expects, then random sequences over random bindings. TapHoldTest.java replays them.
 *
 * FEATURES & RATIONALE:
 * 1. The shared vectors say what is right; the random sequences find where a port
 *    differs in a corner no vector names. Their seed is fixed: a red is the same again.
 * 2. The sequences are those of hands: a key goes up only after it went down, and the
 *    time runs forward, across every threshold.
 * ==============================================================================
 */

import fs from 'node:fs';
import repoPaths from '#paths';

const packaged = (...parts) => repoPaths.abs('tap_hold.package', ...parts);
const { TAP_HOLD_DATA, createOneShotResult, createTapHoldEngine } = await import(
	packaged('src', 'web', 'index.js')
);
const { usPlan, usText } = await import(packaged('tests', 'web', 'unit', 'fixture.js'));

const SEED = 20261227;
const SEQUENCES = 4000;
const LONGEST = 24;
const MAGIC = '★';
/** What the layer of the test has, and the keys that are nothing else. */
const LAYER_KEYS = ['KeyA', 'KeyJ', 'alt_gr'];
const PLAIN_KEYS = [...LAYER_KEYS, 'KeyQ', 'Comma', 'Period', 'ArrowRight', 'MetaRight'];
const TAPS = [
	'enter',
	'tab',
	'backspace',
	'escape',
	'delete',
	'space',
	'caps_lock',
	'one_shot_shift'
];
const ACTIONS = ['none', 'copy', 'alt_tab_monitor'];
const PAUSES = [0, 5, 20, 45, 60, 90, 150, 210, 320, 600, 2100];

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

/** One event as Event.toString() of Java writes it. */
function written({ type, key, action, text, layer, active, edge, until }) {
	if (type === 'layer') return `layer ${layer} ${active}`;
	if (type === 'layer_key') return `layer_key ${layer} ${key} ${edge}`;
	if (type === 'one_shot_shift') return `${type} ${until === Infinity ? 'none' : until}`;
	return type === 'mask' ? type : `${type} ${key ?? action ?? text}`;
}

/** What the browser engine answers to each event, the time that passes before it included. */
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

/** A binding of one key, or none. */
function binding(pick) {
	const one = { threshold_ms: pick([100, 200, 300]) };
	const tap = pick([undefined, pick(TAPS), pick(TAPS), pick(ACTIONS)]);
	if (tap) one.tap = tap;
	const hold = pick(['none', 'modifier', 'modifier', 'layer']);
	const { modifiers } = TAP_HOLD_DATA.hold_picker;
	if (hold === 'layer') one.hold_layer = 'nav';
	if (hold === 'modifier') one.hold = pick([pick(modifiers), 'ctrl+shift']);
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

/** The vectors of the tap dances and of the home row, which the computers replay too. */
export function machineVectors(folder) {
	const files = {
		'tap-dance.json': packaged('tests', 'common', 'unit', 'tap_dance', 'vectors.json'),
		'home-row.json': repoPaths.abs('ergoptia.shared', 'tests', 'corpus', 'home_row', 'vectors.json')
	};
	for (const [name, file] of Object.entries(files)) fs.copyFileSync(file, `${folder}/${name}`);
}

/** Every case, one line of JSON each. */
export function tapHoldCases(file) {
	const corpus = packaged('tests', 'common', 'unit', 'tap_hold', 'decision_vectors.json');
	const shared = JSON.parse(fs.readFileSync(corpus, 'utf8')).vectors.map((vector) => ({
		id: vector.id,
		bindings: vector.bindings,
		lone: vector.lone_tap_max_ms ?? 0,
		timeout: TAP_HOLD_DATA.timings.one_shot_timeout_ms,
		events: vector.events,
		strokes: (vector.divergences?.linux ?? vector.expected).strokes
	}));
	const random = numbers(SEED);
	const played = Array.from({ length: SEQUENCES }, (_, i) => ({
		id: `random ${i}`,
		...sequence(random)
	}));
	const all = [...shared, ...played].map((one) => ({ ...one, answers: answered(one) }));
	fs.writeFileSync(file, `${all.map((one) => JSON.stringify(one)).join('\n')}\n`);
	return all.length;
}
