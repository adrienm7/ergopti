// packages/layout/generator/src/common/kbd-dll/source.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source <-> kbd Tables Model
 * DESCRIPTION:
 * Converts between the Ergopti layout source (packages/layout/format/schema/layout-source-format.md)
 * and the kbd tables model the Windows DLL builder reads (model.cjs):
 *   - toSource(model): a Windows layout (a KLC read by klc.cjs) as an editable
 *     source, one layer per character column, its dead keys and chains, its
 *     ligatures, Caps Lock attributes, virtual keys and key names;
 *   - fromSource(doc): a source as the tables a DLL holds, the Kana level
 *     included as the real KBDKANA column.
 * fromSource(toSource(m)) gives m back table for table, which is what the
 * fidelity test proves on the official bépo KLC.
 *
 * FEATURES & RATIONALE:
 * 1. Physical keys come from the shared registry (physical_keys.json, `ahk`
 *    scan codes), the only table that names a Windows scan code.
 * 2. A column is the selector Windows uses for it: Shift 1, Ctrl 2, AltGr 6
 *    (Ctrl+Alt, KLLF_ALTGR), Kana 8; Caps Lock is a key attribute (CAPLOK,
 *    SGCAPS, CAPLOKALTGR), never a layer, as in kbd.h.
 * 3. Fail fast: a model or a source this mapping cannot carry exactly is
 *    refused with a stable code instead of being approximated.
 * ==============================================================================
 */

'use strict';

const C = require('./constants.cjs');
const Model = require('./model.cjs');
const ShortcutKeys = require('./shortcut-keys.cjs');

// The modifier ids of a column's bits; AltGr (Ctrl+Alt) is the right Alt key.
const COLUMN_IDS = [
	[C.MOD_BITS.shift, 'shift'],
	[C.MOD_BITS.kana, 'kana']
];
const ALTGR = C.MOD_BITS.ctrl | C.MOD_BITS.alt;
const DEFAULT_KANA_KEY = 'AltRight';
// The private-use characters a dead key without a one-character identity gets.
const PRIVATE_DEAD_FIRST = 0xe000;
const PRIVATE_DEAD_LAST = 0xf8ff;

/** A stable refusal of this conversion. */
class SourceMappingError extends Error {
	constructor(code, path) {
		super(`${code}: ${path}`);
		this.name = 'SourceMappingError';
		this.code = code;
		this.path = path;
	}
}
const fail = (code, path) => {
	throw new SourceMappingError(code, path);
};

/** Physical key name <-> extended scan code (0x1nn for an E0 key), from the registry. */
function scanTable(physicalKeys) {
	if (!physicalKeys || typeof physicalKeys.keys !== 'object')
		throw new Error('pass the physical-key registry as physicalKeys');
	const { keys } = physicalKeys;
	const bySc = new Map();
	const byCode = new Map();
	for (const [code, key] of Object.entries(keys)) {
		if (key.kind !== 'key' || typeof key.ahk !== 'string') continue;
		const match = /^SC([0-9A-F]{3})$/.exec(key.ahk);
		if (!match) continue;
		const sc = parseInt(match[1], 16);
		bySc.set(sc, code);
		byCode.set(code, sc);
	}
	return { bySc, byCode };
}

// The keypad scan codes keep their navigation key; Num Lock types these
// virtual keys (VK_DECIMAL, VK_NUMPAD0-9), which carry the characters.
const NUM_LOCK_VK = new Map([
	[0x53, 0x6e],
	[0x52, 0x60],
	[0x4f, 0x61],
	[0x50, 0x62],
	[0x51, 0x63],
	[0x4b, 0x64],
	[0x4c, 0x65],
	[0x4d, 0x66],
	[0x47, 0x67],
	[0x48, 0x68],
	[0x49, 0x69]
]);
const keypad = (sc) => Boolean(C.DEFAULT_SCANCODES[sc] & C.SC_FLAGS.NUMPAD);

