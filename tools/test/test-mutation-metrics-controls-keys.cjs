// tools/test/test-mutation-metrics-controls-keys.cjs

/**
 * ==============================================================================
 * MODULE: Dashboard Keyboard Geometry, Fingers and Key Names
 * DESCRIPTION:
 * Holds the tables the typing dashboard draws its keyboard with to the shared
 * sources they describe: where each key is drawn (physical_keys.json), which
 * finger types it (azerty.json) and the name each keycode is shown under.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');

const plain = (value) => JSON.parse(JSON.stringify(value));
const json = (...segments) => JSON.parse(fs.readFileSync(shared(...segments), 'utf8'));
const REGISTRY = json('layouts', 'data', 'keycodes', 'physical_keys.json').keys;
const AZERTY = json('layouts', 'data', 'keycodes', 'azerty.json').keys;
const KEY_NAMES = json('layouts', 'data', 'keycodes', 'key_names.json').keys;

/**
 * The page's state script alone, over a keycode table.
 * @param {Array<object>} [keycodes] - A table in place of the generated one.
 */
function load(keycodes) {
	const context = vm.createContext({ window: {} });
	const run = (code) => vm.runInContext(code, context);
	const file = (...segments) =>
		run(fs.readFileSync(shared('ui', 'metrics_typing', ...segments), 'utf8'));
	if (keycodes) context.KEYCODE_DATA = keycodes;
	else file('_generated', 'keycode_data.js');
	file('state.js');
	return { context, run, get: (name) => plain(run(name)) };
}

const page = load();
const positions = page.get('KEY_POSITIONS');
const names = page.get('KEYCODE_NAMES');

// ======================================
// ======================================
// ======= 1/ Where keys are drawn ======
// ======================================
// ======================================

/** The keys of one group of the shared registry, on an ISO Mac. */
const registry = Object.entries(REGISTRY)
	.filter(([, key]) => key.kind === 'key' && key.geometry?.iso && Number.isInteger(key.hs))
	.map(([id, key]) => ({
		id,
		group: key.group,
		kc: key.macos_iso?.hs ?? key.hs,
		...key.geometry.iso
	}));
// The dashboard draws the rows of a Mac laptop: a height for each.
const ROW_Y = [2.7, 1.8, 0.84, 0.12, -0.6, -1.32];
const drawn = new Set();
const at = (kc, x, y, label) => {
	assert.deepEqual(positions[kc], { x, y }, `${label} (keycode ${kc})`);
	drawn.add(String(kc));
};

// Function row: Escape and F1 to F12, one unit apart.
registry
	.filter((key) => key.row === 0 && key.group === 'function')
	.sort((a, b) => a.col - b.col)
	.forEach((key, index) => at(key.kc, index, ROW_Y[0], key.id));

// The four typing rows: a key starts where the ISO board has it. A wider key
// is drawn as one unit against its neighbor.
const enter = registry.find((key) => key.id === 'Enter');
for (const key of registry) {
	if (key.row < 1 || key.row > 4 || key.group === 'navigation' || key.group === 'numpad') continue;
	let x = key.col;
	if (key.id === 'Tab' || key.id === 'CapsLock') x = key.col + key.width - 1;
	if (key.id === 'ShiftRight') x = enter.col;
	// Return reaches down: it is drawn on the home row.
	const row = key.id === 'Enter' ? 3 : key.row;
	at(key.kc, x, ROW_Y[row], key.id);
}

// The laptop's bottom row, which the full-size registry does not describe:
// fn, control, option, command, space, command, option, then the arrows.
for (const [kc, x, label] of [
	[63, 0, 'fn'],
	[59, 1, 'control'],
	[58, 2, 'left option'],
	[55, 3.25, 'left command'],
	[49, 6.5, 'space'],
	[54, 9.25, 'right command'],
	[61, 10.5, 'right option'],
	[123, 11.5, 'left arrow'],
	[126, 12.5, 'up arrow'],
	[125, 12.5, 'down arrow'],
	[124, 13.5, 'right arrow']
])
	at(kc, x, ROW_Y[5], label);

