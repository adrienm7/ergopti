// apps/site/src/web/lib/keyboard/siteKeyboard.js

/**
 * ==============================================================================
 * MODULE: Site Keyboard Customization
 * DESCRIPTION:
 * The site's own choices for the keyboards it draws with @ergopti/keyviz: which
 * .keylayout each layout and version reads, Ergopti's ErgoDox arrangement,
 * the tap-hold keys of the plus variant and the navigation layer read from their data, the
 * frequency colours, the character names of the magnifier, and the words of the
 * drawings, read from the shared locale catalogue. Everything a key shows comes from
 * a .keylayout or from data files: this module names keys by code and legend
 * id only, which the site keyboard typed-characters gate holds it to.
 *
 * FEATURES & RATIONALE:
 * 1. One store shape per drawing (stores_infos.js: plus, type, layer, color,
 *    controls), turned into keyviz options by keyboardOptions, so the controls
 *    and the drawings agree on what each value means.
 * 2. Ergopti's ErgoDox arrangement moves keys by code: each ErgoDox position
 *    shows the outputs of the key of the ISO layout named here.
 * 3. The navigation layer comes from the drivers' preset
 *    (_shared/layouts/data/layers.recommended.toml) and its labels from the
 *    French locale, fetched only when that layer is shown.
 * 4. Explicit lifecycle: a drawing registers its controller under its id and
 *    unregisters it when it goes; a duplicate registration throws.
 * 5. One layer state for the board and the controls: a store's layer value is
 *    a keyviz layer state (storeLayerState, storeLayer), so a click on a
 *    modifier or a dead key and the layer select change the same value.
 * 6. The look of Ergopti's first site (maintainer, 2026-12-20): keyviz's
 *    classic look, its palette held at 7:1; the accessibility menu's high
 *    contrast gives keyviz's contrast look (keyboardLook).
 * 7. The board is the site's own (siteGeometry.js), an Apple one, so the plus
 *    variant shows on it what the macOS driver does.
 * ==============================================================================
 */

import { asset } from '$app/paths';
import { get } from 'svelte/store';
import {
	deadKeyText,
	getGeometry,
	layerStateId,
	legend,
	parseKeylayout,
	parseLayerStateId
} from '@ergopti/keyviz';
import characterFrequencies from '#lib/keyboard/data/characterFrequencies.json';
import repoPaths from '#manifest/paths.json';
import { publicRoot as manifestPublicRoot } from '#lib/publicRoot.js';
import * as stores_infos from '#lib/stores_infos.js';
import productsManifest from '#manifest/products.json';
import { SITE_GEOMETRY } from '#lib/keyboard/siteGeometry.js';
import { tapHoldKeys } from '#lib/keyboard/tapHoldLegends.js';
import {
	HOTSTRING_OVERLAYS,
	extensionBindings,
	hotstringOverlayKeys
} from '#lib/keyboard/hotstringOverlays.js';

// ============================
// ======= 1/ Constants =======
// ============================

// Public URLs come from the public map of manifest/paths.json (#lib/publicRoot.js).
const publicRoot = (id) => manifestPublicRoot(repoPaths, id);

// The registry's public copy and its catalogue: file, version and key code
// convention of every layout (the registry's index.json).
const REGISTRY_URL = publicRoot('layouts.registry');
/** The archived macOS layouts, by Ergopti version: frozen files. */
const ARCHIVED = Object.freeze({
	2.1: 'Ergopti_v2.1.3.keylayout',
	'2.0': 'Ergopti_v2.0.2.keylayout',
	1.1: 'Ergopti_v1.1.3.keylayout'
});
// The archived files number their keys as the registry's Ergopti does.
const ARCHIVED_CONVENTION = 'iso';
/** The registry id of Ergopti, whose current version the selector's first entry draws. */
const ERGOPTI_ID = 'ergopti';

// The drivers' shared data sits beside the shared web UI the Lab serves.
const SHARED_DATA = publicRoot('lab.ui').replace(/\/ui$/, '');
const NAV_LAYER_URL = `${SHARED_DATA}/layouts/data/layers.recommended.toml`;
// The drivers' tap-hold defaults, which the plus variant's tap-hold keys show.
const TAP_HOLD_URL = `${SHARED_DATA}/tap_hold/data/defaults.toml`;
// The drawings speak the site's language: French.
const LOCALE_URL = `${SHARED_DATA}/core/i18n/data/locales/fr.json`;
// The Unicode names table of the layout editor, which the magnifier reads.
const UNICODE_NAMES_URL = `${SHARED_DATA}/ui/layout_editor/unicode_names.js`;
// The OS table each drawing of the navigation layer completes the shared one
// with, by store type: on an Apple board the number row gives F1 to F12, on
// Windows and Linux it repeats the next action.
const NAV_PLATFORMS = Object.freeze({ [SITE_GEOMETRY]: 'macos', ergodox: 'windows' });

