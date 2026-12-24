// tools/test/test-mutation-site-keyboard-options.mjs

/**
 * ==============================================================================
 * MODULE: Site Keyboard — Drawing Options
 * DESCRIPTION:
 * What siteKeyboard.js makes of a drawing's store without any request: its
 * keyviz options, its layer states and choices, the layer it keeps when the
 * layout changes, and the registry the typing animation reads.
 *
 * FEATURES & RATIONALE:
 * 1. The models, the stores and the character frequencies are written here, so
 *    each heat step is worked out by hand and each store has one reason to be
 *    left alone.
 * 2. Every option object is compared whole: a field too many fails as well.
 * 3. The typing animation runs on timers the test fires itself.
 * ==============================================================================
 */

import assert from 'node:assert/strict';

import { getGeometry } from '@ergopti/keyviz';
import { get, writable } from 'svelte/store';

import { load, mockImport, run, test } from './support/site-lib-loader.mjs';

/** The exports of the stores module: drawings, and values that are none. */
const stores = {
	nothing: null,
	missing: undefined,
	list: ['x'],
	word: 'x',
	empty: writable(null),
	unset: writable(undefined),
	callable: writable(Object.assign(() => {}, { emplacement: 'x', plus: 'no', layer: 'Layer' })),
	foreign: writable({ plus: 'no', layer: 'Layer' }),
	standard: writable({}),
	plus: writable({}),
	layoutModels: writable()
};
globalThis.__stores = stores;

const SITE = 'keyboard/siteKeyboard.js';
mockImport(SITE, '$app/paths', 'export const asset = (file) => file;');
mockImport(
	SITE,
	'#lib/stores_infos.js',
	`export const { ${Object.keys(stores).join(', ')} } = globalThis.__stores;`
);
mockImport(
	SITE,
	'#lib/keyboard/data/characterFrequencies.json',
	`export default ${JSON.stringify({ a: 24, b: 9, c: 5, d: 4, '\t': 24 })};`
);

const site = await load(SITE);

const text = (value) => ({ kind: 'text', text: value });
const dead = (state, terminator) => ({ kind: 'dead', state, terminator });
const deadKey = (state, terminator) => ({ state, terminator, keys: {} });

const STANDARD = {
	combinations: { shift: 'shift', option: 'option' },
	keys: {
		Digit1: { base: text('a') },
		KeyA: { base: text('a'), shift: text('A') },
		KeyB: { base: text('b') },
		KeyC: { base: text('c') },
		KeyD: { base: text('d') },
		KeyE: { base: text('z') },
		KeyF: { shift: text('a') },
		KeyG: { base: dead('circ', '^') },
		KeyH: { base: { kind: 'control', text: '\t' } }
	},
	deadKeys: { circ: deadKey('circ', '\u0302'), std: deadKey('std', '~') }
};
const PLUS = {
	combinations: { shift: 'shift' },
	keys: { KeyA: { base: text('d') }, KeyB: { base: text('a') } },
	deadKeys: { circ: deadKey('circ', '^') }
};
const TAP_HOLD = {
	apple_iso: { KeyA: { tap: 'cut', classes: ['own'] }, Space: { tap: 'tab' } },
	ergodox: { L_T0: { tap: 'cut' } }
};
const HOTSTRINGS = {
	comma: { KeyA: { symbol: 'ka', name: 'ka' } },
	suffixes_a: { KeyB: { symbol: 'able', name: 'able' } }
};
const MODELS = {
	name: 'Ergopti v2.2',
	standard: STANDARD,
	plus: PLUS,
	tapHold: TAP_HOLD,
	hotstrings: HOTSTRINGS
};
const ALONE = { name: 'Bépo', standard: STANDARD, plus: null, tapHold: null, hotstrings: null };
const LABELS = {
	layers: {
		keycap: 'Touches',
		base: 'Normale',
		shift: 'Maj',
		option: 'AltGr',
		shift_option: 'Maj AltGr',
		command: 'Raccourcis',
		layer: 'Navigation',
		comma: 'Virgule',
		suffixes_a: 'Suffixes',
		caps: 'Verr'
	},
	deadKeyChoice: 'Touche morte',
	frequencyTitle: 'Fréquence',
	frequencyLow: 'rare',
	frequencyHigh: 'fréquent'
};
const NAV = { name: 'Navigation', keys: {} };