assert.deepEqual(Object.keys(positions).sort(), [...drawn].sort(), 'no other key is drawn');
assert.deepEqual(page.get('HALF_HEIGHT_KEYS'), { 125: 'bottom', 126: 'top' });
assert.equal(page.run('KEY_UNIT_MM'), 19.05, 'the standard pitch of a keycap, in millimeters');

// ===================================
// ===================================
// ======= 2/ Keycode names ==========
// ===================================
// ===================================

const SHOWN = {
	Escape: 'escape',
	Backquote: '`',
	Minus: '-',
	Equal: '=',
	Backspace: 'backspace',
	Tab: 'tab',
	BracketLeft: '[',
	BracketRight: ']',
	Backslash: '\\',
	CapsLock: 'capslock',
	Semicolon: ';',
	Quote: "'",
	Enter: 'return',
	NumpadEnter: 'enter',
	ShiftLeft: 'shift',
	ShiftRight: 'r-shift',
	IntlBackslash: '< >',
	Comma: ',',
	Period: '.',
	Slash: '/',
	ControlLeft: 'ctrl',
	ControlRight: 'r-ctrl',
	MetaLeft: 'cmd',
	MetaRight: 'r-cmd',
	AltLeft: 'alt',
	AltRight: 'r-alt',
	Space: 'space',
	Insert: 'help',
	Delete: 'delete',
	Home: 'home',
	End: 'end',
	PageUp: 'pageup',
	PageDown: 'pagedown'
};
// Keys a Mac reports that the registry has no position for.
const expected_names = { 63: 'fn', 105: 'f13', 107: 'f14', 113: 'f15' };
for (const [id, key] of Object.entries(REGISTRY)) {
	const rule = id.match(/^(?:Key([A-Z])|Digit(\d)|(F\d+)|Arrow(\w+))$/);
	const name = rule ? rule.slice(1).find(Boolean).toLowerCase() : SHOWN[id];
	if (name && key.kind === 'key' && Number.isInteger(key.hs)) expected_names[key.hs] = name;
}
assert.deepEqual(names, expected_names, 'every keycode is named after the key it is');

// ===================================
// ===================================
// ======= 3/ Named keys =============
// ===================================
// ===================================

const F_KEYS = Array.from({ length: 15 }, (_, index) => `f${index + 1}`);
const NAMED = [
	'Escape',
	'Return',
	'Enter',
	'Tab',
	'Delete',
	'Left',
	'Right',
	'Up',
	'Down',
	'Home',
	'End',
	'PageUp',
	'PageDown',
	'CapsLock',
	...F_KEYS.map((name) => name.toUpperCase())
];
// Each spelling the keystats write for one key: bare and as a [marker].
const ALIASES = { escape: 'esc', capslock: 'caps', backspace: 'bs' };
const MARKERS = [...NAMED.map((name) => name.toLowerCase()), 'space', 'backspace'].map(
	(name) => `[${ALIASES[name] ?? name}]`
);
const BARE = [...NAMED.map((name) => name.toLowerCase()), 'space', 'backspace'];
// The two French non-breaking spaces and the space itself.
const SPACES = ['\u00A0', '\u202F', ' '];

assert.deepEqual(
	page.get('[...CONTROL_KEY_LABELS]').sort(),
	[...BARE, ...MARKERS, ...SPACES].sort(),
	'the keys drawn as control keys, never as a blank cell'
);

{
	const symbol = (key) => {
		page.context.asked_key = key;
		return page.run('CONTROL_KEY_SYMBOLS[asked_key]');
	};
	page.context.window._i18n_strings = json('core', 'i18n', 'data', 'locales', 'fr.json');
	const strings = page.context.window._i18n_strings;
	for (const name of NAMED) {
		const bare = name.toLowerCase();
		assert.equal(symbol(bare), name, bare);
		assert.equal(symbol(`[${ALIASES[bare] ?? bare}]`), name, `[${bare}]`);
	}
	for (const key of ['space', ' ', '[space]'])
		assert.equal(symbol(key), strings['key_name.space'], `« ${key} » in the page's language`);
	for (const key of ['backspace', '[bs]'])
		assert.equal(symbol(key), strings['key_name.backspace'], key);
	assert.equal(symbol('\u00A0'), 'NBSP');
	assert.equal(symbol('\u202F'), 'NNBSP');
	assert.equal(
		page.run('Object.keys(CONTROL_KEY_SYMBOLS).length'),
		BARE.length + MARKERS.length + SPACES.length,
		'every control key has a name, and no other'
	);
}