/** The drawn geometry of each store type: the site's board and Ergopti's ErgoDox. */
const GEOMETRIES = Object.freeze({
	[SITE_GEOMETRY]: getGeometry(SITE_GEOMETRY),
	ergodox: getGeometry('ergodox')
});
/** The geometries a drawing without the site's controls lets the reader choose from. */
export const GEOMETRY_CHOICES = Object.freeze(Object.keys(GEOMETRIES));

/** The look of the drawings: the first site's, or keyviz's contrast look under high contrast. */
const LOOK = Object.freeze({ default: 'classic', highContrast: 'contrast' });

/**
 * The keyviz look of the site's drawings for a page root: the classic look,
 * its palette held at 7:1, unless the accessibility menu set high contrast
 * (data-a11y-contrast), which gives keyviz's contrast look.
 * @param {Element} root - The document's root element.
 * @returns {string} A keyviz look.
 */
export function keyboardLook(root) {
	return root.dataset.a11yContrast === 'high' ? LOOK.highContrast : LOOK.default;
}

/**
 * Ergopti's ErgoDox arrangement: each ErgoDox position (geometry key id) shows
 * the key of the ISO layout with this code; null leaves the position empty.
 */
const ERGODOX_REMAP = Object.freeze({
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
	// The c of the layout's AltGr layer gets a key of its own.
	R_B3: Object.freeze({ code: 'KeyO', layer: 'option' }),
	R_I0: null,
	R_I1: null,
	R_I2: null
});

/** Functional keys of Ergopti's ErgoDox arrangement, by position. */
const ERGODOX_KEYS = Object.freeze({
	Tab: Object.freeze({ legend: 'copy' }),
	CapsLock: Object.freeze({ legend: 'paste' }),
	ShiftLeft: Object.freeze({ legend: 'cut' }),
	L_B0: Object.freeze({ legend: 'alt_tab' }),
	L_T0: Object.freeze({ legend: 'control' }),
	L_T1: Object.freeze({ legend: 'alt' }),
	L_T2: Object.freeze({ legend: 'delete' }),
	L_T3: Object.freeze({ legend: 'enter' }),
	L_T4: Object.freeze({ legend: 'space' }),
	L_T5: Object.freeze({ legend: 'backspace' }),
	R_T0: Object.freeze({ legend: 'control' }),
	R_T1: Object.freeze({ legend: 'escape' }),
	R_T2: Object.freeze({ legend: 'meta' }),
	R_T3: Object.freeze({ legend: 'tab' }),
	R_T4: Object.freeze({ legend: 'alt_graph' }),
	R_T5: Object.freeze({ legend: 'shift' })
});

/**
 * The store layer values that predate the layer state, to the keyviz layer
 * they name; any other value is a keyviz layer state id (layerStateId).
 */
const STORE_LAYERS = Object.freeze({
	Visuel: 'all',
	Primary: 'base',
	Shift: 'shift',
	AltGr: 'option',
	ShiftAltGr: 'shift_option',
	Ctrl: 'command',
	Layer: 'layer'
});
const STORE_VALUES = Object.freeze(
	Object.fromEntries(Object.entries(STORE_LAYERS).map(([value, layer]) => [layer, value]))
);

/** The store layer value of the keycap view and of the navigation layer. */
export const KEYCAP_LAYER = 'Visuel';
export const NAV_LAYER = 'Layer';
/** The plus variant's hotstring layers (hotstringOverlays.js), whose store values are their ids. */
export const HOTSTRING_LAYERS = Object.freeze(Object.keys(HOTSTRING_OVERLAYS));
export const DEAD_LAYER_PREFIX = 'dead:';
const HEAT_STEPS = 10;
/**
 * The data-colors value of each store colour: finger hues, the frequency heat
 * map, one pink hue for Ergopti's home row, or none.
 */