/** A store's value: the board of the site, one flat colour, the keycap view. */
const config = (changes = {}) => ({
	plus: 'no',
	type: 'apple_iso',
	layer: 'Visuel',
	color: 'no',
	...changes
});
const options = (changes, models = MODELS, nav = null, extra) =>
	site.keyboardOptions(models, config(changes), nav, LABELS, extra);

// ===============================
// ======= 1/ Layer states =======
// ===============================

test('the published names of the layers and boards', () => {
	assert.equal(site.KEYCAP_LAYER, 'Visuel');
	assert.equal(site.NAV_LAYER, 'Layer');
	assert.equal(site.DEAD_LAYER_PREFIX, 'dead:');
	assert.deepEqual(site.HOTSTRING_LAYERS, ['comma', 'suffixes_a']);
	assert.deepEqual(site.GEOMETRY_CHOICES, ['apple_iso', 'ergodox']);
});

test('the look follows the high contrast setting of the page', () => {
	const look = (dataset) => site.keyboardLook({ dataset });
	assert.equal(look({ a11yContrast: 'high' }), 'contrast');
	assert.equal(look({ a11yContrast: 'normal' }), 'classic');
	assert.equal(look({}), 'classic');
});

test('a store value and a layer state name each other', () => {
	const pairs = {
		Visuel: 'all',
		Primary: 'base',
		Shift: 'shift',
		AltGr: 'option',
		ShiftAltGr: 'shift_option',
		Ctrl: 'command',
		Layer: 'layer',
		comma: 'comma',
		caps: 'caps'
	};
	for (const [value, layer] of Object.entries(pairs)) {
		assert.deepEqual(site.storeLayerState(value), { layer, deadKey: null });
		assert.equal(site.storeLayer({ layer, deadKey: null }), value);
	}
	const latched = { 'dead:circ': 'all', 'dead:circ+shift': 'shift', 'dead:circ+caps': 'caps' };
	for (const [value, layer] of Object.entries(latched)) {
		assert.deepEqual(site.storeLayerState(value), { layer, deadKey: 'circ' });
		assert.equal(site.storeLayer({ layer, deadKey: 'circ' }), value);
	}
});

test('the plus model shows only when it is asked for and exists', () => {
	assert.equal(site.shownModel(MODELS, { plus: 'yes' }), PLUS);
	assert.equal(site.shownModel(MODELS, { plus: 'no' }), STANDARD);
	assert.equal(site.shownModel(ALONE, { plus: 'yes' }), STANDARD);
});

test('a drawing keeps a layer the new model can show, else the keycap view', () => {
	const kept = [
		[STANDARD, false, 'Shift', 'Shift'],
		[STANDARD, false, 'dead:std', 'dead:std'],
		[PLUS, true, 'dead:std', 'Visuel'],
		[PLUS, true, 'dead:std+shift', 'Visuel'],
		[PLUS, true, 'Layer', 'Layer'],
		[PLUS, true, 'comma', 'comma'],
		[PLUS, true, 'AltGr', 'AltGr'],
		[STANDARD, false, 'Layer', 'Visuel'],
		[STANDARD, false, 'comma', 'Visuel'],
		[STANDARD, false, 'suffixes_a', 'Visuel']
	];
	for (const [model, plus, layer, expected] of kept)
		assert.equal(site.keptLayer(model, plus, layer), expected, `${layer}, plus ${plus}`);
});

