// packages/layout/keyviz/src/common/keylayout.js

/**
 * ==============================================================================
 * MODULE: Keylayout Reader
 * DESCRIPTION:
 * Reads the text of a macOS .keylayout (Apple TN2056 XML) in two steps:
 * readKeylayout gives the schema-1 canonical form, the plain data every
 * Ergopti reader agrees on; buildLayoutModel turns it into the model a
 * keyboard view draws: per physical key, what each modifier layer types, and
 * every dead-key state with its complete outputs.
 *
 * FEATURES & RATIONALE:
 * 1. No hand-typed character anywhere: every output comes from the file.
 * 2. The canonical form follows the shared contract (first <key> of a code,
 *    first <when> of a state, first <action> of an id and first terminator win;
 *    a repeated baseIndex replaces the previous one; modifier tokens fold onto
 *    shift, option, control, command and caps), so this reader answers the same
 *    as the other Ergopti readers on the same file.
 * 3. Layers are the keyMaps the modifierMap selects, each named after the
 *    simplest modifier combination that reaches it; a keyMap no usual
 *    combination reaches keeps a layer of its own.
 * 4. Fail fast: a malformed tag of an element the reader walks, a missing
 *    default layout, keyMapSet or modifierMap, an unknown modifier token, an
 *    undefined action or a cyclic base chain throws a KeylayoutError with a
 *    stable code.
 * 5. Pure: no DOM, no I/O; it runs unchanged in a browser and in Node.
 * ==============================================================================
 */

import { macCodeTable } from './keycodes.js';

// ============================
// ======= 1/ Constants =======
// ============================

export const CANONICAL_SCHEMA = 1;

// Apple TN2056 modifier tokens folded onto the five modifiers a view tells apart.
const MODIFIER_TOKENS = Object.freeze({
	shift: 'shift',
	rightShift: 'shift',
	anyShift: 'shift',
	option: 'option',
	rightOption: 'option',
	anyOption: 'option',
	control: 'control',
	rightControl: 'control',
	anyControl: 'control',
	command: 'command',
	caps: 'caps'
});

// The elements the reader walks: a tag of one of them it cannot read is refused,
// since skipping it would drop keys or whole keyMaps silently.
const WALKED = new Set([
	'keyboard',
	'layouts',
	'layout',
	'modifierMap',
	'keyMapSelect',
	'modifier',
	'keyMapSet',
	'keyMap',
	'key',
	'actions',
	'action',
	'when',
	'terminators'
]);

const NAMED_ENTITIES = Object.freeze({ lt: '<', gt: '>', amp: '&', quot: '"', apos: "'" });
const NEUTRAL_STATE = 'none';
const MAX_SCALAR = 0x10ffff;
const CONTROL = /[\u0000-\u001F\u007F-\u009F]/;

/**
 * The usual modifier combinations, simplest first: the first one that reaches a
 * keyMap names its layer.
 */
export const MODIFIER_COMBINATIONS = Object.freeze([
	Object.freeze({ id: 'base', modifiers: Object.freeze([]) }),
	Object.freeze({ id: 'shift', modifiers: Object.freeze(['shift']) }),
	Object.freeze({ id: 'option', modifiers: Object.freeze(['option']) }),
	Object.freeze({ id: 'shift_option', modifiers: Object.freeze(['shift', 'option']) }),
	Object.freeze({ id: 'caps', modifiers: Object.freeze(['caps']) }),
	Object.freeze({ id: 'caps_shift', modifiers: Object.freeze(['caps', 'shift']) }),
	Object.freeze({ id: 'caps_option', modifiers: Object.freeze(['caps', 'option']) }),
	Object.freeze({ id: 'caps_shift_option', modifiers: Object.freeze(['caps', 'shift', 'option']) }),
	Object.freeze({ id: 'command', modifiers: Object.freeze(['command']) }),
	Object.freeze({ id: 'control', modifiers: Object.freeze(['control']) })
]);

/** An error that carries a stable code next to its detail. */
export class KeylayoutError extends Error {
	/**
	 * @param {string} code - A stable identifier of the failure.
	 * @param {string} [detail] - What was found.
	 */
	constructor(code, detail) {
		super(detail === undefined ? code : `${code}: ${detail}`);
		this.name = 'KeylayoutError';
		this.code = code;
	}
}

// ===============================
// ======= 2/ Text helpers =======
// ===============================