const COLORS = Object.freeze({ yes: 'fingers', freq: 'freq', ergopti: 'ergopti', no: 'none' });
// The frequency legend names the two ends of the scale.
const HEAT_ENDS = Object.freeze({ low: 0, high: HEAT_STEPS - 1 });

/**
 * The keyviz layer state a store layer value names.
 * @param {string} value - A store layer value.
 * @returns {{layer: string, deadKey: string|null}}
 */
export function storeLayerState(value) {
	const state = parseLayerStateId(value);
	return { ...state, layer: STORE_LAYERS[state.layer] ?? state.layer };
}

/**
 * The store layer value of a keyviz layer state.
 * @param {{layer: string, deadKey: string|null}} state
 * @returns {string}
 */
export function storeLayer(state) {
	const value = STORE_VALUES[state.layer] ?? state.layer;
	if (state.deadKey === null) return value;
	return layerStateId(state);
}

/**
 * The model a drawing shows: the plus variant when its store asks for it and
 * the layout has one, the standard layout otherwise.
 * @param {{standard: object, plus: object|null}} models - From loadLayoutModels.
 * @param {{plus: string}} config - The drawing's store.
 * @returns {object} A layout model.
 */
export function shownModel(models, config) {
	return config.plus === 'yes' && models.plus ? models.plus : models.standard;
}

/**
 * The layer a drawing keeps when what it shows changes (another layout or
 * version, the plus variant on or off): its own, or the keycap view when that
 * layer opens a dead key the newly shown model does not have, or is the
 * navigation layer of a plus variant no longer shown.
 * @param {object} model - The model the drawing will show.
 * @param {boolean} plus - Whether it will show the plus variant.
 * @param {string} layer - The store's layer value.
 * @returns {string} A store layer value valid for that model.
 */
export function keptLayer(model, plus, layer) {
	const { deadKey } = storeLayerState(layer);
	if (deadKey !== null && !Object.hasOwn(model.deadKeys, deadKey)) return KEYCAP_LAYER;
	if (!plus && (layer === NAV_LAYER || HOTSTRING_LAYERS.includes(layer))) return KEYCAP_LAYER;
	return layer;
}

/**
 * Publishes the layout models of a new layout or version. Every drawing first
 * leaves a layer the new layout cannot show, so no subscriber (a drawing, its
 * layer select) ever reads a store naming a dead key its model lacks.
 * @param {{name: string, standard: object, plus: object|null}} models - From loadLayoutModels.
 */
export function setLayoutModels(models) {
	for (const store of Object.values(stores_infos)) {
		const config = typeof store?.subscribe === 'function' ? get(store) : null;
		if (!config || typeof config !== 'object' || !Object.hasOwn(config, 'emplacement')) continue;
		const plus = config.plus === 'yes' && models.plus !== null;
		const layer = keptLayer(shownModel(models, config), plus, config.layer);
		if (layer !== config.layer) store.update((value) => ({ ...value, layer }));
	}
	stores_infos.layoutModels.set(models);
}

// ==============================
// ======= 2/ Layout data =======
// ==============================

const modelCache = new Map();
let registryPromise = null;
let localePromise = null;
let namesPromise = null;
let tapHoldPromise = null;
const hotstringCache = new Map();

/** The site's locale catalogue, fetched once. */
export function loadKeyboardLocale() {
	localePromise ??= fetch(asset(LOCALE_URL)).then(async (response) => {
		if (!response.ok) throw new Error(`The keyboard locale: HTTP ${response.status}`);
		return fillProductNames(await response.json());
	});
	return localePromise;
}

/**
 * A catalogue with its `{@name}` product placeholders filled from
 * manifest/products.json, so a rename there reaches the keyboard texts.
 */
function fillProductNames(catalogue) {
	const names = {};
	for (const [placeholder, ref] of Object.entries(productsManifest.text_placeholders)) {
		if (placeholder === '_comment') continue;
		const [product, field] = ref.split('.');
		const value = productsManifest.products[product]?.current?.[field];
		if (typeof value !== 'string') throw new Error(`products.json: ${ref} is not a name`);
		names[placeholder] = value;
	}
	const out = {};
	for (const [key, value] of Object.entries(catalogue))
		out[key] =
			typeof value === 'string'
				? value.replace(/\{@([a-z][a-z0-9_]*)\}/g, (whole, name) => {
						if (!Object.hasOwn(names, name))
							throw new Error(`Unknown product placeholder ${whole}`);
						return names[name];
					})
				: value;
	return out;
}