test('new models reach the drawings after each left a layer it cannot show', () => {
	const before = Object.fromEntries(
		['empty', 'unset', 'callable', 'foreign'].map((id) => [id, get(stores[id])])
	);
	/** Publishes models from given layers, and reads what each drawing became. */
	const publish = (models, standardLayer, plusLayer) => {
		stores.standard.set({ emplacement: 'one', plus: 'no', layer: standardLayer, color: 'yes' });
		stores.plus.set({ emplacement: 'two', plus: 'yes', layer: plusLayer });
		const given = [get(stores.standard), get(stores.plus)];
		const seen = [];
		const stop = stores.layoutModels.subscribe((value) =>
			seen.push([value, get(stores.standard).layer, get(stores.plus).layer])
		);
		site.setLayoutModels(models);
		stop();
		return { given, last: seen.at(-1), count: seen.length };
	};
	const first = publish(MODELS, 'Layer', 'Layer');
	assert.equal(first.count, 2);
	assert.deepEqual(first.last, [MODELS, 'Visuel', 'Layer']);
	assert.deepEqual(get(stores.standard), {
		emplacement: 'one',
		plus: 'no',
		layer: 'Visuel',
		color: 'yes'
	});
	// A layer that stays leaves the store's value untouched, not a copy of it.
	assert.equal(get(stores.plus), first.given[1]);
	// Without a plus variant, the drawing that asks for it loses its layer too.
	assert.deepEqual(publish(ALONE, 'dead:std', 'Layer').last, [ALONE, 'dead:std', 'Visuel']);
	// Each drawing is judged on the model it shows: only the standard one has std.
	assert.deepEqual(publish(MODELS, 'dead:std', 'dead:std').last, [MODELS, 'dead:std', 'Visuel']);
	for (const [id, value] of Object.entries(before)) assert.equal(get(stores[id]), value, id);
});

// ================================
// ======= 2/ Layer choices =======
// ================================

const BASE_CHOICES = [
	['Touches', 'Visuel'],
	['Normale', 'Primary'],
	['Maj', 'Shift'],
	['AltGr', 'AltGr'],
	['Maj AltGr', 'ShiftAltGr'],
	['Raccourcis', 'Ctrl']
];
const PLUS_CHOICES = [
	['Navigation', 'Layer'],
	['Virgule', 'comma'],
	['Suffixes', 'suffixes_a']
];

test('the dead keys are listed once each, in the order the keys reach them', () => {
	const model = {
		keys: {
			KeyA: { base: text('a'), shift: dead('two', '\u0308') },
			KeyB: { base: dead('one', '^'), option: dead('two', '~') }
		}
	};
	assert.deepEqual(site.deadKeyChoices(model, LABELS), [
		['Touche morte \u00A8', 'dead:two'],
		['Touche morte ^', 'dead:one']
	]);
});

test('the layer select lists the layers, the dead keys, then the plus layers', () => {
	const circ = ['Touche morte ^', 'dead:circ'];
	assert.deepEqual(site.layerChoices(STANDARD, false, LABELS), [...BASE_CHOICES, circ]);
	assert.deepEqual(site.layerChoices(STANDARD, false, LABELS, 'dead:circ'), [
		...BASE_CHOICES,
		circ
	]);
	assert.deepEqual(site.layerChoices(PLUS, true, LABELS, 'comma'), [
		...BASE_CHOICES,
		...PLUS_CHOICES
	]);
});

test('a latched combination the list lacks is added last, in words', () => {
	const added = {
		caps: 'Verr',
		keymap_7: 'keymap_7',
		'dead:circ+shift': 'Touche morte ^ + Maj',
		'dead:std+keymap_7': 'Touche morte ~ + keymap_7'
	};
	for (const [value, label] of Object.entries(added))
		assert.deepEqual(site.layerChoices(STANDARD, false, LABELS, value).slice(7), [[label, value]]);
	assert.throws(() => site.layerChoices(PLUS, true, LABELS, 'dead:std'), {
		message: 'The layer dead:std opens a dead key the shown layout does not have'
	});
});

// ==================================
// ======= 3/ Drawing options =======
// ==================================

const KEYCAP = { slots: ['base', 'shift'], keycap: true };

