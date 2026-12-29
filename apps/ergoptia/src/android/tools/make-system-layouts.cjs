// apps/ergoptia/src/android/tools/make-system-layouts.cjs

/**
 * ==============================================================================
 * MODULE: Android System Keyboard Layouts
 * DESCRIPTION:
 * Writes some layouts of the library as the key character maps (.kcm) Android
 * offers for a physical keyboard in its own settings. They serve where no keyboard
 * application writes: a game, a terminal, the locked screen, another keyboard.
 *
 * FEATURES & RATIONALE:
 * 1. The same data as the application (analysis_data.js), so both write the same.
 * 2. The format holds one character for each key and level, and the dead keys of
 *    Android, which each add one mark. A sign with its no-break space loses the
 *    space; a layout whose accents wait behind a dead key of another kind is refused:
 *    it could not write its own language there.
 * 3. The key of a letter takes the key code of that letter, so the shortcuts of
 *    the applications follow the layout.
 * 4. Only the layouts of system-layouts.json, which Android does not have itself:
 *    it reads the whole list each time a keyboard is plugged.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('#paths');

const LIST = path.join(repoPaths.abs('ergoptia.android'), 'data', 'system-layouts.json');
/** The library of the analyzer, which the pages read as a script. */
const LIBRARY = repoPaths.abs(
	...['ergoptia.shared', 'ui', 'layout_analysis', '_generated', 'analysis_data.js']
);
const PHYSICAL_KEYS = repoPaths.abs(
	...['ergoptia.shared', 'layouts', 'data', 'keycodes', 'physical_keys.json']
);
const ANDROID_XML = 'xmlns:android="http://schemas.android.com/apk/res/android"';
/** What Android calls the keys of signs, by their place. */
const SIGNS = {
	Backquote: 'GRAVE',
	Minus: 'MINUS',
	Equal: 'EQUALS',
	BracketLeft: 'LEFT_BRACKET',
	BracketRight: 'RIGHT_BRACKET',
	Backslash: 'BACKSLASH',
	Semicolon: 'SEMICOLON',
	Quote: 'APOSTROPHE',
	IntlBackslash: 'PLUS',
	Comma: 'COMMA',
	Period: 'PERIOD',
	Slash: 'SLASH',
	Space: 'SPACE'
};
/** The signs that have a key code of their own. */
const OF_SIGN = {
	...{ '`': 'GRAVE', '-': 'MINUS', '=': 'EQUALS', '[': 'LEFT_BRACKET', ']': 'RIGHT_BRACKET' },
	...{ '\\': 'BACKSLASH', ';': 'SEMICOLON', "'": 'APOSTROPHE', ',': 'COMMA', '.': 'PERIOD' },
	...{ '/': 'SLASH', '+': 'PLUS', '@': 'AT', '#': 'POUND', '*': 'STAR' }
};
/** The levels of the library, as Android names them. */
const LEVELS = ['base', 'shift', 'ralt', 'shift+ralt'];
/** The lock of capitals gives the same as Shift, on a letter. */
const LOCKED = { shift: 'shift, capslock', 'shift+ralt': 'shift+ralt, capslock+ralt' };
/** The marks a dead key of Android may add (KeyCharacterMap.java). */
const MARKS =
	'\u0300\u0301\u0302\u0303\u0304\u0306\u0307\u0308\u0309\u030a\u030b\u030c\u031b\u0323\u0326\u0327\u0328\u0335';
/** How many of the accented letters of a dead key must have that mark: the others are lost. */
const MOSTLY = 0.6;

/** The analyzer's data: every layout of the library, and the boards. */
function library() {
	const context = {};
	vm.createContext(context);
	const text = fs.readFileSync(LIBRARY, 'utf8');
	vm.runInContext(`${text}; this.data = LAYOUT_ANALYSIS_DATA`, context);
	return context.data;
}

const isLetter = (value) => typeof value === 'string' && /^\p{L}$/u.test(value);

/** The one mark a dead key adds to letters, or null. */
function markOf(table) {
	const marks = Object.entries(table ?? {})
		.filter(([from, to]) => isLetter(from) && isLetter(to))
		.map(([from, to]) => {
			const parts = to.normalize('NFD');
			return parts.startsWith(from) && parts.length === from.length + 1 ? parts.at(-1) : null;
		})
		.filter(Boolean);
	const counted = Map.groupBy(marks, (mark) => mark);
	const [best] = [...counted].sort(([, a], [, b]) => b.length - a.length);
	return best && MARKS.includes(best[0]) && best[1].length >= marks.length * MOSTLY
		? best[0]
		: null;
}

/** The one character Android can hold for a value, or null. */
function characterOf(value, layout) {
	if (value && typeof value === 'object')
		return value.dead ? markOf(layout.dead?.[value.dead]) : null;
	const text = (value ?? '').replace(/[\u00a0\u202f]/g, '') || (value ?? '');
	const bare = text.length > 1 ? text.trim() : text;
	return bare.length === 1 ? bare : null;
}