/** One catalogue entry, refusing a missing key. */
function text(locale, key) {
	const value = locale[key];
	if (typeof value !== 'string') throw new Error(`The locale has no ${key}`);
	return value;
}

/** The catalogue entries under a prefix, by the rest of their key. */
function family(locale, prefix) {
	return Object.fromEntries(
		Object.keys(locale)
			.filter((key) => key.startsWith(prefix))
			.map((key) => [key.slice(prefix.length), locale[key]])
	);
}

/**
 * The words of the drawings (keyviz labels), from the locale catalogue.
 * @param {object} locale - From loadKeyboardLocale.
 * @returns {object} keyviz labels, plus the frequency legend's words.
 */
export function keyboardLabels(locale) {
	const word = (key) => text(locale, `keyviz.${key}`);
	return Object.freeze({
		layers: family(locale, 'keyviz.layer.'),
		legends: family(locale, 'keyviz.legend.'),
		hands: family(locale, 'keyviz.hand.'),
		fingers: family(locale, 'keyviz.finger.'),
		finger: word('finger_label'),
		deadKey: word('dead_key'),
		deadKeyOpen: word('dead_key_open'),
		deadKeyClosed: word('dead_key_closed'),
		empty: word('empty'),
		key: word('key'),
		tap: word('tap'),
		hold: word('hold'),
		keyboard: word('keyboard'),
		instructions: word('instructions'),
		tableView: word('table_view'),
		tableCaption: word('table_caption'),
		tableDeadCaption: word('table_dead_caption'),
		terminator: word('terminator'),
		allLayers: word('all_layers'),
		deadKeyChoice: word('dead_key_choice'),
		layerSelector: word('layer_selector'),
		geometrySelector: word('geometry_selector'),
		exportSvg: word('export_svg'),
		exportPng: word('export_png'),
		legendTitle: word('legend_title'),
		legendToggle: word('legend_toggle'),
		legendSlots: word('legend_slots'),
		legendDead: word('legend_dead'),
		legendEmpty: word('legend_empty'),
		legendSpace: word('legend_space'),
		fingersTitle: word('fingers_title'),
		deadPanel: word('dead_panel'),
		deadPanelClose: word('dead_panel_close'),
		layerShown: word('layer_shown'),
		frequencyTitle: word('frequency_title'),
		frequencyLow: word('frequency_low'),
		frequencyHigh: word('frequency_high')
	});
}

/**
 * The Unicode name of a character, from the layout editor's names table,
 * loaded on the first question.
 * @param {string} char - One character.
 * @returns {Promise<string|null>}
 */
export function characterName(char) {
	namesPromise ??= new Promise((resolve, reject) => {
		const script = document.createElement('script');
		script.src = asset(UNICODE_NAMES_URL);
		script.onload = () => resolve(window.UnicodeNames);
		script.onerror = () => reject(new Error('The Unicode names did not load'));
		document.head.append(script);
	}).then((names) => names.ensure().then(() => names));
	return namesPromise.then((names) => names.nameOf(char.codePointAt(0)));
}

/** Fetches and parses one .keylayout, once per URL. */
function loadModel(path, convention) {
	if (!modelCache.has(path))
		modelCache.set(
			path,
			fetch(asset(path)).then(async (response) => {
				if (!response.ok) throw new Error(`${path}: HTTP ${response.status}`);
				return parseKeylayout(await response.text(), { convention });
			})
		);
	return modelCache.get(path);
}

/** The registry catalogue's entries by id, fetched once. */
function loadRegistry() {
	registryPromise ??= fetch(asset(`${REGISTRY_URL}/index.json`)).then(async (response) => {
		if (!response.ok) throw new Error(`The layout registry: HTTP ${response.status}`);
		const index = await response.json();
		return new Map(index.layouts.map((entry) => [entry.id, entry]));
	});
	return registryPromise;
}

/** The plus variant's tap-hold keys by geometry (tapHoldLegends.js), fetched once. */
function loadTapHold() {
	tapHoldPromise ??= fetch(asset(TAP_HOLD_URL)).then(async (response) => {
		if (!response.ok) throw new Error(`The tap-hold defaults: HTTP ${response.status}`);
		return tapHoldKeys(await response.text());
	});
	return tapHoldPromise;
}