/** Ergopti's ErgoDox: the ISO key each position shows, then its function keys. */
const REMAP = {
	KeyZ: 'IntlBackslash',
	KeyX: 'KeyZ',
	KeyC: 'KeyX',
	KeyV: 'KeyC',
	KeyB: 'KeyG',
	KeyG: 'KeyV',
	KeyH: 'KeyN',
	KeyN: 'KeyH',
	BracketLeft: 'Backslash',
	Quote: 'BracketLeft',
	ShiftRight: 'BracketRight',
	L_B3: 'Equal',
	L_B4: 'KeyB',
	R_B4: 'Quote',
	R_B3: { code: 'KeyO', layer: 'option' },
	R_I0: null,
	R_I1: null,
	R_I2: null
};
const FUNCTION_KEYS = Object.fromEntries(
	Object.entries({
		Tab: 'copy',
		CapsLock: 'paste',
		ShiftLeft: 'cut',
		L_B0: 'alt_tab',
		L_T0: 'control',
		L_T1: 'alt',
		L_T2: 'delete',
		L_T3: 'enter',
		L_T4: 'space',
		L_T5: 'backspace',
		R_T0: 'control',
		R_T1: 'escape',
		R_T2: 'meta',
		R_T3: 'tab',
		R_T4: 'alt_graph',
		R_T5: 'shift'
	}).map(([id, legend]) => [id, { legend }])
);

test('the keycap view names the layout on the space bar', () => {
	assert.deepEqual(options({}), {
		model: STANDARD,
		geometry: getGeometry('apple_iso'),
		options: {
			name: 'Ergopti v2.2',
			labels: LABELS,
			keys: { Space: { caption: 'Ergopti v2.2' } },
			...KEYCAP
		},
		colors: 'none',
		layerState: { layer: 'all', deadKey: null },
		overlays: {},
		colorLegend: null
	});
});

test('the plus variant adds its tap-hold keys and offers its own layers', () => {
	assert.deepEqual(options({ plus: 'yes' }, MODELS, NAV), {
		model: PLUS,
		geometry: getGeometry('apple_iso'),
		options: {
			name: 'Ergopti v2.2',
			labels: LABELS,
			keys: { KeyA: TAP_HOLD.apple_iso.KeyA, Space: { caption: 'Ergopti v2.2+' } },
			...KEYCAP
		},
		colors: 'none',
		layerState: { layer: 'all', deadKey: null },
		overlays: {
			layer: NAV,
			comma: { name: 'Virgule', keys: HOTSTRINGS.comma },
			suffixes_a: { name: 'Suffixes', keys: HOTSTRINGS.suffixes_a }
		},
		colorLegend: null
	});
});

test('a layout without a plus variant draws its standard one, its plus layers unloaded', () => {
	const drawn = options({ plus: 'yes', layer: 'Primary' }, ALONE);
	assert.equal(drawn.model, STANDARD);
	assert.deepEqual(drawn.overlays, { layer: null });
	assert.deepEqual(drawn.options, { name: 'Bépo', labels: LABELS, keys: {}, single: 'base' });
});

test('the ErgoDox has Ergopti’s arrangement, and no name on a space bar', () => {
	const standard = options({ type: 'ergodox' });
	assert.equal(standard.geometry, getGeometry('ergodox'));
	assert.deepEqual(standard.options, {
		name: 'Ergopti v2.2',
		labels: LABELS,
		keys: FUNCTION_KEYS,
		remap: REMAP,
		...KEYCAP
	});
	// The tap-hold keys of the plus variant take their positions over.
	assert.deepEqual(options({ type: 'ergodox', plus: 'yes' }).options.keys, {
		...FUNCTION_KEYS,
		L_T0: { tap: 'cut' }
	});
});

test('a page restricts a drawing to some hands or keys', () => {
	const extra = { hands: ['left'], only: ['KeyA'] };
	assert.deepEqual(options({ layer: 'Shift' }, MODELS, null, extra).options, {
		name: 'Ergopti v2.2',
		labels: LABELS,
		keys: {},
		single: 'shift',
		...extra
	});
});

