// packages/analysis/analyzer/src/common/readers/layout_formats_touch.js

/**
 * ==============================================================================
 * MODULE: Layouts Of Other Touch Keyboards
 * DESCRIPTION:
 * Reads the layouts people wrote for another keyboard of their phone: HeliBoard
 * and FlorisBoard (their JSON, and HeliBoard's one key a line), Unexpected
 * Keyboard and AnySoftKeyboard (their XML). Each reader joins the ones of
 * layout_formats.js, which this file is loaded after.
 *
 * FEATURES & RATIONALE:
 * 1. These files say rows, not physical keys: the three rows of letters go to
 *    the three rows of a computer from the left, a row of digits above them to
 *    the digits. The order and the rows of the phone stay as they were.
 * 2. What a key gives held down, or slid to a corner, becomes the signs of its
 *    long press (the result's held): a computer has no place for them, and says so.
 * 3. No DOM: a phone page, the site and the tests read the same XML the same way.
 * ==============================================================================
 */

(function () {
	'use strict';

	const { fail, start, put, slug, ROW_CODES } = LAYOUT_FORMATS.BUILD;
	const DIGITS =
		'Digit1 Digit2 Digit3 Digit4 Digit5 Digit6 Digit7 Digit8 Digit9 Digit0 Minus Equal'.split(' ');
	// A row that starts with one of these is the row of digits.
	const DIGIT = /^\p{Nd}$/u;

	/** The one capital of a text, or null when it has none or needs several signs. */
	function capital(text) {
		const upper = text.toLocaleUpperCase('en');
		return upper !== text && Array.from(upper).length === Array.from(text).length ? upper : null;
	}

	// What every touch keyboard has on its own: leaving it out loses nothing.
	const COMMON =
		/^(shift|capslock|backspace|delete|space|enter|action|@integer\/key_code_(shift|delete|enter))$/i;

	/**
	 * Lays rows of keys on a keyboard.
	 * @param {string} format - The format's name.
	 * @param {string} name - The layout's.
	 * @param {{text: string, shift: ?string, held: string[]}[][]} rows - Its keys that type.
	 * @param {{what: string, detail: string}[]} unmapped - What the reader left aside.
	 */
	function laid(format, name, rows, unmapped) {
		const result = start(format, slug(name), name);
		result.unmapped.push(...unmapped.filter(({ detail }) => !COMMON.test(detail)));
		const kept = rows.filter((row) => row.length > 0);
		const digits =
			kept.length > ROW_CODES.length && DIGIT.test(kept[0][0].text) ? [kept.shift()] : [];
		if (kept.length < ROW_CODES.length) fail('format_invalid', `${format} rows`);
		const held = {};
		const place = (row, codes) =>
			row.forEach((key, i) => {
				if (!codes[i]) {
					result.unmapped.push({ what: 'key', detail: key.text });
					return;
				}
				put(result, codes[i], 0, key.text);
				const shift = key.shift || capital(key.text);
				if (shift) put(result, codes[i], 1, shift);
				if (key.held.length > 0) held[codes[i]] = Array.from(new Set(key.held)).join(' ');
			});
		digits.forEach((row) => place(row, DIGITS));
		kept.slice(0, ROW_CODES.length).forEach((row, r) => place(row, ROW_CODES[r]));
		// What is below the letters is the row of the space bar: each keyboard has its own.
		for (const key of kept.slice(ROW_CODES.length).flat())
			if (key.text.trim() !== '') result.unmapped.push({ what: 'key', detail: key.text });
		put(result, 'Space', 0, ' ');
		if (Object.keys(held).length > 0) result.held = held;
		return result;
	}

	/** A sign a long press can hold: some text, with no space in it. */
	const sign = (text) => typeof text === 'string' && text !== '' && !/\s/.test(text);

	// =======================
	// ======= 1/ JSON =======
	// =======================

	// Which key a selector gives as the keyboard rests, and which one Shift gives.
	const FLORIS_REST = ['default', 'unshifted', 'lower', 'normal', 'ltr', 'alphabet'];
	const FLORIS_SHIFT = ['shiftedManual', 'shifted', 'upper', 'manualOrLocked'];

	/** The key a selector of HeliBoard or FlorisBoard gives, by the first name it has. */
	function florisPick(key, names) {
		if (!key || typeof key !== 'object') return null;
		if (!/_selector$/.test(key.$ || '')) return key;
		const name = names.find((one) => key[one]);
		return name ? florisPick(key[name], names) : null;
	}

	/** What a key types, or null for one that acts. */
	function florisText(key) {
		if (!key) return null;
		if (Array.isArray(key.codePoints)) return String.fromCodePoint(...key.codePoints);
		if (Number.isInteger(key.code) && key.code !== 0)
			return key.code > ' '.codePointAt(0) ? String.fromCodePoint(key.code) : null;
		return sign(key.label) ? key.label : null;
	}

	/** Reads the characters of HeliBoard or FlorisBoard: rows of keys, as JSON. */
	function fromFloris(text, name) {
		const rows = JSON.parse(text.replace(/^\s*\/\/.*$/gm, ''));
		const unmapped = [];
		const read = rows.map((row) =>
			row.flatMap((raw) => {
				const key = florisPick(raw, FLORIS_REST);
				const typed = florisText(key);
				if (typed === null) {
					const label = key && (key.label || key.code);
					if (label) unmapped.push({ what: 'special', detail: String(label) });
					return [];
				}
				const shifted = florisText(florisPick(raw, FLORIS_SHIFT));
				const popup = key.popup || {};
				const held = [popup.main, ...(popup.relevant || [])]
					.map((one) => florisText(florisPick(one, FLORIS_REST)))
					.filter(sign);
				return [{ text: typed, shift: shifted === typed ? null : shifted, held }];
			})
		);
		return laid('heliboard', name || 'HeliBoard', read, unmapped);
	}

	/** Whether a text is rows of keys as JSON; a damaged one is not read as something else. */
	function isFloris(text) {
		if (!/^\s*(\/\/.*\s+)*\[\s*(\/\/.*\s+)*\[/.test(text)) return false;
		try {
			const rows = JSON.parse(text.replace(/^\s*\/\/.*$/gm, ''));
			return rows.every(
				(row) => Array.isArray(row) && row.every((key) => key && typeof key === 'object')
			);
		} catch {
			return false;
		}
	}

	LAYOUT_FORMATS.add({ id: 'heliboard', extensions: ['json'], is: isFloris, read: fromFloris });

	// ==============================
	// ======= 2/ Plain lines =======
	// ==============================

	/** The rows of HeliBoard's simple format: a key a line, a blank line between two rows. */
	const simpleRows = (text) =>
		text
			.replace(/\r/g, '')
			.trim()
			.split(/\n[ \t]*\n+/)
			.map((row) => row.split('\n').map((line) => line.trim().split(/\s+/)));

	LAYOUT_FORMATS.add({
		id: 'heliboard_simple',
		extensions: ['txt'],
		// Three rows at least, of several keys each, every one a short text on its own line.
		is: (text) => {
			const rows = simpleRows(text);
			return (
				rows.length >= ROW_CODES.length &&
				rows.every((row) => row.length > 1 && row.every(([label]) => Array.from(label).length <= 3))
			);
		},
		read: (text, name) =>
			laid(
				'heliboard_simple',
				name || 'HeliBoard',
				simpleRows(text).map((row) =>
					row.map(([label, ...held]) => ({ text: label, shift: null, held }))
				),
				[]
			)
	});

	// ======================
	// ======= 3/ XML =======
	// ======================

	const ENTITIES = Object.freeze({ amp: '&', lt: '<', gt: '>', quot: '"', apos: "'" });

	/** A value of an attribute, its entities read. */
	const xmlText = (raw) =>
		raw.replace(/&(?:#x([0-9a-f]+)|#(\d+)|(\w+));/gi, (all, hex, number, name) => {
			if (hex) return String.fromCodePoint(parseInt(hex, 16));
			if (number) return String.fromCodePoint(Number(number));
			return ENTITIES[name] ?? all;
		});

	/** The opening tags of an XML text, in order: their names and attributes. */
	function xmlTags(text) {
		const out = [];
		const plain = text.replace(/<!--[^]*?-->/g, '');
		for (const [, name, inside] of plain.matchAll(
			/<([A-Za-z][\w:.-]*)((?:\s+[\w:.-]+\s*=\s*(?:"[^"]*"|'[^']*'))*)\s*\/?>/g
		)) {
			const attributes = {};
			for (const [, key, double, single] of inside.matchAll(
				/([\w:.-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')/g
			))
				attributes[key] = xmlText(double ?? single);
			out.push({ name, attributes });
		}
		return out;
	}

	/** Splits the keys of a document into its rows. */
	function xmlRows(tags, row, key) {
		const rows = [];
		for (const { name, attributes } of tags) {
			if (name === row) rows.push([]);
			else if (name === key && rows.length > 0) rows[rows.length - 1].push(attributes);
		}
		return rows;
	}

	// The corners and the sides of a key of Unexpected Keyboard, by both of their names.
	const UNEXPECTED_SIDES = [
		['key2', 'ne'],
		['key1', 'nw'],
		['key4', 'se'],
		['key3', 'sw'],
		['key7', 'n'],
		['key8', 's'],
		['key5', 'w'],
		['key6', 'e']
	];
	// A name of one of its functions: several plain letters, or a legend with what it does.
	const UNEXPECTED_NAME = /^(?:[a-z][a-z0-9_]+|.+:.+)$/;

	/** What a value of Unexpected Keyboard types; null for a function, undefined for nothing. */
	function unexpectedText(raw) {
		if (raw === undefined || raw === '' || raw.startsWith('loc ')) return undefined;
		const said = /^[^:]+:'((?:[^'\\]|\\.)*)'$/.exec(raw);
		if (said) return said[1].replace(/\\(.)/g, '$1');
		if (UNEXPECTED_NAME.test(raw)) return null;
		return raw.length > 1 ? raw.replace(/\\(.)/g, '$1') : raw;
	}

	/** Reads a layout of Unexpected Keyboard. */
	function fromUnexpected(text, label) {
		const tags = xmlTags(text);
		const board = tags.find(({ name }) => name === 'keyboard');
		const shifted = new Map(
			tags
				.filter(({ name }) => name === 'shift')
				.map(({ attributes }) => [attributes.a, attributes.b])
		);
		const unmapped = [];
		const typed = (value) => {
			const read = unexpectedText(value);
			if (read === null) unmapped.push({ what: 'special', detail: value });
			return read;
		};
		const rows = xmlRows(tags, 'row', 'key').map((row) =>
			row.flatMap((key) => {
				const middle = typed(key.c ?? key.key0);
				const held = UNEXPECTED_SIDES.map(([old, now]) => typed(key[now] ?? key[old])).filter(sign);
				if (!sign(middle)) {
					unmapped.push(...held.map((detail) => ({ what: 'key', detail })));
					return [];
				}
				return [{ text: middle, shift: shifted.get(middle) || null, held }];
			})
		);
		return laid(
			'unexpected_keyboard',
			board.attributes.name || label || 'Unexpected Keyboard',
			rows,
			unmapped
		);
	}

	LAYOUT_FORMATS.add({
		id: 'unexpected_keyboard',
		extensions: ['xml'],
		is: (text) =>
			/<keyboard[\s>]/.test(text) &&
			/<row[\s>/]/.test(text) &&
			/<key\s[^>]*\b(?:c|key0)\s*=/.test(text),
		read: fromUnexpected
	});

	/** A value of an Android resource: its \u escapes and its escaped signs read. */
	const resource = (raw) =>
		String(raw || '').replace(/\\(?:u([0-9a-fA-F]{4})|(.))/g, (all, hex, char) =>
			hex ? String.fromCharCode(parseInt(hex, 16)) : char
		);

	/** What the codes of a key of AnySoftKeyboard type: the first one; null for a function. */
	function softText(codes) {
		const first = String(codes || '').startsWith('\\u')
			? resource(codes)[0]
			: String(codes || '')
					.split(',')[0]
					.trim();
		if (/^\d{2,}$/.test(first))
			return Number(first) > ' '.codePointAt(0) ? String.fromCodePoint(Number(first)) : null;
		return Array.from(first).length === 1 ? first : null;
	}

	/** Reads a layout of AnySoftKeyboard. */
	function fromSoft(text, name) {
		const unmapped = [];
		const rows = xmlRows(xmlTags(text), 'Row', 'Key').map((row) =>
			row.flatMap((key) => {
				const typed = softText(key['android:codes']);
				if (typed === null) {
					unmapped.push({
						what: 'special',
						detail: String(key['android:keyLabel'] || key['android:codes'])
					});
					return [];
				}
				const held = Array.from(resource(key['android:popupCharacters'])).filter(sign);
				return [{ text: typed, shift: softText(key['ask:shiftedCodes']), held }];
			})
		);
		return laid('anysoftkeyboard', name || 'AnySoftKeyboard', rows, unmapped);
	}

	LAYOUT_FORMATS.add({
		id: 'anysoftkeyboard',
		extensions: ['xml'],
		is: (text) =>
			/<Keyboard[\s>]/.test(text) && /<Row[\s>]/.test(text) && /android:codes\s*=/.test(text),
		read: fromSoft
	});
})();