/**
 * The plus variant's hotstring overlays (hotstringOverlays.js): the hotstring
 * files the extension of a registry entry binds, read once per extension.
 * @param {object} entry - The registry entry whose folder holds the extension.
 * @param {object} model - The plus layout model the keys are found in.
 */
function loadHotstringOverlays(entry, model) {
	const folder = `${REGISTRY_URL}/${entry.file.split('/').slice(0, -1).join('/')}`;
	const read = (path) =>
		fetch(asset(`${folder}/${path}`)).then(async (response) => {
			if (!response.ok) throw new Error(`The layout extension's ${path}: HTTP ${response.status}`);
			return response.text();
		});
	if (!hotstringCache.has(folder))
		hotstringCache.set(
			folder,
			read('manifest.toml').then(async (manifest) => {
				const bindings = extensionBindings(manifest);
				const texts = await Promise.all(bindings.map((id) => read(`hotstrings/${id}.toml`)));
				return hotstringOverlayKeys(
					model,
					Object.fromEntries(bindings.map((id, index) => [id, texts[index]]))
				);
			})
		);
	return hotstringCache.get(folder);
}

/** The model of a registry entry. */
function registryModel(entry) {
	return loadModel(`${REGISTRY_URL}/${entry.file}`, entry.keycode_convention);
}

/**
 * The models of a drawn layout: standard, and its plus variant when it has one
 * (the registry variant of the same geometry) with its tap-hold keys and hotstring overlays.
 * @param {string} version - An Ergopti version of versionsList.
 * @param {string} layout - A layoutsList id, a registry id.
 * @returns {Promise<{name: string, standard: object, plus: object|null, tapHold: object|null,
 *   hotstrings: object|null}>}
 * @throws {Error} On a layout or version without a source.
 */
export async function loadLayoutModels(version, layout) {
	const registry = await loadRegistry();
	const entry = registry.get(layout);
	if (!entry) throw new Error(`No registry layout ${layout}`);
	if (layout !== ERGOPTI_ID)
		return {
			name: entry.name,
			standard: await registryModel(entry),
			plus: null,
			tapHold: null,
			hotstrings: null
		};
	if (Object.hasOwn(ARCHIVED, version)) {
		const path = `${publicRoot('layouts.macos_archive')}/${ARCHIVED[version]}`;
		return {
			name: `Ergopti v${version}`,
			standard: await loadModel(path, ARCHIVED_CONVENTION),
			plus: null,
			tapHold: null,
			hotstrings: null
		};
	}
	if (!entry.version.startsWith(`${version}.`))
		throw new Error(`Ergopti ${version} is neither archived nor the registry's ${entry.version}`);
	const plusId = entry.variants.find((id) => registry.get(id)?.geometry === entry.geometry);
	const [standard, plus, tapHold] = await Promise.all([
		registryModel(entry),
		plusId ? registryModel(registry.get(plusId)) : Promise.resolve(null),
		plusId ? loadTapHold() : Promise.resolve(null)
	]);
	const hotstrings = plus ? await loadHotstringOverlays(entry, plus) : null;
	return { name: `Ergopti v${version}`, standard, plus, tapHold, hotstrings };
}

/**
 * The dead keys a layer select offers: those the layout's layers reach
 * directly, each with its label.
 * @param {object} model - A layout model.
 * @param {object} labels - From keyboardLabels.
 * @returns {Array<[string, string]>} [label, store value] pairs.
 */
export function deadKeyChoices(model, labels) {
	const states = new Map();
	for (const cells of Object.values(model.keys))
		for (const cell of Object.values(cells))
			if (cell.kind === 'dead' && !states.has(cell.state))
				states.set(cell.state, deadKeyText(cell.terminator));
	return [...states].map(([state, legend]) => [
		`${labels.deadKeyChoice} ${legend}`,
		DEAD_LAYER_PREFIX + state
	]);
}

/** The label of a store layer value the list does not name (a latched combination). */
function stateLabel(model, value, labels) {
	const { layer, deadKey } = storeLayerState(value);
	const words = labels.layers[layer] ?? layer;
	if (deadKey === null) return words;
	if (!Object.hasOwn(model.deadKeys, deadKey))
		throw new Error(`The layer ${value} opens a dead key the shown layout does not have`);
	return `${labels.deadKeyChoice} ${deadKeyText(model.deadKeys[deadKey].terminator)} + ${words}`;
}