test('a dead key shows its keycaps, or the one layer latched with it', () => {
	const rest = { name: 'Ergopti v2.2', labels: LABELS, keys: {}, deadKey: 'circ' };
	const all = options({ layer: 'dead:circ' });
	assert.deepEqual(all.options, { ...rest, ...KEYCAP });
	assert.deepEqual(all.layerState, { layer: 'all', deadKey: 'circ' });
	assert.deepEqual(options({ layer: 'dead:circ+shift' }).options, { ...rest, single: 'shift' });
	assert.throws(() => options({ layer: 'dead:std', plus: 'yes' }), {
		message: 'The layout has no dead key std'
	});
});

test('the navigation and hotstring layers show their overlay, once loaded', () => {
	const rest = { name: 'Ergopti v2.2', labels: LABELS, keys: TAP_HOLD.apple_iso };
	assert.deepEqual(options({ plus: 'yes', layer: 'Layer' }, MODELS, NAV).options, {
		...rest,
		overlay: NAV
	});
	assert.deepEqual(options({ plus: 'yes', layer: 'suffixes_a' }).options, {
		...rest,
		overlay: { name: 'Suffixes', keys: HOTSTRINGS.suffixes_a }
	});
	assert.throws(() => options({ plus: 'yes', layer: 'Layer' }), {
		message: 'The navigation layer is shown before its data loaded'
	});
	assert.throws(() => options({ layer: 'comma' }), {
		message: 'The comma layer is shown without its hotstrings'
	});
	assert.throws(() => options({ plus: 'yes', layer: 'comma' }, ALONE), {
		message: 'The comma layer is shown without its hotstrings'
	});
});

test('a single layer is the base or a combination of the shown model', () => {
	assert.equal(options({ layer: 'Primary' }).options.single, 'base');
	assert.equal(options({ layer: 'AltGr' }).options.single, 'option');
	assert.throws(() => options({ layer: 'AltGr', plus: 'yes' }), {
		message: 'Unknown keyboard layer AltGr'
	});
});

test('an unknown board or colour is refused', () => {
	assert.throws(() => options({ type: 'corne' }), { message: 'Unknown keyboard type corne' });
	assert.throws(() => options({ color: 'fingers' }), {
		message: 'Unknown keyboard colour fingers'
	});
});

// ===================================
// ======= 4/ Colours ================
// ===================================

test('each colour has its value, and the fingers their own legend', () => {
	const legends = { yes: ['fingers', 'fingers'], ergopti: ['ergopti', null], no: ['none', null] };
	for (const [color, [colors, colorLegend]] of Object.entries(legends)) {
		const drawn = options({ color, layer: 'Primary' });
		assert.equal(drawn.colors, colors);
		assert.equal(drawn.colorLegend, colorLegend);
		assert.deepEqual(drawn.options.keys, {});
	}
});

const heat = (step) => ({ classes: [`site-heat-${step}`] });

test('the frequencies heat the keys that type a counted character alone', () => {
	const drawn = options({ color: 'freq', layer: 'Primary' });
	assert.equal(drawn.colors, 'freq');
	// Over 4 to 24: 24 is the whole scale, 9 a quarter, 5 a twentieth, 4 nothing;
	// ln(1 + 40 x) / ln 41 gives 1, 0.65, 0.30 and 0.
	assert.deepEqual(drawn.options.keys, {
		Digit1: heat(9),
		KeyA: heat(9),
		KeyB: heat(6),
		KeyC: heat(2),
		KeyD: heat(0)
	});
	assert.deepEqual(drawn.colorLegend, {
		title: 'Fréquence',
		items: [
			{ classes: ['site-heat-0'], label: 'rare' },
			...[1, 2, 3, 4, 5, 6, 7, 8].map((step) => ({ ...heat(step), label: '' })),
			{ classes: ['site-heat-9'], label: 'fréquent' }
		]
	});
});