/** The key code of each place: that of its letter, digit or sign, else its usual one, else any that is left. */
function keyCodes(rows) {
	const places = Object.keys(rows);
	const usual = (place) => SIGNS[place] ?? place.replace(/^(?:Key|Digit)/, '');
	const codes = new Map();
	const taken = new Set();
	const give = (place, code) => {
		if (!code || taken.has(code) || codes.has(place)) return;
		codes.set(place, code);
		taken.add(code);
	};
	const own = (value) => (/^[a-z0-9]$/.test(value ?? '') ? value.toUpperCase() : OF_SIGN[value]);
	for (const place of places) give(place, own(rows[place][0]));
	// The digits of AZERTY and Bépo are behind Shift, and a shortcut still asks for them
	for (const place of places) if (/^\d$/.test(rows[place][1] ?? '')) give(place, rows[place][1]);
	for (const place of places) give(place, usual(place));
	const all = [
		...Object.values(SIGNS),
		...'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789',
		'AT',
		'POUND',
		'STAR'
	];
	for (const place of places)
		give(place, codes.has(place) ? null : all.find((code) => !taken.has(code)));
	return codes;
}

const quoted = (character) =>
	/^[\x20-\x7e]$/.test(character) && !/['\\]/.test(character)
		? `'${character}'`
		: `'\\u${character.charCodeAt(0).toString(16).padStart(4, '0')}'`;

/** The letters a language writes and a layout must give, when it is one of these. */
const NEEDED = { fr: 'éèêëàâçùûîïô' };

/** Every character a layout writes on Android, its dead keys included. */
function reached(rows) {
	const characters = Object.values(rows).flat().filter(Boolean);
	const marks = characters.filter((character) => MARKS.includes(character));
	const composed = characters.flatMap((c) => marks.map((mark) => (c + mark).normalize('NFC')));
	return new Set([...characters, ...composed]);
}

/**
 * One layout as Android reads it.
 * @param {object} layout A layout of the analyzer's library.
 * @param {(place: string) => number} scanOf The evdev code of a place.
 * @returns {string} The .kcm file.
 */
function keyCharacterMap(layout, scanOf) {
	const writing = Object.entries(layout.rows).filter(
		([place]) => /^(?:Key|Digit)/.test(place) || SIGNS[place]
	);
	const rows = Object.fromEntries(
		writing.map(([place, levels]) => [
			place,
			LEVELS.map((_, level) => characterOf(levels[level], layout))
		])
	);
	const missing = [...(NEEDED[layout.language] ?? '')].filter((c) => !reached(rows).has(c));
	if (missing.length > 0)
		throw new Error(`${layout.id} cannot write ${missing.join(' ')} as a layout of Android`);
	const codes = keyCodes(rows);
	const maps = Object.keys(rows).map((place) => `map key ${scanOf(place)} ${codes.get(place)}`);
	const keys = Object.entries(rows).map(([place, levels]) => {
		const label = (levels[0] ?? levels[1] ?? ' ').toUpperCase();
		const lines = LEVELS.map((level, i) => {
			const character = levels[i];
			const locks = LOCKED[level] && isLetter(levels[i - 1]) && isLetter(character);
			return `\t${locks ? LOCKED[level] : level}: ${character === null ? 'none' : quoted(character)}`;
		});
		return `key ${codes.get(place)} {\n\tlabel: ${quoted(label.length === 1 ? label : levels[0])}\n${lines.join('\n')}\n}`;
	});
	return `# Generated from ${layout.id} by make-system-layouts.cjs\ntype OVERLAY\n\n${maps.join('\n')}\n\n${keys.join('\n\n')}\n`;
}

/**
 * The files of the resources: one map for each layout, and the list Android reads.
 * @param {object[]} all The analyzer's layouts.
 * @returns {Map<string, string>} Each file, by its path under res/.
 */
function files(all = library().layouts) {
	const { layouts } = JSON.parse(fs.readFileSync(LIST, 'utf8'));
	const registry = JSON.parse(fs.readFileSync(PHYSICAL_KEYS, 'utf8')).keys;
	const made = new Map();
	const rows = layouts.map((id) => {
		const layout = all.find((one) => one.id === id);
		if (!layout) throw new Error(`system-layouts.json: no layout ${id}`);
		made.set(
			`raw/layout_${id}.kcm`,
			keyCharacterMap(layout, (place) => registry[place].evdev)
		);
		const name = layout.name.replace(/[&<"]/g, (sign) => `&#${sign.charCodeAt(0)};`);
		return `\t<keyboard-layout android:name="${id}" android:label="${name}" android:keyboardLayout="@raw/layout_${id}" android:keyboardLocale="${layout.language}" android:keyboardLayoutType="extended"/>`;
	});
	made.set(
		'xml/keyboard_layouts.xml',
		`<keyboard-layouts ${ANDROID_XML}>\n${rows.join('\n')}\n</keyboard-layouts>\n`
	);
	return made;
}

module.exports = Object.freeze({ files, keyCharacterMap, library });
