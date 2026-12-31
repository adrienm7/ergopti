// packages/analysis/analyzer/src/common/readers/layout_formats_system.js

/**
 * ==============================================================================
 * MODULE: Layouts Of Other Keyboard Programs
 * DESCRIPTION:
 * Reads the layouts written for the programs that give a computer or a tablet
 * other letters: Android's own key maps (.kcm) and the Portable Keyboard
 * Layout for Windows (.ini); Keyman has a file of its own
 * (layout_formats_keyman.js). Each reader joins the ones of layout_formats.js,
 * which this file is loaded after.
 *
 * FEATURES & RATIONALE:
 * 1. Physical first: these formats name a key by its place on a US keyboard,
 *    so what they say goes to that place, whatever the keyboard of the reader.
 * 2. A key the file says nothing about keeps what the program itself would
 *    give it: Android falls back to the US letters.
 * ==============================================================================
 */

(function () {
	'use strict';

	const { start, put, slug, finishAccents } = LAYOUT_FORMATS.BUILD;
	const { TYPED: US, complete } = LAYOUT_US_KEYS;

	// ===========================
	// ======= 1/ Android ========
	// ===========================

	/** Android's names of the keys, beyond the letters and the digits. */
	const KCM_KEYS = Object.freeze({
		GRAVE: 'Backquote',
		MINUS: 'Minus',
		EQUALS: 'Equal',
		LEFT_BRACKET: 'BracketLeft',
		RIGHT_BRACKET: 'BracketRight',
		BACKSLASH: 'Backslash',
		SEMICOLON: 'Semicolon',
		APOSTROPHE: 'Quote',
		COMMA: 'Comma',
		PERIOD: 'Period',
		SLASH: 'Slash',
		SPACE: 'Space',
		PLUS: 'IntlBackslash'
	});
	// The number Linux gives each key, which « map key » renames.
	const KCM_NUMBERS = (() => {
		const codes = Object.keys(US);
		const from = (first, code, count) =>
			codes
				.slice(codes.indexOf(code), codes.indexOf(code) + count)
				.map((one, i) => [first + i, one]);
		return new Map([
			...from(2, 'Digit1', 12),
			...from(16, 'KeyQ', 12),
			...from(30, 'KeyA', 11),
			...from(44, 'KeyZ', 10),
			[41, 'Backquote'],
			[43, 'Backslash'],
			[57, 'Space'],
			[86, 'IntlBackslash']
		]);
	})();
	const KCM_LEVELS = Object.freeze({
		base: 0,
		shift: 1,
		ralt: 2,
		'ralt+shift': 3,
		'shift+ralt': 3
	});

	/** What a value of a .kcm types: a character, a dead key for a combining accent, or nothing. */
	function kcmValue(raw) {
		const quoted = /^'(\\u[0-9a-fA-F]{4}|\\.|[^'\\])'/.exec(raw);
		if (!quoted) return null;
		const value = quoted[1];
		if (value.startsWith('\\u')) return String.fromCharCode(parseInt(value.slice(2), 16));
		if (value[0] !== '\\') return value;
		return { n: '\n', t: '\t' }[value[1]] || value[1];
	}

	/** The physical key of a name, once « map key » renamed some. */
	function kcmCode(name, named) {
		if (named.has(name)) return named.get(name);
		if (/^[A-Z]$/.test(name)) return `Key${name}`;
		return /^\d$/.test(name) ? `Digit${name}` : KCM_KEYS[name];
	}

	/** The levels one key says: [level, value] for each of its states a layout has. */
	const kcmLevels = (body) =>
		[...body.matchAll(/^\s*([\w+, ]+?)\s*:\s*(.*)$/gm)].flatMap(([, states, raw]) =>
			states
				.split(',')
				.map((state) => [KCM_LEVELS[state.trim()], kcmValue(raw)])
				.filter(([level, value]) => level !== undefined && value !== null)
		);

	/** Reads a key character map of Android (.kcm). */
	function fromKcm(text, label) {
		const result = start('android_kcm', slug(label || 'Android'), label || 'Android');
		const marks = new Map(
			Object.entries(LAYOUT_FORMATS.ACCENTS).map(([name, mark]) => [mark, name])
		);
		const accents = new Map();
		const plain = text.replace(/\r/g, '').replace(/^\s*#.*$/gm, '');
		const named = new Map();
		for (const [, number, name] of plain.matchAll(/^\s*map\s+key\s+(\d+)\s+(\w+)/gm)) {
			const code = KCM_NUMBERS.get(Number(number));
			if (code) named.set(name, code);
			else result.unmapped.push({ what: 'key', detail: `${number} ${name}` });
		}
		for (const [, name, body] of plain.matchAll(/^\s*key\s+(\w+)\s*\{([^]*?)^\s*\}/gm)) {
			const code = kcmCode(name, named);
			const levels = kcmLevels(body);
			if (!code && levels.length > 0) result.unmapped.push({ what: 'key', detail: name });
			for (const [level, value] of code ? levels : []) {
				const accent = marks.get(value);
				if (accent) accents.set(`dead_${accent}`, accent);
				put(result, code, level, accent ? { dead: `dead_${accent}` } : value);
			}
		}
		complete(result.layout.rows, false);
		finishAccents(result, accents);
		return result;
	}

	LAYOUT_FORMATS.add({
		id: 'android_kcm',
		extensions: ['kcm'],
		is: (text) => /^\s*key\s+\w+\s*\{/m.test(text) && /^\s*(type|base|label)\b/m.test(text),
		read: fromKcm
	});

	// ===============================================
	// ======= 2/ Portable Keyboard Layout ===========
	// ===============================================

	// The shift states a layout names, by their number: Ctrl's own (2) types nothing.
	const PKL_LEVELS = Object.freeze({ 0: 0, 1: 1, 6: 2, 7: 3 });
	const PKL_STATES = '0:1:2:6:7';
	const PKL_DEAD = 'pkl_';

	/** The sections of an .ini, each a list of [name, value]. */
	function iniSections(text) {
		const sections = new Map();
		let section = null;
		for (const line of text.replace(/\r/g, '').split('\n')) {
			const head = /^\s*\[([^\]]+)\]\s*$/.exec(line);
			if (head) sections.set(head[1].toLowerCase(), (section = []));
			const pair = head || /^\s*;/.test(line) ? null : /^\s*([^=\s]+)\s*=\s?(.*)$/.exec(line);
			if (pair && section) section.push([pair[1], pair[2]]);
		}
		return sections;
	}

	/** What an entry types: its text, a dead key, or null for nothing and for a command. */
	function pklEntry(raw) {
		const value = raw.replace(/\s+;.*$/, '');
		if (value === '' || value === '--') return null;
		const dead = /^(?:dk|@)([0-9a-zA-Z_]+)$/.exec(value);
		if (dead) return { dead: `${PKL_DEAD}${dead[1]}` };
		if (value === '={space}' || value === '&spc') return ' ';
		if (Array.from(value).length === 1) return value;
		// A sign before several characters says how to send them: « % » and « $ » as text,
		// as they are without one; the others press keys or start something.
		if (/^[%$]/.test(value)) return value.slice(1);
		return /^[*=~@&#«]/.test(value) ? { command: value } : value;
	}

	/** Puts what a line of [layout] says on its key: its virtual key, its Caps Lock, then a column by state. */
	function pklKey(result, code, columns, states) {
		columns.slice(0, states.length).forEach((raw, i) => {
			const level = PKL_LEVELS[states[i]];
			if (level === undefined) return;
			const entry = pklEntry(raw.trim() || raw.slice(0, 1));
			if (entry && entry.command) result.unmapped.push({ what: 'special', detail: entry.command });
			else if (entry !== null) put(result, code, level, entry);
		});
	}

	/** What a dead key makes of each character, both by their numbers; « 0 » is the sign it types alone. */
	function pklDead(pairs) {
		const rules = {};
		for (const [from, to] of pairs) {
			const made = Number.parseInt(to, 10);
			if (!/^\d+$/.test(from) || !(made > 0)) continue;
			rules[from === '0' ? ' ' : String.fromCodePoint(Number(from))] ??= String.fromCodePoint(made);
		}
		return rules;
	}

	/** Reads a layout of the Portable Keyboard Layout (layout.ini). */
	function fromPkl(text, label, tools) {
		const sections = iniSections(text);
		const said = (section, key) => new Map(sections.get(section) || []).get(key);
		const name = said('informations', 'layoutname') || label || 'PKL';
		const result = start('pkl', slug(name), name);
		const states = (said('global', 'shiftstates') || PKL_STATES).trim().split(':');
		for (const [key, line] of sections.get('layout')) {
			const number = /^SC0?([0-9a-f]{2})$/i.exec(key);
			const code = number && tools.scancodes[number[1].toLowerCase()];
			const columns = line.split('\t').slice(2);
			if (code) pklKey(result, code, columns, states);
			else if (columns.length > 0) result.unmapped.push({ what: 'key', detail: key });
		}
		const { rows, dead } = result.layout;
		for (const [section, pairs] of sections) {
			const id = /^deadkey_?(\w+)$/.exec(section);
			if (id) dead[`${PKL_DEAD}${id[1]}`] = pklDead(pairs);
		}
		const used = Object.values(rows).flatMap((row) => row.map((cell) => cell && cell.dead));
		for (const id of new Set(used.filter((state) => state && !dead[state]))) {
			dead[id] = {};
			result.unmapped.push({ what: 'dead_key_rules', detail: id.slice(PKL_DEAD.length) });
		}
		return result;
	}

	LAYOUT_FORMATS.add({
		id: 'pkl',
		extensions: ['ini'],
		is: (text) => /^\s*\[layout\]\s*$/im.test(text) && /^\s*SC[0-9a-f]{2,3}\s*=/im.test(text),
		read: fromPkl
	});
})();
