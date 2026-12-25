// packages/layout/generator/tests/common/unit/lib/klc-model-fixtures.cjs

/**
 * ==============================================================================
 * MODULE: Windows Keyboard Layout Test Fixtures
 * DESCRIPTION:
 * Builds the two inputs of windows-keyboard-layout.cjs from a few lines: the
 * canonical keylayout (schema 1, as the shared Lua reader prints it) and the
 * keycode table (as mac_keycodes.json holds it).
 *
 * FEATURES & RATIONALE:
 * 1. A test names its keys by W3C code and gives what each layer types; the
 *    selects, the keyMaps, the scan codes and the macOS codes follow.
 * 2. Usage, with the rows in the order the table lists the keys:
 *
 *      const { canonical, keycodes } = layoutFixture(
 *        { KeyA: { base: 'a', shift: 'A' }, KeyQ: { base: { action: 'dead' } } },
 *        { actions: { dead: { none: { next: 's1_acute' } } },
 *          terminators: { s1_acute: '´' } }
 *      );
 *      buildModel(canonical, keycodes, 'iso');
 *
 *    A cell is a string (the key's output) or { action: id }. Layers are base,
 *    shift, altgr, shift_altgr, caps and caps_shift, plus any that
 *    `options.layers` adds.
 * 3. `options.caps` says what Caps Lock does: 'ignored' (default), 'shift' (it
 *    exchanges base and Shift), or 'own' (the caps and caps_shift layers).
 * ==============================================================================
 */

'use strict';

// Scan code and macOS code (a number, or one per convention) of the keys tests use.
const PHYSICAL_KEYS = {
	Digit1: { ahk: 'SC002', mac: 18 },
	Digit2: { ahk: 'SC003', mac: 19 },
	Minus: { ahk: 'SC00C', mac: 27 },
	Equal: { ahk: 'SC00D', mac: 24 },
	KeyQ: { ahk: 'SC010', mac: 12 },
	KeyW: { ahk: 'SC011', mac: 13 },
	KeyE: { ahk: 'SC012', mac: 14 },
	KeyR: { ahk: 'SC013', mac: 15 },
	KeyT: { ahk: 'SC014', mac: 17 },
	KeyY: { ahk: 'SC015', mac: 16 },
	KeyU: { ahk: 'SC016', mac: 32 },
	KeyI: { ahk: 'SC017', mac: 34 },
	KeyO: { ahk: 'SC018', mac: 31 },
	KeyP: { ahk: 'SC019', mac: 35 },
	BracketLeft: { ahk: 'SC01A', mac: 33 },
	BracketRight: { ahk: 'SC01B', mac: 30 },
	KeyA: { ahk: 'SC01E', mac: 0 },
	KeyS: { ahk: 'SC01F', mac: 1 },
	Semicolon: { ahk: 'SC027', mac: 41 },
	Quote: { ahk: 'SC028', mac: 39 },
	Backquote: { ahk: 'SC029', mac: { iso: 10, ansi: 50 } },
	Backslash: { ahk: 'SC02B', mac: 42 },
	KeyM: { ahk: 'SC032', mac: 46 },
	Comma: { ahk: 'SC033', mac: 43 },
	Period: { ahk: 'SC034', mac: 47 },
	Slash: { ahk: 'SC035', mac: 44 },
	Space: { ahk: 'SC039', mac: 49 },
	IntlBackslash: { ahk: 'SC056', mac: { iso: 50, ansi: 10 } },
	IntlRo: { ahk: 'SC073', mac: 94 },
	IntlYen: { ahk: 'SC07D', mac: 93 },
	NumpadComma: { ahk: 'SC07E', mac: 95 }
};

/** One modifierMap select: the keyMap and its single modifier combination. */
function select(index, required, optional = []) {
	return { index, modifiers: [{ required, optional }] };
}

// The keyMap index of each layer.
const LAYER_INDEX = { base: 0, shift: 1, altgr: 2, shift_altgr: 3, caps: 4, caps_shift: 5 };

const ALTGR_SELECTS = [select(2, ['option'], ['caps']), select(3, ['option', 'shift'], ['caps'])];

// The selects of each Caps Lock behaviour.
const CAPS_SELECTS = {
	ignored: [select(0, [], ['caps']), select(1, ['shift'], ['caps'])],
	shift: [select(0, []), select(1, ['shift']), select(1, ['caps']), select(0, ['caps', 'shift'])],
	own: [select(0, []), select(1, ['shift']), select(4, ['caps']), select(5, ['caps', 'shift'])]
};

/**
 * The keycode table of the named keys.
 * @param {string[]} codes - W3C codes of PHYSICAL_KEYS, in table order.
 * @returns {object} As mac_keycodes.json, with no extra_keys.
 */
function keycodeTable(codes) {
	return {
		conventions: ['iso', 'ansi'],
		keys: codes.map((code) => {
			if (!PHYSICAL_KEYS[code]) throw new Error(`the fixtures have no key ${code}`);
			return { code, ...PHYSICAL_KEYS[code] };
		})
	};
}

/**
 * The canonical keylayout and the keycode table of a few keys.
 * @param {Object<string, Object<string, string|{action: string}>>} rows - Code -> layer -> cell.
 * @param {object} [options] - { caps, actions, terminators, layers, selects }.
 *   actions: id -> state -> { output?, next? }; terminators: state -> output;
 *   layers: name -> keyMap index of further layers; selects: replaces every select.
 * @returns {{canonical: object, keycodes: object}} The macOS codes are the ISO ones.
 */
function layoutFixture(rows, options = {}) {
	const layers = { ...LAYER_INDEX, ...options.layers };
	const isoCode = (code) => PHYSICAL_KEYS[code].mac.iso ?? PHYSICAL_KEYS[code].mac;
	const keycodes = keycodeTable(Object.keys(rows));
	for (const row of Object.values(rows))
		for (const layer of Object.keys(row))
			if (layers[layer] === undefined) throw new Error(`the fixtures have no layer ${layer}`);
	const keyMaps = Object.entries(layers).map(([layer, index]) => ({
		index,
		keys: Object.entries(rows)
			.filter(([, row]) => row[layer] !== undefined)
			.map(([code, row]) => ({
				code: isoCode(code),
				...(typeof row[layer] === 'string' ? { output: row[layer] } : row[layer])
			}))
	}));
	const canonical = {
		schema: 1,
		name: 'Fixture',
		map_set: 'main',
		default_index: 0,
		selects: options.selects || [...CAPS_SELECTS[options.caps || 'ignored'], ...ALTGR_SELECTS],
		key_map_sets: [{ id: 'main', key_maps: keyMaps }],
		actions: Object.entries(options.actions || {}).map(([id, whens]) => ({
			id,
			whens: Object.entries(whens).map(([state, when]) => ({ state, ...when }))
		})),
		terminators: Object.entries(options.terminators || {}).map(([state, output]) => ({
			state,
			output
		}))
	};
	return { canonical, keycodes };
}

module.exports = {
	PHYSICAL_KEYS,
	ALTGR_SELECTS,
	CAPS_SELECTS,
	select,
	keycodeTable,
	layoutFixture
};