/** The virtual key of a scan code in the standard table (0: none), keypad keys under Num Lock. */
function defaultVk(sc) {
	if (keypad(sc) && NUM_LOCK_VK.has(sc)) return NUM_LOCK_VK.get(sc);
	const vk = C.DEFAULT_SCANCODES[sc] & 0xff;
	return vk === C.VK_FOLLOW_ROW ? 0 : vk;
}

/**
 * The virtual key a character key on a scan code takes unless the source names
 * one: the standard table's, or for a JIS key the one constants JIS_VKS gives
 * (Yen has none in the standard table, Muhenkan an unrelated one).
 */
const characterVk = (sc) =>
	Object.prototype.hasOwnProperty.call(C.JIS_VKS, sc) ? C.JIS_VKS[sc] : defaultVk(sc);

/** The modifier ids of a column bit mask, or null when Windows types no character there. */
function columnIds(mask, altgr) {
	const ids = [];
	let rest = mask;
	if (altgr && (mask & ALTGR) === ALTGR) {
		ids.push('alt_right');
		rest &= ~ALTGR;
	}
	if (rest & C.MOD_BITS.ctrl) {
		ids.push('control');
		rest &= ~C.MOD_BITS.ctrl;
	}
	for (const [bit, id] of COLUMN_IDS)
		if (rest & bit) {
			ids.push(id);
			rest &= ~bit;
		}
	return rest === 0 ? ids : null;
}

/** A layer id for a column's modifiers, readable and stable. */
function layerId(ids) {
	if (ids.length === 0) return 'base';
	const named = ids.map((id) => (id === 'alt_right' ? 'altgr' : id));
	return named.includes('shift')
		? ['shift', ...named.filter((n) => n !== 'shift')].join('_')
		: named.join('_');
}

const text = (units) => String.fromCharCode(...units);
const unitsOf = (string) => Array.from({ length: string.length }, (_, i) => string.charCodeAt(i));
const deadId = (unit) => `dead_${unit.toString(16).padStart(4, '0')}`;

// =================================
// ======= 1/ Model -> source ======
// =================================

/**
 * A Windows layout as an Ergopti layout source.
 * @param {object} model - A checked kbd tables model.
 * @param {{id: string, name?: string, physicalKeys: object}} options - physicalKeys: the
 *   physical-key registry (_shared/layouts/data/keycodes/physical_keys.json).
 * @returns {object} The source document (validate it with LayoutSource).
 */
