// src/site/lib/keyboard/siteKeyboard.js

/**
 * ==============================================================================
 * MODULE: Site Keyboard Customization
 * DESCRIPTION:
 * The site's own choices for the keyboards it draws with @ergopti/keyviz: which
 * .keylayout each layout and version reads, Ergopti's ErgoDox arrangement,
 * the tap-hold keys of the plus variant, the navigation layer read from its data, the
 * frequency colours, and the French words. Everything a key shows comes from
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
 * ==============================================================================
 */

import { asset } from '$app/paths';
import { deadKeyText, getGeometry, parseKeylayout } from '@ergopti/keyviz';
import characterFrequencies from '#lib/keyboard/data/characterFrequencies.json';
import repoPaths from '#manifest/paths.json';

// ============================
// ======= 1/ Constants =======
// ============================

// Public URLs are paths under the public tree: a manifest root minus the
// static root it is served from (manifest/paths.json public map).
const PUBLIC_ROOT = `${repoPaths.roots.site_static}/`;
/** A manifest root or anchor as a repository path, its {references} resolved. */
function manifestPath(id) {
	const value = repoPaths.roots[id] ?? repoPaths.anchors[id];
	if (value === undefined) throw new Error(`The manifest has no path ${id}`);
	return value.replace(/\{([\w.]+)\}/g, (all, name) => manifestPath(name));
}
/** The public URL of a manifest root or anchor. */
function publicRoot(id) {
	const root = manifestPath(id);
	if (!root.startsWith(PUBLIC_ROOT)) throw new Error(`The ${id} path is not public: ${root}`);
	return root.slice(PUBLIC_ROOT.length);
}

// The registry's public copy and its catalogue: file, version and key code
// convention of every layout (the registry's index.json).
const REGISTRY_URL = `${publicRoot('layouts')}/registry`;
/** The archived macOS layouts, by Ergopti version: frozen files. */
const ARCHIVED = Object.freeze({
	2.1: 'macos/0_old/Ergopti_v2.1.3.keylayout',
	'2.0': 'macos/0_old/Ergopti_v2.0.2.keylayout',
	1.1: 'macos/0_old/Ergopti_v1.1.3.keylayout'
});
// The archived files number their keys as the registry's Ergopti does.
const ARCHIVED_CONVENTION = 'iso';
/** The registry id of Ergopti, whose current version the selector's first entry draws. */
const ERGOPTI_ID = 'ergopti';

// The drivers' shared data sits beside the shared web UI the Lab serves.
const SHARED_DATA = publicRoot('lab.ui').replace(/\/ui$/, '');
const NAV_LAYER_URL = `${SHARED_DATA}/layouts/data/layers.recommended.toml`;
const LOCALE_URL = `${SHARED_DATA}/core/i18n/data/locales/fr.json`;
// The OS table the navigation drawing completes the shared one with: the
// number row repeats the next action on Windows and Linux.
const NAV_PLATFORM = 'windows';

/** The drawn geometry of each store type. */
const GEOMETRIES = Object.freeze({ iso: 'iso', ergodox: 'ergodox' });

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
 * The keys of the plus variant that tap one thing and hold another, by geometry: the
 * drivers' defaults (_shared/tap_hold/data/defaults.toml) as the site shows them.
 */
const PLUS_TAP_HOLD = Object.freeze({
	iso: Object.freeze({
		CapsLock: Object.freeze({ hold: 'control', tap: 'enter' }),
		ShiftLeft: Object.freeze({ hold: 'shift', tap: 'copy' }),
		ControlLeft: Object.freeze({ hold: 'control', tap: 'paste' }),
		ControlRight: Object.freeze({ hold: 'shift', tap: 'one_shot' }),
		AltLeft: Object.freeze({ hold: 'layer', tap: 'backspace' }),
		AltRight: Object.freeze({ hold: 'alt_graph', tap: 'tab' }),
		Tab: Object.freeze({ hold: 'alt', tap: 'alt_tab' })
	}),
	ergodox: Object.freeze({
		L_T0: Object.freeze({ hold: 'control', tap: 'paste' }),
		L_T1: Object.freeze({ hold: 'layer', tap: 'backspace' }),
		R_T0: Object.freeze({ hold: 'shift', tap: 'one_shot' }),
		R_T3: Object.freeze({ hold: 'alt', tap: 'alt_tab' }),
		R_T4: Object.freeze({ hold: 'alt_graph', tap: 'tab' })
	})
});

/** The key that holds the navigation layer, by geometry. */
const LAYER_KEY = Object.freeze({ iso: 'AltLeft', ergodox: 'L_T1' });

