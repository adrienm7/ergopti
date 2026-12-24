// tools/test/svelte-site/lib/site-keyboard-options.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Keyboard — Drawing Options
 * DESCRIPTION:
 * What siteKeyboard.js makes of a drawing's store without any request: its layer
 * states and choices, the layer it keeps when the layout changes, and its keyviz
 * options. Every option object is compared whole: a field too many fails as well.
 * ==============================================================================
 */

import assert from 'node:assert/strict';

import { getGeometry } from '@ergopti/keyviz';
import { get } from 'svelte/store';

import { run, test } from '../support/site-lib-loader.mjs';
import {
	stores,
	site,
	text,
	dead,
	STANDARD,
	PLUS,
	TAP_HOLD,
	HOTSTRINGS,
	MODELS,
	ALONE,
	LABELS,
	NAV,
	options,
	KEYCAP,
	REMAP,
	FUNCTION_KEYS
} from '../support/site-keyboard-options-fixture.mjs';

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

await run('site keyboard drawing options');