function toSource(model, options) {
	Model.check(model);
	const altgr = model.flags.includes('altgr');
	const { bySc } = scanTable(options.physicalKeys);
	// Effective scan code -> virtual key, the layout's moves applied.
	const vkOfSc = new Map();
	for (const sc of C.DEFAULT_SCANCODES.keys()) vkOfSc.set(sc, defaultVk(sc));
	const movedVks = new Set();
	model.scancodes.forEach((move, index) => {
		if (movedVks.has(move.vk)) fail('source_scancode_shared', `scancodes[${index}]`);
		movedVks.add(move.vk);
		vkOfSc.set(move.sc, move.vk);
	});
	const scOfVk = new Map();
	for (const [sc, vk] of vkOfSc)
		if (!scOfVk.has(vk) || model.scancodes.some((m) => m.sc === sc)) scOfVk.set(vk, sc);
	const declared = new Set(model.dead_keys.map((dead) => dead.dead));
	const layers = model.columns.map((mask, column) => {
		const ids = columnIds(mask, altgr);
		if (ids === null) fail('source_column_unmapped', `columns[${column}]`);
		return { id: layerId(ids), required: ids, optional: [], keys: {} };
	});
	const keys = {};
	const unplacedNames = {};
	model.keys.forEach((key, index) => {
		const sc = scOfVk.get(key.vk);
		const code = sc === undefined ? undefined : bySc.get(sc);
		if (code === undefined) fail('source_key_unplaced', `keys[${index}]`);
		if (key.attributes & C.ATTRIBUTES.sgcaps) fail('source_sgcaps_unsupported', `keys[${index}]`);
		if (key.attributes & C.ATTRIBUTES.kanalok) fail('source_kanalok_unsupported', `keys[${index}]`);
		key.cells.forEach((cell, column) => {
			if (cell === null) return;
			const mapping = own(cell, 'char')
				? { text: text([cell.char]) }
				: own(cell, 'ligature')
					? { text: text(cell.ligature) }
					: { dead_key: deadId(cell.dead) };
			layers[column].keys[code] = mapping;
		});
		const entry = {};
		if (key.attributes & C.ATTRIBUTES.caplok) entry.caps_lock = 'shift';
		if (key.attributes & C.ATTRIBUTES.caplokaltgr) entry.caps_altgr = true;
		if (characterVk(sc) !== key.vk) entry.virtual_key = key.vk;
		if (Object.keys(entry).length) keys[code] = entry;
	});
	for (const [field, extended] of [
		['key_names', 0],
		['key_names_ext', 0x100]
	])
		model[field].forEach((named) => {
			const code = bySc.get(named.sc | extended);
			if (code !== undefined) keys[code] = Object.assign(keys[code] || {}, { name: named.name });
			else
				unplacedNames[`${extended ? 'e0' : 'sc'}_${named.sc.toString(16).padStart(2, '0')}`] =
					named.name;
		});
	const deadKeys = model.dead_keys.map((dead) => {
		const rules = [];
		for (const rule of dead.rules) {
			const result = rule.dead ? { next: deadId(rule.result) } : { text: text([rule.result]) };
			rules.push(Object.assign({ input: text([rule.base]) }, result));
			// A dead key pressed while this one is pending sends its own character.
			if (declared.has(rule.base) && rule.base !== dead.dead)
				rules.push(Object.assign({ input_dead_key: deadId(rule.base) }, result));
		}
		return Object.assign(
			{ id: deadId(dead.dead) },
			dead.name === undefined ? {} : { name: dead.name },
			{ terminator: text([dead.dead]), rules }
		);
	});
	const source = {
		format: 'ergopti-layout',
		version: 1,
		layout: { id: options.id, name: options.name || model.layout_text },
		physical: model.keyboard_type === 'jis' ? { base: 'iso', keyboard: 'jis' } : { base: 'iso' },
		layers
	};
	if (Object.keys(keys).length) source.keys = keys;
	if (deadKeys.length) source.dead_keys = deadKeys;
	const windows = {};
	if (model.flags.length) windows.flags = model.flags.slice();
	if (Object.keys(unplacedNames).length) windows.key_names = unplacedNames;
	if (Object.keys(windows).length) source.windows = windows;
	const texts = (entries) =>
		Object.fromEntries(entries.map((entry) => [entry.lang.toLowerCase(), entry.text]));
	source.exports = {
		windows: Object.assign(
			{
				locale: model.locale_name,
				layout_id: `0000${model.lcid.toLowerCase()}`,
				dll_name: model.dll_name
			},
			model.copyright ? { copyright: model.copyright } : {},
			model.company ? { company: model.company } : {},
			model.descriptions.length ? { descriptions: texts(model.descriptions) } : {},
			model.language_names.length ? { language_names: texts(model.language_names) } : {}
		)
	};
	return source;
}

// =================================
// ======= 2/ Source -> model ======
// =================================

/** The column mask of a layer selector, or null when Windows has no such column. */
function selectorMask(selector, altgr) {
	// Optional modifiers make no column of their own: the column is the same with
	// them held (Caps Lock, or Command, which Windows has no character level for).
	let mask = 0;
	for (const id of selector.required) {
		if (id === 'shift') mask |= C.MOD_BITS.shift;
		else if (id === 'control') mask |= C.MOD_BITS.ctrl;
		else if (id === 'kana') mask |= C.MOD_BITS.kana;
		// Option is AltGr on Windows, as the XKB and KLC converters read it.
		else if ((id === 'alt_right' || id === 'alt') && altgr) mask |= ALTGR;
		else return null;
	}
	return mask;
}

