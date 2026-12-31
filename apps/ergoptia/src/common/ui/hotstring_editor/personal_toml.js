// common/ui/hotstring_editor/personal_toml.js

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — Source of the Personal File
 * DESCRIPTION:
 * Reads personal_hotstrings.toml as records placed in its text, so an edit
 * replaces the lines it is about and leaves every other sign where it is. The
 * phones have no Lua writer: their page reads and writes the file with this.
 *
 * FEATURES & RATIONALE:
 * 1. Strict: a text that is no TOML gives null, as the writer of the computers
 *    refuses to edit it.
 * 2. A member of an inline table keeps its spelling, so a field this version
 *    does not know is written back as it was (« 1.0 » stays « 1.0 »).
 * ==============================================================================
 */

// Read by personal_file.js.
const PERSONAL_TOML = (() => {
	'use strict';

	const BARE = /[A-Za-z0-9_-]+/y;
	const SPACE = /[ \t]*/y;
	const BLANK = /(?:[ \t]|\r?\n|#[^\n]*)*/y;
	const TAIL = /[ \t]*(#[^\r\n]*)?(\r?\n|$)/y;
	const SCALAR = /[^\s,\]}#]+(?: \d{2}:[^\s,\]}#]+)?/y;
	const NUMBER =
		/^(?:[+-]?(?:0|[1-9](?:_?\d)*)(?:\.\d(?:_?\d)*)?(?:[eE][+-]?\d(?:_?\d)*)?|0x[\dA-Fa-f](?:_?[\dA-Fa-f])*|0o[0-7](?:_?[0-7])*|0b[01](?:_?[01])*)$/;
	const DATE = /^(?:\d{4}-\d{2}-\d{2}(?:[Tt ]\d{2}:\d{2}.*)?|\d{2}:\d{2}.*|[+-]?(?:inf|nan))$/;
	const ESCAPES = { b: '\b', t: '\t', n: '\n', f: '\f', r: '\r', '"': '"', '\\': '\\' };
	const UNICODE_DIGITS = { u: 4, U: 8 };

	/** What TOML allows nowhere: a sign that is not seen. */
	const UNSEEN = /[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]|\r(?!\n)/;

	class Refused extends Error {}

	const refuse = () => {
		throw new Refused();
	};

	/** A place in a text. */
	class Cursor {
		constructor(text) {
			this.text = text;
			this.at = 0;
		}

		/** Takes what a sticky pattern finds here, or null. */
		take(pattern) {
			pattern.lastIndex = this.at;
			const found = pattern.exec(this.text);
			if (found) this.at += found[0].length;
			return found;
		}

		is(token) {
			return this.text.startsWith(token, this.at);
		}

		expect(token) {
			if (!this.is(token)) refuse();
			this.at += token.length;
		}
	}

	function escaped(cursor) {
		const name = cursor.text[cursor.at++];
		const digits = UNICODE_DIGITS[name];
		if (!digits) return ESCAPES[name] ?? refuse();
		const hex = cursor.text.slice(cursor.at, cursor.at + digits);
		cursor.at += digits;
		const code = /^[\dA-Fa-f]+$/.test(hex) && hex.length === digits ? parseInt(hex, 16) : Infinity;
		if (code > 0x10ffff || (code >= 0xd800 && code <= 0xdfff)) refuse();
		return String.fromCodePoint(code);
	}

	/** What the next sign of a text stands for: a line cut by a « \\ » stands for nothing. */
	function piece(cursor, quote, isLong) {
		const sign = cursor.text[cursor.at++];
		if (sign !== '\\' || quote === "'") return sign;
		return isLong && cursor.take(/[ \t]*\r?\n\s*/y) ? '' : escaped(cursor);
	}

	function text(cursor, isName) {
		const quote = cursor.text[cursor.at];
		const isLong = !isName && cursor.is(quote.repeat(3));
		cursor.at += isLong ? 3 : 1;
		if (isLong) cursor.take(/\r?\n/y);
		let value = '';
		for (;;) {
			const sign = cursor.text[cursor.at];
			if (sign === undefined || (!isLong && sign === '\n')) refuse();
			if (sign === quote && (!isLong || cursor.is(quote.repeat(3)))) break;
			value += piece(cursor, quote, isLong);
		}
		if (!isLong) {
			cursor.at++;
			return value;
		}
		// Up to two quotes may touch the three that close.
		const quotes = cursor.take(quote === '"' ? /"{3,5}/y : /'{3,5}/y)[0];
		return value + quotes.slice(3);
	}

	/** The names of a path: « a."b c".d ». */
	function path(cursor) {
		const names = [];
		do {
			cursor.take(SPACE);
			const isQuoted = cursor.is('"') || cursor.is("'");
			names.push(isQuoted ? text(cursor, true) : (cursor.take(BARE) ?? refuse())[0]);
			cursor.take(SPACE);
		} while (cursor.take(/\./y));
		return names;
	}

	function list(cursor) {
		const values = [];
		cursor.expect('[');
		cursor.take(BLANK);
		while (!cursor.is(']')) {
			values.push(value(cursor).value);
			cursor.take(BLANK);
			if (!cursor.take(/,/y)) break;
			cursor.take(BLANK);
		}
		cursor.expect(']');
		return values;
	}

	/** The members of an inline table, each with its spelling. */
	function members(cursor) {
		const found = new Map();
		cursor.expect('{');
		cursor.take(SPACE);
		while (!cursor.is('}')) {
			const start = cursor.at;
			const names = path(cursor);
			cursor.expect('=');
			cursor.take(SPACE);
			const read = value(cursor);
			// « a.b = 1 » is kept whole under its first name.
			const name = names.length > 1 ? names.join('\0') : names[0];
			if (found.has(name)) refuse();
			found.set(name, { value: read.value, source: cursor.text.slice(start, cursor.at) });
			cursor.take(SPACE);
			if (!cursor.take(/,/y)) break;
			cursor.take(SPACE);
			if (cursor.is('}')) refuse();
		}
		cursor.expect('}');
		return found;
	}

	/** A value: a table is given with its members. */
	function value(cursor) {
		if (cursor.is('"') || cursor.is("'")) return { value: text(cursor, false) };
		if (cursor.is('[')) return { value: list(cursor) };
		if (cursor.is('{')) {
			const found = members(cursor);
			return {
				value: Object.fromEntries([...found].map(([name, member]) => [name, member.value])),
				members: found
			};
		}
		const word = (cursor.take(SCALAR) ?? refuse())[0];
		if (word === 'true' || word === 'false') return { value: word === 'true' };
		if (NUMBER.test(word)) return { value: Number(word.replaceAll('_', '')) };
		return DATE.test(word) ? { value: { date: word } } : refuse();
	}

	/** What follows a record on its line: its comment and its end. */
	function tail(cursor) {
		const found = cursor.take(TAIL) ?? refuse();
		return { comment: found[1] ?? '', eol: found[2] };
	}

	function header(cursor, start) {
		const isList = cursor.is('[[');
		const open = isList ? '[[' : '[';
		const shut = isList ? ']]' : ']';
		cursor.expect(open);
		const from = cursor.at;
		const names = path(cursor);
		const name = cursor.text.slice(from, cursor.at);
		cursor.expect(shut);
		return { kind: 'header', isList, path: names, name, start, ...tail(cursor), end: cursor.at };
	}

	function assignment(cursor, start) {
		const names = path(cursor);
		cursor.expect('=');
		cursor.take(SPACE);
		const from = cursor.at;
		const read = value(cursor);
		const to = cursor.at;
		return {
			kind: 'value',
			path: names,
			start,
			from,
			to,
			...read,
			...tail(cursor),
			end: cursor.at
		};
	}

	/** Refuses what a TOML file may not write twice. */
	function claimer() {
		const [tables, values] = [new Set(), new Set()];
		let place = [];
		const key = (names) => JSON.stringify(names);
		const counts = new Map();
		/** A path where each list of tables names its last one. */
		const placed = (names) =>
			names.flatMap((_, index) => {
				const count = counts.get(key(names.slice(0, index + 1)));
				return count ? [names[index], count] : [names[index]];
			});
		return (record) => {
			if (record.kind === 'header') {
				if (values.has(key(placed(record.path)))) refuse();
				if (record.isList) counts.set(key(record.path), (counts.get(key(record.path)) ?? 0) + 1);
				place = placed(record.path);
				if (tables.has(key(place))) refuse();
				tables.add(key(place));
				return;
			}
			const names = [...place, ...record.path];
			for (let length = place.length + 1; length < names.length; length++)
				if (values.has(key(names.slice(0, length)))) refuse();
			if (values.has(key(names)) || tables.has(key(names))) refuse();
			values.add(key(names));
		};
	}

	/**
	 * The records of a file, each with its place in the text.
	 * @param {string} source - The file.
	 * @returns {object[]|null} The records in order, or null when it is no TOML.
	 */
	function records(source) {
		if (UNSEEN.test(source)) return null;
		const cursor = new Cursor(source);
		const found = [];
		const claim = claimer();
		cursor.take(/\ufeff/y);
		try {
			for (;;) {
				cursor.take(BLANK);
				if (cursor.at >= source.length) return found;
				// The spaces before a record are its own.
				const start =
					source.lastIndexOf('\n', cursor.at - 1) + 1 || (source[0] === '\ufeff' ? 1 : 0);
				const record = cursor.is('[') ? header(cursor, start) : assignment(cursor, start);
				claim(record);
				found.push(record);
			}
		} catch (error) {
			if (error instanceof Refused) return null;
			throw error;
		}
	}

	/** A text between quotes. */
	function quoted(value) {
		const body = value.replace(/[\\"\u0000-\u001f\u007f]/g, (sign) => {
			const name = Object.keys(ESCAPES).find((each) => ESCAPES[each] === sign);
			if (name) return `\\${name}`;
			return `\\u${sign.charCodeAt(0).toString(16).toUpperCase().padStart(4, '0')}`;
		});
		return `"${body}"`;
	}

	/** The spelling of a value the editor writes: a text, a number, a yes or no, a list of texts. */
	function spelled(value) {
		if (typeof value === 'string') return quoted(value);
		return Array.isArray(value) ? `[${value.map(spelled).join(', ')}]` : String(value);
	}

	/** Whether a text is a path of names, as a section is named. */
	function isPath(name) {
		const cursor = new Cursor(name);
		try {
			path(cursor);
		} catch (error) {
			if (error instanceof Refused) return false;
			throw error;
		}
		return cursor.at === name.length;
	}

	return { records, spelled, isPath, names: (name) => path(new Cursor(name)) };
})();