/**
 * The layer select's text choices, then its dead keys, then the current value
 * when a click latched a combination the list does not name.
 * @param {object} model - The shown layout model.
 * @param {boolean} plus - Whether the plus variant (its navigation layer) shows.
 * @param {object} labels - From keyboardLabels.
 * @param {string} [current] - The store's layer value.
 * @returns {Array<[string, string]>} [label, store value] pairs.
 */
export function layerChoices(model, plus, labels, current) {
	const choices = [
		[labels.layers.keycap, KEYCAP_LAYER],
		[labels.layers.base, 'Primary'],
		[labels.layers.shift, 'Shift'],
		[labels.layers.option, 'AltGr'],
		[labels.layers.shift_option, 'ShiftAltGr'],
		[labels.layers.command, 'Ctrl'],
		...deadKeyChoices(model, labels)
	];
	if (plus) {
		choices.push([labels.layers.layer, NAV_LAYER]);
		for (const id of HOTSTRING_LAYERS) choices.push([labels.layers[id], id]);
	}
	if (current !== undefined && !choices.some(([, value]) => value === current))
		choices.push([stateLabel(model, current, labels), current]);
	return choices;
}

const navCache = new Map();

/** The keyviz legend of each modifier a keystroke of the preset names. */
const KEYSTROKE_LEGENDS = Object.freeze({ meta: 'command' });

/**
 * A keystroke of the preset as a key prints it: a key that types a character
 * shows what the drawn layout types there with Command, any other its name.
 */
function keystrokeLabel(keystroke, locale, model) {
	const parts = keystroke.split('+');
	const code = parts.pop();
	const modifiers = parts.map((id) => {
		if (!Object.hasOwn(KEYSTROKE_LEGENDS, id))
			throw new Error(`The site cannot name the modifier ${id} of the keystroke ${keystroke}`);
		return legend(KEYSTROKE_LEGENDS[id], family(locale, 'keyviz.legend.'));
	});
	const key = model.keys[code]?.command?.text ?? code;
	return {
		symbol: [...modifiers.map((modifier) => modifier.symbol), key].join(' '),
		name: [...modifiers.map((modifier) => modifier.name), key].join(' + ')
	};
}

/** The label parts of a navigation action: its leading symbols and its words. */
function navLabel(value, locale, model) {
	const [kind, argument] = value.split(':');
	if (kind === 'keystroke') return keystrokeLabel(argument, locale, model);
	if (kind === 'repeat_count') return { symbol: `×${argument}`, name: `Répéter ${argument} fois` };
	// An action of the shortcut catalogue keeps its catalogue label (layer_actions.toml `catalogue`).
	const text = locale[`layer_actions.${value}`] ?? locale[`sg_actions.${value}`];
	if (typeof text !== 'string') throw new Error(`No French label for the layer action ${value}`);
	const tokens = text.split(' ');
	const words = tokens.findIndex((token) => /\p{L}{2}/u.test(token));
	const symbols = tokens.slice(0, words === -1 ? tokens.length : words).join(' ');
	return { symbol: symbols || text, name: text };
}

/** Reads the [layers.nav.*] tables of the preset (line-oriented TOML). */
export function readNavLayer(toml, platform) {
	const tables = {};
	let current = null;
	for (const raw of toml.split('\n')) {
		const line = raw.trim();
		if (line === '' || line.startsWith('#')) continue;
		const header = /^\[layers\.nav\.(\w+)\]$/.exec(line);
		if (header) {
			current = header[1];
			tables[current] = {};
			continue;
		}
		if (line.startsWith('[')) {
			current = null;
			continue;
		}
		const pair = /^"(\w+)"\s*=\s*"([^"]*)"$/.exec(line);
		if (current && pair) tables[current][pair[1]] = pair[2];
	}
	if (!tables.all) throw new Error('The navigation preset has no [layers.nav.all] table');
	return { ...tables.all, ...(tables[platform] ?? {}) };
}

/**
 * The navigation overlay of a drawing: labels by code, worked out once per type.
 * @param {string} type - A store type, a GEOMETRIES key.
 * @param {object} model - The plus variant's layout model.
 * @returns {Promise<{name: string, keys: object}>}
 */