test('the heat joins what a key already shows', () => {
	const { keys } = options({ color: 'freq', layer: 'Primary', plus: 'yes' }).options;
	assert.deepEqual(keys, {
		KeyA: { tap: 'cut', classes: ['own', 'site-heat-0'] },
		KeyB: heat(9),
		Space: { tap: 'tab' }
	});
	assert.deepEqual(TAP_HOLD.apple_iso.KeyA.classes, ['own']);
});

test('the heat of the ErgoDox leaves its function keys alone', () => {
	const digits = { ...ALONE, standard: { ...STANDARD, keys: { Digit1: { base: text('a') } } } };
	assert.deepEqual(
		options({ color: 'freq', layer: 'Primary', type: 'ergodox' }, digits).options.keys,
		{ ...FUNCTION_KEYS, Digit1: heat(9) }
	);
});

// ===================================
// ======= 5/ Typing animation =======
// ===================================

test('a drawing registers once and can only be forgotten once', () => {
	const again = { message: 'Keyboard twice is already registered' };
	const unknown = { message: 'Keyboard twice is not registered' };
	assert.throws(() => site.unregisterKeyboard('twice'), unknown);
	site.registerKeyboard('twice', {});
	assert.throws(() => site.registerKeyboard('twice', {}), again);
	site.unregisterKeyboard('twice');
	assert.throws(() => site.unregisterKeyboard('twice'), unknown);
	site.registerKeyboard('twice', {});
	assert.throws(() => site.registerKeyboard('twice', {}), again);
});

/** One key's element, whose class list is a set. */
function keyElement(...classes) {
	const held = new Set(classes);
	return {
		held,
		classList: { add: (name) => held.add(name), remove: (name) => held.delete(name) }
	};
}

test('a text lights its keys one after another, after the last one went out', () => {
	const legend = (value, kind = 'text') => ({ kind, value });
	const keys = [
		{ id: 'dead', legends: [legend('a', 'dead')] },
		{ id: 'one', legends: [legend('b'), legend('a')] },
		{ id: 'two', legends: [legend('A')] },
		{ id: 'capital', legends: [legend('E')] },
		{ id: 'wide', legends: [legend('\u{1F600}')] },
		{ id: 'hidden', legends: [legend('h')] }
	];
	const elements = Object.fromEntries(
		['dead', 'one', 'two', 'capital', 'wide'].map((id) => [id, keyElement('key')])
	);
	elements.two = keyElement('key', 'site-typed');
	const root = {
		querySelectorAll: (selector) => {
			assert.equal(selector, '.site-typed');
			return Object.values(elements).filter(({ held }) => held.has('site-typed'));
		},
		querySelector: (selector) => {
			const [, id] = /^\[data-key-id="(\w+)"\]$/.exec(selector);
			return elements[id] ?? null;
		}
	};
	const lit = () => Object.keys(elements).filter((id) => elements[id].held.has('site-typed'));
	const timers = [];
	const realTimeout = globalThis.setTimeout;
	globalThis.setTimeout = (callback, delay) => timers.push({ callback, delay });
	try {
		site.registerKeyboard('typed', { element: root, view: () => ({ keys }) });
		site.typeText('typed', 'a\u{1F600}?he', 30);
		assert.throws(() => site.typeText('absent', 'a', 30), {
			message: 'Keyboard absent is not mounted'
		});
	} finally {
		globalThis.setTimeout = realTimeout;
	}
	assert.deepEqual(lit(), []);
	assert.ok(elements.two.held.has('key'));
	assert.deepEqual(
		timers.map(({ delay }) => delay),
		[0, 30, 60, 90, 120]
	);
	// An unknown character and a key the page does not draw light nothing.
	const steps = [
		['one'],
		['one', 'wide'],
		['one', 'wide'],
		['one', 'wide'],
		['one', 'capital', 'wide']
	];
	timers.forEach(({ callback }, index) => {
		callback();
		assert.deepEqual(lit(), steps[index]);
	});
	assert.ok(!elements.two.held.has('site-typed'));
});

await run('site keyboard drawing options');