/** Decodes the XML character references an attribute value can hold. */
function decodeEntities(value) {
	return value.replace(/&(#x[0-9A-Fa-f]+|#[0-9]+|[A-Za-z]+);/g, (all, token) => {
		let scalar;
		if (token.startsWith('#x')) scalar = parseInt(token.slice(2), 16);
		else if (token.startsWith('#')) scalar = parseInt(token.slice(1), 10);
		else
			return Object.prototype.hasOwnProperty.call(NAMED_ENTITIES, token)
				? NAMED_ENTITIES[token]
				: all;
		if (!(scalar <= MAX_SCALAR) || (scalar >= 0xd800 && scalar <= 0xdfff))
			throw new KeylayoutError('keylayout_entity', all);
		return String.fromCodePoint(scalar);
	});
}

/** Removes every comment in one left-to-right scan; an unterminated one stays. */
function stripComments(text) {
	const parts = [];
	let position = 0;
	for (;;) {
		const start = text.indexOf('<!--', position);
		if (start === -1) break;
		const end = text.indexOf('-->', start + 4);
		if (end === -1) break;
		parts.push(text.slice(position, start));
		position = end + 3;
	}
	parts.push(text.slice(position));
	return parts.join('');
}

const NAME = /[A-Za-z][A-Za-z0-9]*/y;
const SPACE = /\s+/y;
const ATTRIBUTE_NAME = /[A-Za-z_:][\w:.-]*/y;
const EQUALS = /\s*=\s*(["'])/y;
const OPTIONAL_SPACE = /\s*/y;

/** Applies a sticky pattern at a position, or null. */
function stickyMatch(pattern, text, at) {
	pattern.lastIndex = at;
	const match = pattern.exec(text);
	return match;
}

/**
 * Reads one tag at the position of a "<", the way `</?Name (attr="v")* /?>`
 * reads; null when the text there is no such tag.
 */
function matchTag(text, at) {
	let position = at + 1;
	let closing = false;
	if (text[position] === '/') {
		closing = true;
		position++;
	}
	const name = stickyMatch(NAME, text, position);
	if (!name) return null;
	position += name[0].length;
	const attrs = {};
	for (;;) {
		const space = stickyMatch(SPACE, text, position);
		if (!space) break;
		const afterSpace = position + space[0].length;
		const attribute = stickyMatch(ATTRIBUTE_NAME, text, afterSpace);
		if (!attribute) break;
		const cursor = afterSpace + attribute[0].length;
		const equals = stickyMatch(EQUALS, text, cursor);
		if (!equals) break;
		const valueStart = cursor + equals[0].length;
		const valueEnd = text.indexOf(equals[1], valueStart);
		if (valueEnd === -1) break;
		attrs[attribute[0]] = decodeEntities(text.slice(valueStart, valueEnd));
		position = valueEnd + 1;
	}
	position += stickyMatch(OPTIONAL_SPACE, text, position)[0].length;
	let selfClosing = false;
	if (text[position] === '/') {
		selfClosing = true;
		position++;
	}
	if (text[position] !== '>') return null;
	return { closing, name: name[0], attrs, selfClosing, next: position + 1 };
}

/** Whether the text at a "<" opens a tag of a walked element. */
function walkedTagStart(text, at) {
	const match = /^<\/?([A-Za-z][A-Za-z0-9]*)[\s/>]/.exec(text.slice(at, at + 64));
	return match !== null && WALKED.has(match[1]);
}

/** A non-negative integer attribute, or a KeylayoutError. */
function integer(value, code) {
	if (value === undefined || !/^\s*\d+\s*$/.test(value)) throw new KeylayoutError(code, value);
	return parseInt(value, 10);
}

/** Parses a modifier `keys` attribute into sorted required and optional tokens. */
function parseModifierKeys(keys) {
	const required = new Set();
	const optional = new Set();
	for (const token of keys.split(/\s+/)) {
		if (token === '') continue;
		const isOptional = token.endsWith('?');
		const name = isOptional ? token.slice(0, -1) : token;
		if (!Object.prototype.hasOwnProperty.call(MODIFIER_TOKENS, name))
			throw new KeylayoutError('keylayout_modifier_token', token);
		(isOptional ? optional : required).add(MODIFIER_TOKENS[name]);
	}
	return {
		required: [...required].sort(),
		optional: [...optional].filter((token) => !required.has(token)).sort()
	};
}

// ===========================
// ======= 3/ Canonical =======
// ===========================

/**
 * Reads the text of a .keylayout into the schema-1 canonical form.
 * @param {string} text - The file's text.
 * @returns {object} {schema, name, map_set, default_index, selects, key_map_sets,
 *   actions, terminators}; absent fields are omitted, never null.
 * @throws {KeylayoutError} When the file cannot be read.
 */
export function readKeylayout(text) {
	if (typeof text !== 'string') throw new KeylayoutError('keylayout_text');
	const body = stripComments(text);
	let name = '';
	const layouts = [];
	const modifierMaps = new Map();
	const sets = new Map();
	const actions = new Map();
	const terminators = new Map();
	let modifierMap = null;
	let select = null;
	let set = null;
	let map = null;
	let action = null;
	let inTerminators = false;

	let position = 0;
	for (;;) {
		const open = body.indexOf('<', position);
		if (open === -1) break;
		const tag = matchTag(body, open);
		if (!tag) {
			if (walkedTagStart(body, open)) {
				const line = body.slice(0, open).split('\n').length;
				throw new KeylayoutError('keylayout_malformed_tag', `line ${line}`);
			}
			position = open + 1;
			continue;
		}
		position = tag.next;
		const { attrs } = tag;
		if (tag.closing) {
			if (tag.name === 'modifierMap') modifierMap = null;
			else if (tag.name === 'keyMapSelect') select = null;
			else if (tag.name === 'keyMapSet') set = null;
			else if (tag.name === 'keyMap') map = null;
			else if (tag.name === 'action') action = null;
			else if (tag.name === 'terminators') inTerminators = false;
			continue;
		}
		switch (tag.name) {
			case 'keyboard':
				name = attrs.name ?? '';
				break;
			case 'layout':
				layouts.push(attrs);
				break;
			case 'modifierMap':
				if (attrs.id === undefined) throw new KeylayoutError('keylayout_modifier_map_id');
				modifierMap = {
					default_index: integer(attrs.defaultIndex ?? '0', 'keylayout_default_index'),
					selects: []
				};
				modifierMaps.set(attrs.id, modifierMap);
				if (tag.selfClosing) modifierMap = null;
				break;
			case 'keyMapSelect':
				if (modifierMap) {
					select = { index: integer(attrs.mapIndex, 'keylayout_map_index'), modifiers: [] };
					modifierMap.selects.push(select);
					if (tag.selfClosing) select = null;
				}
				break;
			case 'modifier':
				if (select) select.modifiers.push(parseModifierKeys(attrs.keys ?? ''));
				break;
			case 'keyMapSet':
				if (attrs.id === undefined) throw new KeylayoutError('keylayout_key_map_set_id');
				if (!sets.has(attrs.id)) sets.set(attrs.id, new Map());
				set = { id: attrs.id, maps: sets.get(attrs.id) };
				if (tag.selfClosing) set = null;
				break;
			case 'keyMap':
				if (set) {
					const index = integer(attrs.index, 'keylayout_key_map_index');
					if (!set.maps.has(index)) set.maps.set(index, { index, keys: new Map() });
					map = set.maps.get(index);
					if (attrs.baseIndex !== undefined)
						map.base = {
							set: attrs.baseMapSet ?? set.id,
							index: integer(attrs.baseIndex, 'keylayout_base_index')
						};
					if (tag.selfClosing) map = null;
				}
				break;
			case 'key':
				if (set && map) {
					const code = integer(attrs.code, 'keylayout_key_code');
					if (map.keys.has(code)) break;
					if (attrs.output !== undefined) map.keys.set(code, { code, output: attrs.output });
					else if (attrs.action !== undefined) map.keys.set(code, { code, action: attrs.action });
				}
				break;
			case 'action':
				if (attrs.id === undefined) throw new KeylayoutError('keylayout_action_id');
				if (actions.has(attrs.id)) action = { whens: new Map(), discarded: true };
				else {
					action = { id: attrs.id, whens: new Map() };
					actions.set(attrs.id, action);
				}
				if (tag.selfClosing) action = null;
				break;
			case 'when':
				if (action) {
					const state = attrs.state ?? NEUTRAL_STATE;
					if (!action.whens.has(state)) {
						const when = { state };
						if (attrs.output !== undefined && attrs.output !== '') when.output = attrs.output;
						if (attrs.next !== undefined) when.next = attrs.next;
						action.whens.set(state, when);
					}
				} else if (inTerminators && attrs.state !== undefined && !terminators.has(attrs.state)) {
					terminators.set(attrs.state, attrs.output ?? '');
				}
				break;
			case 'terminators':
				inTerminators = !tag.selfClosing;
				break;
			default:
				break;
		}
	}

	const first = layouts.find((layout) => layout.first === '0');
	if (!first) throw new KeylayoutError('keylayout_no_layout');
	const mapSet = first.mapSet ?? '';
	const modifiersId = first.modifiers ?? '';
	if (!sets.has(mapSet)) throw new KeylayoutError('keylayout_no_map_set', mapSet);
	if (!modifierMaps.has(modifiersId))
		throw new KeylayoutError('keylayout_no_modifier_map', modifiersId);
	const modifiers = modifierMaps.get(modifiersId);
	return {
		schema: CANONICAL_SCHEMA,
		name,
		map_set: mapSet,
		default_index: modifiers.default_index,
		selects: modifiers.selects,
		key_map_sets: [...sets].map(([id, maps]) => ({
			id,
			key_maps: [...maps.values()].map((entry) => {
				const out = { index: entry.index };
				if (entry.base) out.base = entry.base;
				out.keys = [...entry.keys.values()];
				return out;
			})
		})),
		actions: [...actions.values()].map((entry) => ({
			id: entry.id,
			whens: [...entry.whens.values()]
		})),
		terminators: [...terminators].map(([state, output]) => ({ state, output }))
	};
}

// =============================
// ======= 4/ View model =======
// =============================

/** Whether a modifier entry matches exactly the pressed set. */
function modifierMatches(entry, down) {
	for (const name of entry.required) if (!down.has(name)) return false;
	for (const name of down)
		if (!entry.required.includes(name) && !entry.optional.includes(name)) return false;
	return true;
}

/** The keyMap index the modifierMap selects when exactly `pressed` are down. */
export function selectIndex(canonical, pressed) {
	const down = new Set(pressed);
	for (const select of canonical.selects)
		for (const entry of select.modifiers) if (modifierMatches(entry, down)) return select.index;
	return canonical.default_index;
}

/** Indexes the canonical form for lookups, checking every reference. */
function indexCanonical(canonical) {
	if (!canonical || canonical.schema !== CANONICAL_SCHEMA)
		throw new KeylayoutError('keylayout_schema', String(canonical && canonical.schema));
	const sets = new Map();
	for (const set of canonical.key_map_sets) {
		const maps = new Map();
		for (const map of set.key_maps)
			maps.set(map.index, {
				base: map.base,
				keys: new Map(map.keys.map((key) => [key.code, key]))
			});
		sets.set(set.id, maps);
	}
	const actions = new Map(
		canonical.actions.map((action) => [
			action.id,
			new Map(action.whens.map((when) => [when.state, when]))
		])
	);
	const terminators = new Map(canonical.terminators.map((entry) => [entry.state, entry.output]));
	for (const [, maps] of sets)
		for (const [, map] of maps) {
			const seen = new Set();
			let current = map;
			while (current && current.base) {
				if (seen.has(current)) throw new KeylayoutError('keylayout_base_cycle');
				seen.add(current);
				const baseSet = sets.get(current.base.set);
				if (!baseSet || !baseSet.has(current.base.index))
					throw new KeylayoutError(
						'keylayout_undefined_base',
						`${current.base.set}/${current.base.index}`
					);
				current = baseSet.get(current.base.index);
			}
			for (const key of map.keys.values())
				if (key.action !== undefined && !actions.has(key.action))
					throw new KeylayoutError('keylayout_undefined_action', key.action);
		}
	return { sets, actions, terminators };
}

/** The <key> of a code in a keyMap of the default set, following the base chain. */
function keyEntry(index, canonical, keyMapIndex, code) {
	let maps = index.sets.get(canonical.map_set);
	let map = maps.get(keyMapIndex);
	while (map) {
		if (map.keys.has(code)) return map.keys.get(code);
		if (!map.base) return null;
		maps = index.sets.get(map.base.set);
		map = maps.get(map.base.index);
	}
	return null;
}

/** The output cell of a typed text: printable text, or a control character. */
function textCell(text) {
	return CONTROL.test(text) || text === '' ? { kind: 'control', text } : { kind: 'text', text };
}

/** What a <when> gives: text, a dead key (its state and terminator), or nothing. */
function whenCell(index, when) {
	if (when.next !== undefined && when.next !== '' && when.next !== NEUTRAL_STATE)
		return { kind: 'dead', state: when.next, terminator: index.terminators.get(when.next) ?? '' };
	if (when.output !== undefined) return textCell(when.output);
	return null;
}

/** What a key entry types from one state, or null when the state has no rule. */
function entryCell(index, entry, state) {
	if (!entry) return null;
	if (entry.output !== undefined) return state === NEUTRAL_STATE ? textCell(entry.output) : null;
	const when = index.actions.get(entry.action).get(state);
	return when ? whenCell(index, when) : null;
}

/**
 * What a key types in one layer: a text, a control character, or a dead key.
 * @typedef {{kind: 'text'|'control', text: string, state?: undefined, terminator?: undefined}
 *   | {kind: 'dead', state: string, terminator: string, text?: undefined}} Cell
 */

/**
 * The model a keyboard view draws.
 * @typedef {object} LayoutModel
 * @property {string} name - The layout's name.
 * @property {string} convention - The key numbering it was read with.
 * @property {{id: string, index: number, modifiers: object[]}[]} layers
 * @property {Object<string, string>} combinations - Modifier combination to layer id.
 * @property {Object<string, Object<string, Cell>>} keys - W3C code to layer id to cell.
 * @property {Object<string, {state: string, terminator: string,
 *   keys: Object<string, Object<string, Cell>>}>} deadKeys - By dead-key state.
 * @property {number[]} unmappedCodes - The key codes no W3C code names.
 */

/**
 * Builds the model a keyboard view draws from a canonical form.
 * @param {object} canonical - From readKeylayout.
 * @param {{convention?: 'ansi'|'iso'}} [options] - How the file numbers the two
 *   keys Apple ISO and ANSI boards swap: `ansi` (Apple's kVK names, code 50 left
 *   of 1, the default) or `iso` (code 10 left of 1).
 * @returns {LayoutModel}
 * @throws {KeylayoutError} On an unknown convention or a broken reference.
 */
export function buildLayoutModel(canonical, options = {}) {
	const convention = options.convention ?? 'ansi';
	const table = macCodeTable(convention);
	const index = indexCanonical(canonical);

	const layers = [];
	const combinations = {};
	const byIndex = new Map();
	for (const combination of MODIFIER_COMBINATIONS) {
		const keyMapIndex = selectIndex(canonical, combination.modifiers);
		if (!byIndex.has(keyMapIndex)) {
			const layer = {
				id: combination.id,
				index: keyMapIndex,
				modifiers: [...combination.modifiers]
			};
			byIndex.set(keyMapIndex, layer);
			layers.push(layer);
		}
		combinations[combination.id] = byIndex.get(keyMapIndex).id;
	}
	for (const select of canonical.selects)
		if (!byIndex.has(select.index)) {
			const layer = {
				id: `keymap_${select.index}`,
				index: select.index,
				modifiers: select.modifiers.length ? [...select.modifiers[0].required] : []
			};
			byIndex.set(select.index, layer);
			layers.push(layer);
		}

	const codes = new Set();
	for (const layer of layers) {
		let maps = index.sets.get(canonical.map_set);
		let map = maps.get(layer.index);
		while (map) {
			for (const code of map.keys.keys()) codes.add(code);
			if (!map.base) break;
			maps = index.sets.get(map.base.set);
			map = maps.get(map.base.index);
		}
	}
	const unmappedCodes = [...codes].filter((code) => !table.has(code)).sort((a, b) => a - b);
	const mapped = [...codes].filter((code) => table.has(code)).sort((a, b) => a - b);

	const states = new Set();
	for (const action of index.actions.values())
		for (const state of action.keys()) if (state !== NEUTRAL_STATE) states.add(state);
	for (const state of index.terminators.keys()) states.add(state);

	const cellsFor = (state) => {
		const keys = {};
		for (const code of mapped) {
			const row = {};
			for (const layer of layers) {
				const cell = entryCell(index, keyEntry(index, canonical, layer.index, code), state);
				if (cell) row[layer.id] = cell;
			}
			if (Object.keys(row).length) keys[table.get(code)] = row;
		}
		return keys;
	};

	const deadKeys = {};
	for (const state of [...states].sort())
		deadKeys[state] = {
			state,
			terminator: index.terminators.get(state) ?? '',
			keys: cellsFor(state)
		};

	return {
		name: canonical.name,
		convention,
		layers,
		combinations,
		keys: cellsFor(NEUTRAL_STATE),
		deadKeys,
		unmappedCodes
	};
}

/**
 * Reads a .keylayout straight into the model a keyboard view draws.
 * @param {string} text - The file's text.
 * @param {{convention?: 'ansi'|'iso'}} [options] - See buildLayoutModel.
 * @returns {LayoutModel} The layout model.
 */
export function parseKeylayout(text, options = {}) {
	return buildLayoutModel(readKeylayout(text), options);
}