export function loadNavOverlay(type, model) {
	if (!Object.hasOwn(NAV_PLATFORMS, type)) throw new Error(`Unknown keyboard type ${type}`);
	if (!navCache.has(type))
		navCache.set(
			type,
			Promise.all([
				fetch(asset(NAV_LAYER_URL)).then((response) => response.text()),
				loadKeyboardLocale()
			]).then(([toml, locale]) => {
				const keys = {};
				for (const [code, value] of Object.entries(readNavLayer(toml, NAV_PLATFORMS[type])))
					keys[code] = navLabel(value, locale, model);
				return Object.freeze({
					name: text(locale, 'keyviz.layer.layer'),
					keys: Object.freeze(keys)
				});
			})
		);
	return navCache.get(type);
}

// =====================================
// ======= 3/ Store to keyviz ==========
// =====================================

/** The heat class of a key from the frequency of what it types alone. */
function heatClass(model, code) {
	const cell = model.keys[code]?.base;
	if (!cell || cell.kind !== 'text' || !(cell.text in characterFrequencies)) return null;
	const values = Object.values(characterFrequencies);
	const max = Math.max(...values);
	const min = Math.min(...values);
	const normalized = (characterFrequencies[cell.text] - min) / (max - min);
	// A logarithmic scale keeps rare characters apart from absent ones.
	const scaled = Math.log(1 + 40 * normalized) / Math.log(41);
	return `site-heat-${Math.min(HEAT_STEPS - 1, Math.floor(scaled * HEAT_STEPS))}`;
}

/** Adds classes to a key option without dropping its other fields. */
function addClass(keys, id, className) {
	keys[id] = { ...(keys[id] ?? {}), classes: [...(keys[id]?.classes ?? []), className] };
}

/**
 * The frequency scale's legend: one swatch per heat step, its ends named.
 * @param {object} labels - From keyboardLabels.
 * @returns {{title: string, items: Array<{classes: string[], label: string}>}}
 */
function frequencyLegend(labels) {
	const items = Array.from({ length: HEAT_STEPS }, (unused, step) => ({
		classes: [`site-heat-${step}`],
		label:
			step === HEAT_ENDS.low
				? labels.frequencyLow
				: step === HEAT_ENDS.high
					? labels.frequencyHigh
					: ''
	}));
	return { title: labels.frequencyTitle, items };
}

/**
 * The keyviz configuration of one drawing.
 * @param {{name: string, standard: object, plus: object|null, tapHold: object|null,
 *   hotstrings: object|null}} models - From loadLayoutModels.
 * @param {{plus: string, type: string, layer: string, color: string}} config - Its store;
 *   color is a COLORS key.
 * @param {object|null} nav - The navigation overlay, when loaded.
 * @param {object} labels - From keyboardLabels.
 * @param {{hands?: string[], only?: string[]}} [extra] - A page's own restriction.
 * @returns {{model: object, geometry: object, options: object, colors: string,
 *   layerState: object, overlays: object, colorLegend: 'fingers'|object|null}}
 * @throws {Error} On an unknown type or layer.
 */
export function keyboardOptions(models, config, nav, labels, extra = {}) {
	const type = config.type;
	if (!Object.hasOwn(GEOMETRIES, type)) throw new Error(`Unknown keyboard type ${type}`);
	if (!Object.hasOwn(COLORS, config.color))
		throw new Error(`Unknown keyboard colour ${config.color}`);
	const plus = config.plus === 'yes';
	const model = plus && models.plus ? models.plus : models.standard;
	const geometry = GEOMETRIES[type];
	const keys = {};
	const options = { name: models.name, labels, keys, ...extra };
	if (type === 'ergodox') {
		options.remap = ERGODOX_REMAP;
		Object.assign(keys, ERGODOX_KEYS);
	}
	if (plus && models.tapHold) Object.assign(keys, models.tapHold[type]);
	// The half-height arrows of an Apple board do nothing here and are too small
	// to aim at (WCAG 2.5.5): they are drawn, not offered as buttons.
	for (const key of geometry.keys) if (key.h < 1) keys[key.id] = { figure: true };
	// The plus variant offers its navigation layer (the page loads its labels)
	// and its hotstring layers, named by the locale's layer words.
	const overlays = {};
	if (plus) {
		overlays.layer = nav;
		if (models.hotstrings)
			for (const id of HOTSTRING_LAYERS)
				overlays[id] = { name: labels.layers[id], keys: models.hotstrings[id] };
	}

	const layerState = storeLayerState(config.layer);
	const { layer, deadKey } = layerState;
	if (deadKey !== null && !Object.hasOwn(model.deadKeys, deadKey))
		throw new Error(`The layout has no dead key ${deadKey}`);
	if (deadKey !== null) {
		options.deadKey = deadKey;
		if (layer === 'all') {
			options.slots = ['base', 'shift'];
			// As the keycap view prints them: a letter and its capital show the capital.
			options.keycap = true;
		} else options.single = layer;
	} else if (layer === 'all') {
		options.slots = ['base', 'shift'];
		options.keycap = true;
		if (type === SITE_GEOMETRY) keys.Space = { caption: plus ? `${models.name}+` : models.name };
	} else if (layer === 'layer') {
		if (!nav) throw new Error('The navigation layer is shown before its data loaded');
		options.overlay = nav;
	} else if (HOTSTRING_LAYERS.includes(layer)) {
		if (!overlays[layer]) throw new Error(`The ${layer} layer is shown without its hotstrings`);
		options.overlay = overlays[layer];
	} else if (layer === 'base' || Object.hasOwn(model.combinations, layer)) options.single = layer;
	else throw new Error(`Unknown keyboard layer ${config.layer}`);

	if (config.color === 'freq')
		for (const key of geometry.keys) {
			const heat = key.code ? heatClass(model, key.code) : null;
			if (heat) addClass(keys, key.id, heat);
		}
	const colorLegend =
		config.color === 'yes' ? 'fingers' : config.color === 'freq' ? frequencyLegend(labels) : null;
	return {
		model,
		geometry,
		options,
		colors: COLORS[config.color],
		layerState,
		overlays,
		colorLegend
	};
}