/**
 * A source as the tables of a Windows DLL. Layers whose selector has no
 * Windows column (Command, Caps Lock, a custom modifier) are listed in
 * `omitted`; a Caps Lock layer is read back as the CAPLOK attribute when it
 * types each key's Shift column, else the source is refused.
 * @param {object} source - A validated structured source with exports.windows.
 * @param {{physicalKeys: object}} options - physicalKeys: the physical-key registry
 *   (_shared/layouts/data/keycodes/physical_keys.json).
 * @returns {{model: object, omitted: {path: string, reason: string}[]}}
 */
function fromSource(source, options) {
	const windows = source.exports && source.exports.windows;
	if (!windows) fail('source_windows_metadata', 'exports.windows');
	// A layer's own mappings for Windows replace those of every system, key by key.
	const layers = source.layers.map((layer) => ({
		...layer,
		keys: { ...layer.keys, ...(layer.platform_keys || {}).windows }
	}));
	const flags = (source.windows && source.windows.flags) || [];
	const altgr =
		flags.includes('altgr') ||
		layers.some((layer) => layer.required.includes('alt_right') || layer.required.includes('alt'));
	const { byCode } = scanTable(options.physicalKeys);
	const omitted = [];
	const columns = [];
	const columnLayers = [];
	// A Caps Lock layer of the base or Shift column becomes the key's CAPLOK or
	// SGCAPS row, as kbd.h holds Caps Lock: an attribute, not a column.
	const capsLayers = new Map();
	const listAlternatives = (layer, mask, maskOf) =>
		(layer.alternatives || []).forEach((alternative, i) => {
			if (maskOf(alternative) !== mask)
				omitted.push({
					path: `layers.${layer.id}.alternatives[${i}]`,
					reason: 'alternative_selector_not_on_windows'
				});
		});
	// The column Caps Lock changes under a selector, or null without Caps Lock.
	const capsMask = (selector) =>
		selector.required.includes('caps_lock')
			? selectorMask({ required: selector.required.filter((id) => id !== 'caps_lock') }, altgr)
			: null;
	for (const layer of layers) {
		const mask = capsMask(layer);
		if (mask === null) continue;
		if (capsLayers.has(mask)) fail('source_column_duplicate', `layers.${layer.id}`);
		capsLayers.set(mask, layer);
		listAlternatives(layer, mask, capsMask);
	}
	const capsLayerIds = new Set([...capsLayers.values()].map((layer) => layer.id));
	for (const layer of layers) {
		if (capsLayerIds.has(layer.id)) continue;
		const mask = selectorMask(layer, altgr);
		listAlternatives(layer, mask, (alternative) => selectorMask(alternative, altgr));
		if (mask === null) {
			omitted.push({ path: `layers.${layer.id}`, reason: 'no_windows_column' });
			continue;
		}
		if (columns.includes(mask)) fail('source_column_duplicate', `layers.${layer.id}`);
		columns.push(mask);
		columnLayers.push(layer);
	}
	if (columns[0] !== 0) fail('source_base_column', 'layers');
	// A Windows dead key is one character. One whose terminator is not a single
	// unit, or is another dead key's, gets a private-use character, as KbdEdit's
	// chained dead characters do (U+E000 up); a chain still works, but a key with
	// no rule after it types that private character, which `omitted` says.
	const deadUnit = new Map();
	const takenUnits = new Set();
	for (const dead of source.dead_keys || []) {
		const units = unitsOf(dead.terminator);
		if (units.length === 1 && !takenUnits.has(units[0])) {
			deadUnit.set(dead.id, units[0]);
			takenUnits.add(units[0]);
		}
	}
	// The units a cell stores as a mark (WCH_NONE…) are no character to give.
	const marks = Object.values(C.WCH);
	let privateUnit = PRIVATE_DEAD_FIRST;
	for (const dead of source.dead_keys || []) {
		if (deadUnit.has(dead.id)) continue;
		while (takenUnits.has(privateUnit) || marks.includes(privateUnit)) privateUnit++;
		if (privateUnit > PRIVATE_DEAD_LAST) fail('source_dead_private_units', `dead_keys.${dead.id}`);
		deadUnit.set(dead.id, privateUnit);
		takenUnits.add(privateUnit);
		omitted.push({ path: `dead_keys.${dead.id}.terminator`, reason: 'dead_key_private_character' });
	}
	const codes = new Set(
		columnLayers.concat([...capsLayers.values()]).flatMap((layer) => Object.keys(layer.keys))
	);
	// A key Windows has no scan code for (macOS's keypad =) is said, not dropped.
	for (const code of codes)
		if (!byCode.has(code)) omitted.push({ path: `keys.${code}`, reason: 'no_windows_scan_code' });
	const keyFields = source.keys || {};
	const keys = [];
	const scancodes = [];
	const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
	const placedCodes = [...byCode.keys()].filter((c) => codes.has(c));
	// An E0 key (keypad divide, keypad Enter…) keeps its standard virtual key.
	const e0Of = (sc) =>
		sc >= 0x100 ? C.DEFAULT_E0.find(([low]) => low === (sc & 0xff)) : undefined;
	const ownVk = new Map();
	for (const code of placedCodes) {
		const sc = byCode.get(code);
		const fields = keyFields[code] || {};
		const e0 = e0Of(sc);
		if (sc >= 0x100 && (e0 === undefined || own(fields, 'virtual_key')))
			fail('source_extended_character_key', code);
		const vk = e0
			? e0[1] & 0xff
			: own(fields, 'virtual_key')
				? fields.virtual_key
				: characterVk(sc);
		if (!vk) fail('source_key_without_vk', code);
		ownVk.set(code, vk);
	}
	// A key's shortcut_key: it takes the named key's virtual key, which Windows
	// matches its shortcuts on (shortcut-keys.cjs). Only a plain, non-keypad key
	// with its own row can move; two keys of one virtual key share one row.
	const movable = placedCodes.filter((code) => {
		const sc = byCode.get(code);
		return sc < 0x100 && !keypad(sc);
	});
	const firstOfVk = new Map();
	for (const code of movable)
		if (!firstOfVk.has(ownVk.get(code))) firstOfVk.set(ownVk.get(code), code);
	const exchange = ShortcutKeys.exchangeVirtualKeys(
		movable
			.filter((code) => firstOfVk.get(ownVk.get(code)) === code)
			.map((code) => ({ code, vk: ownVk.get(code) })),
		ShortcutKeys.shortcutPairs(source)
	);
	for (const entry of exchange.refused)
		omitted.push({ path: `keys.${entry.key}.shortcut_key`, reason: entry.reason });
	for (const entry of exchange.displaced)
		omitted.push({
			path: `keys.${entry.by}.shortcut_key`,
			reason: 'shortcut_key_displaces_virtual_key'
		});
	for (const code of placedCodes) {
		const sc = byCode.get(code);
		const e0 = e0Of(sc);
		const fields = keyFields[code] || {};
		const vk = exchange.vks.has(code) ? exchange.vks.get(code) : ownVk.get(code);
		if (!e0 && vk !== defaultVk(sc)) {
			if (keypad(sc)) fail('source_keypad_virtual_key', `keys.${code}`);
			scancodes.push({ sc, vk });
		}
		const cellOf = (layer) => {
			const mapping = layer.keys[code];
			if (mapping === undefined || mapping.disabled) return null;
			if (own(mapping, 'dead_key')) return { dead: deadUnit.get(mapping.dead_key) };
			if (!own(mapping, 'text')) {
				omitted.push({ path: `layers.${layer.id}.keys.${code}`, reason: 'not_a_character' });
				return null;
			}
			const units = unitsOf(mapping.text);
			return units.length === 1 ? { char: units[0] } : { ligature: units };
		};
		const cells = columnLayers.map(cellOf);
		let attributes = 0;
		let capsCells;
		if (capsLayers.size) {
			const cellAt = (mask) => (columns.includes(mask) ? cells[columns.indexOf(mask)] : null);
			// Read once: a mapping that is no character is listed once in `omitted`.
			const capsCell = new Map([...capsLayers].map(([mask, layer]) => [mask, cellOf(layer)]));
			const capsAt = (mask) => (capsCell.has(mask) ? capsCell.get(mask) : cellAt(mask));
			// Each pair of a column and its Shift: unchanged, swapped (CAPLOK for the
			// base pair, CAPLOKALTGR for the AltGr pair), or anything else, which only
			// a Caps Lock row (SGCAPS) holds: Kana has no Caps Lock attribute of its own.
			const swapped = (low) => {
				const high = low | C.MOD_BITS.shift;
				return (
					same(capsAt(low), cellAt(high)) &&
					same(capsAt(high), cellAt(low)) &&
					!same(cellAt(low), cellAt(high))
				);
			};
			const unchanged = (mask) => same(capsAt(mask), cellAt(mask));
			const pairs = [...new Set(columns.map((mask) => mask & ~C.MOD_BITS.shift))];
			const kinds = pairs.map((low) =>
				unchanged(low) && unchanged(low | C.MOD_BITS.shift)
					? 'same'
					: swapped(low) && (low === 0 || (altgr && low === ALTGR))
						? 'swap'
						: 'row'
			);
			if (kinds.includes('row')) {
				attributes |= C.ATTRIBUTES.sgcaps;
				capsCells = columns.map((mask) => capsAt(mask));
				if (capsCells.some((cell) => cell && (own(cell, 'dead') || own(cell, 'ligature'))))
					fail('source_caps_lock_row_dead_or_ligature', `keys.${code}`);
				if (cells.some((cell) => cell && own(cell, 'dead')))
					fail('source_caps_lock_row_beside_dead_key', `keys.${code}`);
			} else
				pairs.forEach((low, i) => {
					if (kinds[i] !== 'swap') return;
					attributes |= low === 0 ? C.ATTRIBUTES.caplok : C.ATTRIBUTES.caplokaltgr;
				});
		}
		if (fields.caps_lock === 'shift') attributes |= C.ATTRIBUTES.caplok;
		if (fields.caps_lock === 'separate') fail('source_sgcaps_unsupported', `keys.${code}`);
		if (fields.caps_altgr) attributes |= C.ATTRIBUTES.caplokaltgr;
		const row = capsCells
			? { vk, attributes, cells, caps_cells: capsCells }
			: { vk, attributes, cells };
		// Two physical keys of one virtual key (Enter and keypad Enter) share one row.
		const twin = keys.find((key) => key.vk === vk);
		if (twin) {
			if (!same(twin, row)) omitted.push({ path: `keys.${code}`, reason: 'shares_a_virtual_key' });
			continue;
		}
		keys.push(row);
	}
	const names = { key_names: [], key_names_ext: [] };
	for (const [code, fields] of Object.entries(keyFields)) {
		if (!own(fields, 'name')) continue;
		const sc = byCode.get(code);
		if (sc === undefined) fail('source_key_name_unplaced', `keys.${code}`);
		names[sc >= 0x100 ? 'key_names_ext' : 'key_names'].push({ sc: sc & 0xff, name: fields.name });
	}
	for (const [scan, name] of Object.entries((source.windows && source.windows.key_names) || {}))
		names[scan.startsWith('e0_') ? 'key_names_ext' : 'key_names'].push({
			sc: parseInt(scan.slice(3), 16),
			name
		});
	for (const list of Object.values(names)) list.sort((a, b) => a.sc - b.sc);
	const deadKeys = (source.dead_keys || []).map((dead) => {
		const rules = [];
		const seen = new Map();
		for (const rule of dead.rules) {
			const label = own(rule, 'input') ? rule.input : `@${rule.input_dead_key}`;
			const at = `dead_keys.${dead.id}.rules[${label}]`;
			const base = own(rule, 'input') ? unitsOf(rule.input) : [deadUnit.get(rule.input_dead_key)];
			// DEADKEY entries pair one character with one character (kbd.h).
			if (base.length !== 1) {
				omitted.push({ path: at, reason: 'dead_input_not_one_unit' });
				continue;
			}
			const entry = own(rule, 'next')
				? { base: base[0], result: deadUnit.get(rule.next), dead: true }
				: { base: base[0], result: unitsOf(rule.text) };
			if (!entry.dead) {
				if (entry.result.length !== 1) {
					omitted.push({ path: at, reason: 'dead_result_not_one_unit' });
					continue;
				}
				entry.result = entry.result[0];
			}
			const key = entry.base;
			if (seen.has(key)) {
				if (JSON.stringify(seen.get(key)) !== JSON.stringify(entry))
					omitted.push({ path: at, reason: 'dead_input_conflict' });
				continue;
			}
			seen.set(key, entry);
			rules.push(entry);
		}
		// Windows needs one entry: Space then types the terminator's first
		// character, or the dead key's own private character when the terminator
		// is empty (Neo's chained dead keys), which `omitted` already says.
		if (!rules.length) {
			const terminator = unitsOf(dead.terminator);
			rules.push({ base: 0x20, result: terminator.length ? terminator[0] : deadUnit.get(dead.id) });
			omitted.push({ path: `dead_keys.${dead.id}`, reason: 'dead_key_without_windows_rule' });
		}
		return Object.assign(
			{ dead: deadUnit.get(dead.id) },
			dead.name === undefined ? {} : { name: dead.name },
			{ rules }
		);
	});
	// The physical key that holds Kana: VK_OEM_8 on it and Kana's bit on VK_OEM_8,
	// KbdEdit's momentary (non-togglable) Kana; Right Alt unless the source names
	// another (decided by the coordinator on 2026-11-11, to review by the maintainer).
	const extra = {};
	if (columns.some((mask) => mask & C.MOD_BITS.kana)) {
		const kanaKey = (source.windows && source.windows.kana_key) || DEFAULT_KANA_KEY;
		const sc = byCode.get(kanaKey);
		if (sc === undefined) fail('source_kana_key_unplaced', 'windows.kana_key');
		if (codes.has(kanaKey)) omitted.push({ path: `keys.${kanaKey}`, reason: 'key_holds_kana' });
		extra.modifier_vks = { kana: C.VK.OEM_8 };
		if (sc >= 0x100) extra.scancodes_e0 = [{ sc: sc & 0xff, vk: C.VK.OEM_8 }];
		else {
			const moved = scancodes.find((move) => move.sc === sc);
			if (moved) moved.vk = C.VK.OEM_8;
			else scancodes.push({ sc, vk: C.VK.OEM_8 });
		}
	}
	// A JIS layout sends the input-method keys' virtual keys even where it types
	// nothing on them, so the input method still reads them.
	const jis = source.physical.keyboard === 'jis';
	if (jis)
		for (const sc of C.JIS_IME_SCANCODES)
			if (!scancodes.some((move) => move.sc === sc)) scancodes.push({ sc, vk: C.JIS_VKS[sc] });
	const model = {
		format: Model.FORMAT,
		version: Model.VERSION,
		dll_name: windows.dll_name,
		layout_text: source.layout.name,
		locale_name: windows.locale,
		lcid: windows.layout_id.slice(4).toLowerCase(),
		version_string: '1.0',
		copyright: windows.copyright || '',
		company: windows.company || '',
		flags: altgr && !flags.includes('altgr') ? [...flags, 'altgr'] : flags.slice(),
		...(jis ? { keyboard_type: 'jis' } : {}),
		columns,
		scancodes,
		keys,
		dead_keys: deadKeys,
		key_names: names.key_names,
		key_names_ext: names.key_names_ext,
		descriptions: Object.entries(windows.descriptions || {}).map(([lang, text]) => ({
			lang,
			text
		})),
		language_names: Object.entries(windows.language_names || {}).map(([lang, text]) => ({
			lang,
			text
		})),
		...extra
	};
	return { model: Model.check(model), omitted };
}

function own(value, key) {
	return Object.prototype.hasOwnProperty.call(value, key);
}

module.exports = { toSource, fromSource, SourceMappingError };