/** The modifier keys pressed while a layer shows, by geometry. */
const PRESSED = Object.freeze({
	iso: Object.freeze({
		shift: ['ShiftLeft', 'ShiftRight'],
		option: ['AltRight'],
		shift_option: ['ShiftLeft', 'ShiftRight', 'AltRight'],
		command: ['ControlLeft', 'ControlRight']
	}),
	ergodox: Object.freeze({
		shift: ['R_T5'],
		option: ['R_T4'],
		shift_option: ['R_T5', 'R_T4'],
		command: ['L_T0', 'R_T0']
	})
});

/** The store layer values that show one layer alone, to its combination. */
const SINGLE_LAYERS = Object.freeze({
	Primary: 'base',
	Shift: 'shift',
	AltGr: 'option',
	ShiftAltGr: 'shift_option',
	Ctrl: 'command'
});

/** The store layer value of the keycap view and of the navigation layer. */
export const KEYCAP_LAYER = 'Visuel';
export const NAV_LAYER = 'Layer';
export const DEAD_LAYER_PREFIX = 'dead:';
const HEAT_STEPS = 10;

/** The French words of the drawings. */
export const LABELS = Object.freeze({
	layers: Object.freeze({
		base: 'Primaire',
		shift: 'Shift',
		option: 'AltGr',
		shift_option: 'Shift + AltGr',
		caps: 'Verr. Maj.',
		caps_shift: 'Verr. Maj. + Shift',
		command: 'Ctrl'
	}),
	legends: Object.freeze({
		escape: 'Échap',
		tab: 'Tabulation',
		caps_lock: 'Verrouillage des majuscules',
		shift: 'Majuscule',
		control: 'Ctrl',
		alt: 'Alt',
		alt_graph: 'AltGr',
		meta: 'Windows',
		menu: 'Menu',
		space: 'Espace',
		enter: 'Entrée',
		backspace: 'Retour arrière',
		delete: 'Supprimer',
		layer: 'Couche de navigation',
		one_shot: 'Majuscule pour une touche',
		copy: 'Copier',
		paste: 'Coller',
		cut: 'Couper',
		alt_tab: 'Alt + Tab'
	}),
	hands: Object.freeze({ left: 'gauche', right: 'droite' }),
	fingers: Object.freeze({
		pinky: 'auriculaire',
		ring: 'annulaire',
		middle: 'majeur',
		index: 'index',
		thumb: 'pouce'
	}),
	finger: 'Doigt',
	deadKey: 'touche morte',
	deadKeyOpen: 'Ce que donne la touche morte {key}. Échap pour revenir.',
	deadKeyClosed: 'Retour à la disposition.',
	empty: 'vide',
	key: 'Touche',
	tap: 'appui',
	hold: 'maintien',
	keyboard: 'Clavier {name}',
	instructions:
		'Les flèches passent d’une touche à l’autre ; Entrée sur une touche morte montre ce qu’elle donne.',
	tableView: 'Voir le clavier sous forme de tableau',
	tableCaption: '{name} : ce que tape chaque touche',
	tableDeadCaption: '{name} : ce que donne chaque touche après la touche morte {key}'
});

// ==============================
// ======= 2/ Layout data =======
// ==============================

const modelCache = new Map();
let registryPromise = null;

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

/** The model of a registry entry. */
function registryModel(entry) {
	return loadModel(`${REGISTRY_URL}/${entry.file}`, entry.keycode_convention);
}

/**
 * The models of a drawn layout: standard, and its plus variant when it has one
 * (the registry variant of the same geometry).
 * @param {string} version - An Ergopti version of versionsList.
 * @param {string} layout - A layoutsList id, a registry id.
 * @returns {Promise<{name: string, standard: object, plus: object|null}>}
 * @throws {Error} On a layout or version without a source.
 */
export async function loadLayoutModels(version, layout) {
	const registry = await loadRegistry();
	const entry = registry.get(layout);
	if (!entry) throw new Error(`No registry layout ${layout}`);
	if (layout !== ERGOPTI_ID)
		return { name: entry.name, standard: await registryModel(entry), plus: null };
	if (Object.hasOwn(ARCHIVED, version)) {
		const path = `${publicRoot('ergopti')}/${ARCHIVED[version]}`;
		return {
			name: `Ergopti v${version}`,
			standard: await loadModel(path, ARCHIVED_CONVENTION),
			plus: null
		};
	}
	if (!entry.version.startsWith(`${version}.`))
		throw new Error(`Ergopti ${version} is neither archived nor the registry's ${entry.version}`);
	const plusId = entry.variants.find((id) => registry.get(id)?.geometry === entry.geometry);
	const [standard, plus] = await Promise.all([
		registryModel(entry),
		plusId ? registryModel(registry.get(plusId)) : Promise.resolve(null)
	]);
	return { name: `Ergopti v${version}`, standard, plus };
}