{
	// The characters tab keeps one row per key, whatever the spelling recorded.
	const marker = (bare) =>
		bare === 'space'
			? ' '
			: `[${(ALIASES[bare] ?? (bare === 'return' ? 'enter' : bare)).toUpperCase()}]`;
	const expected = {};
	for (const bare of BARE) {
		expected[bare] = marker(bare);
		expected[`[${ALIASES[bare] ?? bare}]`] = marker(bare);
	}
	assert.deepEqual(page.get('SC_TO_CHAR_CANONICAL'), expected);
}

assert.deepEqual(
	Object.values(page.get('CONTROL_CHAR_NAMES')),
	(
		'NUL SOH STX ETX EOT ENQ ACK BEL BS HT LF VT FF CR SO SI ' +
		'DLE DC1 DC2 DC3 DC4 NAK SYN ETB CAN EM SUB ESC FS GS RS US DEL'
	).split(' ')
);
assert.deepEqual(
	Object.keys(page.get('CONTROL_CHAR_NAMES')).map(Number),
	[...Array(32).keys(), 127],
	'each ASCII control character under its code'
);

// Shortcut chips: Control, Command, Option, Shift, then fn, with the macOS glyphs.
const ORDER = ['ctrl', 'cmd', 'alt', 'shift', 'fn'];
assert.deepEqual(page.get('MODIFIER_ORDER'), ORDER);
assert.deepEqual(
	page.get('MODIFIER_CONFIG'),
	Object.fromEntries(
		ORDER.map((name) => [
			name,
			{ label: KEY_NAMES[name].macos_symbol ?? name, color_class: `shortcut-mod-${name}` }
		])
	)
);

// ===================================
// ===================================
// ======= 4/ Fingers ================
// ===================================
// ===================================

const fingers = Object.fromEntries(AZERTY.map((key) => [key.kc, key.finger]));
assert.deepEqual(page.get('KEY_FINGER'), fingers);
/** Keys that type no character, so they end no same-finger pair. */
const MODIFIERS = [
	'tab',
	'capslock',
	'shift',
	'r-shift',
	'ctrl',
	'r-ctrl',
	'cmd',
	'alt',
	'r-alt',
	'fn',
	'backspace',
	'return'
];
const types_text = (kc, finger) => !finger.endsWith('thumb') && !MODIFIERS.includes(names[kc]);
assert.deepEqual(
	page.get('SFB_COLUMNS'),
	Object.fromEntries(Object.entries(fingers).filter(([kc, finger]) => types_text(kc, finger)))
);
{
	// A layout that gives every key to one content finger: modifiers still count for none.
	const all = Object.keys(names).map((kc) => ({ kc: Number(kc), finger: 'r_idx' }));
	const columns = load(all).get('SFB_COLUMNS');
	assert.deepEqual(
		Object.keys(columns),
		Object.keys(names).filter((kc) => types_text(kc, 'r_idx')),
		'the same keys are left out whatever finger types them'
	);
}
const homes = AZERTY.filter((key) => key.home);
assert.equal(homes.length, 10, 'one resting key per finger');
assert.deepEqual(
	page.get('FINGER_HOME'),
	Object.fromEntries(homes.map((key) => [key.finger, positions[key.kc]]))
);
{
	// A resting key the board does not draw leaves its finger without a rest.
	const table = [
		{ kc: 999, finger: 'r_idx', home: true },
		{ kc: 0, finger: 'r_mid', home: true }
	];
	assert.deepEqual(load(table).get('FINGER_HOME'), { r_mid: positions[0] });
}

console.log('test-mutation-metrics-controls-keys: all checks passed.');