/**
 * The keyviz configuration of an illustration: a few keys of the site's
 * board printing what a page gives them, for a layout no .keylayout of the
 * site holds (the AZERTY home row the presentation compares Ergopti's with).
 * @param {{name: string, keys: Object<string,string>, labels: object}} illustration -
 *   keys: geometry key id → the text the key shows.
 * @returns {{model: object, geometry: object, options: object}}
 * @throws {Error} On no key, a key the board lacks or an empty text.
 */
export function illustrationOptions({ name, keys, labels }) {
	const geometry = GEOMETRIES[SITE_GEOMETRY];
	const ids = Object.keys(keys);
	if (ids.length === 0) throw new Error(`The illustration ${name} has no key`);
	const known = new Set(geometry.keys.map((key) => key.id));
	const cells = {};
	for (const id of ids) {
		if (!known.has(id)) throw new Error(`The illustration ${name} names the unknown key ${id}`);
		if (typeof keys[id] !== 'string' || keys[id] === '')
			throw new Error(`The illustration ${name} gives ${id} no text`);
		cells[id] = { base: { kind: 'text', text: keys[id] } };
	}
	const model = {
		name,
		convention: 'iso',
		layers: [{ id: 'base', index: 0, modifiers: [] }],
		combinations: { base: 'base' },
		keys: cells,
		deadKeys: {},
		unmappedCodes: []
	};
	return { model, geometry, options: { name, labels, single: 'base', only: ids } };
}

// ===============================
// ======= 4/ Registry ===========
// ===============================

const controllers = new Map();

/** Records a drawing's controller under its id. */
export function registerKeyboard(id, controller) {
	if (controllers.has(id)) throw new Error(`Keyboard ${id} is already registered`);
	controllers.set(id, controller);
}

/** Forgets a drawing's controller. */
export function unregisterKeyboard(id) {
	if (!controllers.delete(id)) throw new Error(`Keyboard ${id} is not registered`);
}

/**
 * Lights the keys of a text one after another, as if typed.
 * @param {string} id - The drawing's id.
 * @param {string} text - The characters.
 * @param {number} speed - Milliseconds per character.
 */
export function typeText(id, text, speed) {
	const controller = controllers.get(id);
	if (!controller) throw new Error(`Keyboard ${id} is not mounted`);
	const root = controller.element;
	for (const element of root.querySelectorAll('.site-typed'))
		element.classList.remove('site-typed');
	const chars = Array.from(text);
	chars.forEach((char, index) => {
		setTimeout(() => {
			const key = controller
				.view()
				.keys.find((candidate) =>
					candidate.legends.some(
						(entry) =>
							entry.kind === 'text' && (entry.value === char || entry.value === char.toUpperCase())
					)
				);
			if (key) root.querySelector(`[data-key-id="${key.id}"]`)?.classList.add('site-typed');
		}, index * speed);
	});
}