/**
 * The dead keys a layer select offers: those the layout's layers reach
 * directly, each with its label.
 * @param {object} model - A layout model.
 * @returns {Array<[string, string]>} [label, store value] pairs.
 */
export function deadKeyChoices(model) {
	const states = new Map();
	for (const cells of Object.values(model.keys))
		for (const cell of Object.values(cells))
			if (cell.kind === 'dead' && !states.has(cell.state))
				states.set(cell.state, deadKeyText(cell.terminator));
	return [...states].map(([state, legend]) => [
		`Touche morte ${legend}`,
		DEAD_LAYER_PREFIX + state
	]);
}

/** The layer select's text choices, then its dead keys. */
export function layerChoices(model, plus) {
	const choices = [
		['Visuel', KEYCAP_LAYER],
		['➀ Primaire', 'Primary'],
		['➁ Shift', 'Shift'],
		['➂ AltGr', 'AltGr'],
		['➃ Shift + AltGr', 'ShiftAltGr'],
		['Ctrl', 'Ctrl'],
		...deadKeyChoices(model)
	];
	if (plus) choices.push(['★ Navigation', NAV_LAYER]);
	return choices;
}

let navPromise = null;

/** The label parts of a navigation action: its leading symbols and its words. */
function navLabel(value, locale) {
	const [kind, argument] = value.split(':');
	if (kind === 'keystroke') return { symbol: argument, name: argument };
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

/** The navigation overlay: labels by code, fetched once. */
export function loadNavOverlay() {
	navPromise ??= Promise.all([
		fetch(asset(NAV_LAYER_URL)).then((response) => response.text()),
		fetch(asset(LOCALE_URL)).then((response) => response.json())
	]).then(([toml, locale]) => {
		const keys = {};
		for (const [code, value] of Object.entries(readNavLayer(toml, NAV_PLATFORM)))
			keys[code] = navLabel(value, locale);
		return Object.freeze({ name: 'Navigation', keys: Object.freeze(keys) });
	});
	return navPromise;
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
 * The keyviz configuration of one drawing.
 * @param {{name: string, standard: object, plus: object|null}} models - From loadLayoutModels.
 * @param {{plus: string, type: string, layer: string, color: string}} config - Its store.
 * @param {object|null} nav - The navigation overlay, when loaded.
 * @param {{hands?: string[]}} [extra] - A page's own restriction.
 * @returns {{model: object, geometry: object, options: object, colors: string}}
 * @throws {Error} On an unknown type or layer.
 */
export function keyboardOptions(models, config, nav, extra = {}) {
	const type = config.type;
	if (!Object.hasOwn(GEOMETRIES, type)) throw new Error(`Unknown keyboard type ${type}`);
	const plus = config.plus === 'yes';
	const model = plus && models.plus ? models.plus : models.standard;
	const geometry = getGeometry(GEOMETRIES[type]);
	const keys = {};
	const options = { name: models.name, labels: LABELS, keys, ...extra };
	if (type === 'ergodox') {
		options.remap = ERGODOX_REMAP;
		Object.assign(keys, ERGODOX_KEYS);
	}
	if (plus) Object.assign(keys, PLUS_TAP_HOLD[type]);

	const layer = config.layer;
	let pressed = [];
	if (layer === KEYCAP_LAYER) {
		options.slots = ['base', 'shift'];
		options.keycap = true;
		if (type === 'iso') keys.Space = { caption: plus ? `${models.name}+` : models.name };
	} else if (Object.hasOwn(SINGLE_LAYERS, layer)) {
		options.single = SINGLE_LAYERS[layer];
		pressed = PRESSED[type][options.single] ?? [];
	} else if (layer.startsWith(DEAD_LAYER_PREFIX)) {
		options.slots = ['base', 'shift'];
		options.deadKey = layer.slice(DEAD_LAYER_PREFIX.length);
	} else if (layer === NAV_LAYER) {
		if (!nav) throw new Error('The navigation layer is shown before its data loaded');
		options.overlay = nav;
		keys[LAYER_KEY[type]] = { legend: 'layer' };
		pressed = [LAYER_KEY[type]];
	} else throw new Error(`Unknown keyboard layer ${layer}`);
	for (const id of pressed) addClass(keys, id, 'keyviz-pressed');

	if (config.color === 'freq')
		for (const key of geometry.keys) {
			const heat = key.code ? heatClass(model, key.code) : null;
			if (heat) addClass(keys, key.id, heat);
		}
	if (!model.deadKeys[options.deadKey ?? ''] && options.deadKey)
		throw new Error(`The layout has no dead key ${options.deadKey}`);
	return { model, geometry, options, colors: config.color === 'yes' ? 'fingers' : 'none' };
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
