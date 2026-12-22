// _shared/ui/hotstring_template_text.js

/**
 * ==============================================================================
 * MODULE: Hotstring Template Text Functions (JavaScript port)
 * DESCRIPTION:
 * The JavaScript twin of casing.lua, line_tools.lua, encodings.lua and
 * typography.lua in _shared/hotstrings/engine/template/: the functions of a
 * `{value|function}` pipeline that rewrite a text. hotstring_template.js owns the
 * parser and the pipeline and calls `create(registry)` here; the shared corpus
 * holds the three engines to one result.
 *
 * FEATURES & RATIONALE:
 * 1. Same rules as the Lua modules, whose headers explain them.
 * 2. Data (separators, entities, accent fold, quotes, spaces) comes from the
 *    registry, never from here.
 * 3. No DOM: HTML is read as text, so a preview never builds an element.
 * ==============================================================================
 */

'use strict';

// A classic script's top-level var is a global of the page (and of a vm context);
// the block keeps the rest of the file out of it.
// eslint-disable-next-line no-unused-vars
var HOTSTRING_TEMPLATE_TEXT;
{
	const chars = (text) => Array.from(text);
	const codepoint = (character) => character.codePointAt(0);
	const trim = (text) => text.replace(/^[ \t\r\n\f\v]+/, '').replace(/[ \t\r\n\f\v]+$/, '');
	const lines = (text) => text.replace(/\r\n/g, '\n').replace(/\r/g, '\n').split('\n');
	const isUpper = (character) => character.toLowerCase() !== character;
	const isLower = (character) => character.toUpperCase() !== character;
	const isLetter = (character) => isUpper(character) || isLower(character);
	const swapCase = (character) =>
		isUpper(character) ? character.toLowerCase() : character.toUpperCase();
	const isDigit = (character) => character >= '0' && character <= '9';
	const COMBINING = /^[\u0300-\u036f]$/;
	const SENTENCE_ENDS = '.!?…';

	// ====================================
	// ====================================
	// ======= 1/ Letter case =============
	// ====================================
	// ====================================

	/**
	 * The accent removal of a registry.
	 * @param {object} registry The template registry.
	 * @returns {(value: string) => string}
	 */
	function accentRemover(registry) {
		const fold = new Map();
		for (const [target, group] of Object.entries(registry.slug_fold)) {
			for (const character of chars(group)) fold.set(character, target);
		}
		function plainLetter(character, following) {
			if (fold.has(character)) return fold.get(character);
			const target = isUpper(character) ? fold.get(character.toLowerCase()) : undefined;
			if (target === undefined) return character;
			if (following !== undefined && isLower(following))
				return target[0].toUpperCase() + target.slice(1);
			return target.toUpperCase();
		}
		return (value) => {
			const list = chars(value);
			return list
				.map((character, index) =>
					COMBINING.test(character) ? '' : plainLetter(character, list[index + 1])
				)
				.join('');
		};
	}

	function startsWord(classes, index) {
		if (classes[index] !== 'upper') return false;
		return classes[index - 1] !== 'upper' || classes[index + 1] === 'other';
	}

	/** The splitter of a name into words, accents folded as a slug folds them. */
	function wordSplitter(registry, unaccent) {
		const isSeparator = (character) => {
			const code = codepoint(character);
			return registry.word_separators.some(([first, last]) => code >= first && code <= last);
		};
		const classOf = (character) => {
			if (isSeparator(character)) return 'separator';
			return isUpper(character) ? 'upper' : 'other';
		};
		return (value) => {
			const list = chars(unaccent(value));
			const classes = list.map(classOf);
			const out = [''];
			list.forEach((character, index) => {
				if (classes[index] === 'separator') out.push('');
				else {
					if (startsWord(classes, index)) out.push('');
					out[out.length - 1] += character;
				}
			});
			return out.filter((word) => word !== '');
		};
	}

	const lower = (word) => word.toLowerCase();
	const capitalWord = (word) => {
		const [first, ...rest] = chars(lower(word));
		return first.toUpperCase() + rest.join('');
	};

	function sentence(value) {
		let atStart = true;
		let pending = false;
		return chars(value.toLowerCase())
			.map((character) => {
				if (character === '\n' || character === '\r' || (pending && /^[ \t\f\v]$/.test(character)))
					atStart = true;
				else if (SENTENCE_ENDS.includes(character)) pending = true;
				else if (isLetter(character) || isDigit(character)) {
					const shown = atStart ? character.toUpperCase() : character;
					atStart = false;
					pending = false;
					return shown;
				}
				return character;
			})
			.join('');
	}

	/** The case functions of a registry. */
	function caseFilters(registry, unaccent) {
		const words = wordSplitter(registry, unaccent);
		const join = (separator, transform) => (_, value) =>
			words(value).map(transform).join(separator);
		return {
			sentence: (_, value) => sentence(value),
			swap_case: (_, value) => chars(value).map(swapCase).join(''),
			unaccent: (_, value) => unaccent(value),
			snake: join('_', lower),
			kebab: join('-', lower),
			constant: join('_', (word) => word.toUpperCase()),
			pascal: join('', capitalWord),
			camel: join('', (word, index) => (index === 0 ? lower(word) : capitalWord(word)))
		};
	}

	// ====================================
	// ====================================
	// ======= 2/ Lines ===================
	// ====================================
	// ====================================

	/** The lines of a text and its final line break, if any. */
	function bodyLines(value) {
		const list = lines(value);
		const ending = list.length > 1 && list[list.length - 1] === '' ? '\n' : '';
		return { list: ending ? list.slice(0, -1) : list, ending };
	}

	const isBlank = (line) => trim(line) === '';

	/** Code point order, which `<` on UTF-16 strings is not above U+FFFF. */
	function compareText(left, right) {
		const a = chars(left);
		const b = chars(right);
		const shared = Math.min(a.length, b.length);
		for (let index = 0; index < shared; index++) {
			if (a[index] !== b[index]) return codepoint(a[index]) - codepoint(b[index]);
		}
		return a.length - b.length;
	}

	function mapFilled(value, transform) {
		const { list, ending } = bodyLines(value);
		let count = 0;
		const out = list.map((line) => {
			if (isBlank(line)) return line;
			count++;
			return transform(line, count);
		});
		return out.join('\n') + ending;
	}

	/** @param {(text: string) => string} unaccent The accent removal of the registry. */
	function lineFilters(unaccent) {
		function sortLines(value, descending) {
			const { list, ending } = bodyLines(value);
			const direction = descending ? -1 : 1;
			const keyed = list.map((line) => ({ line, key: unaccent(line).toLowerCase() }));
			keyed.sort(
				(left, right) =>
					direction * (compareText(left.key, right.key) || compareText(left.line, right.line))
			);
			return keyed.map((entry) => entry.line).join('\n') + ending;
		}
		const rewriteAll = (value, transform) => {
			const { list, ending } = bodyLines(value);
			return transform(list).join('\n') + ending;
		};
		return {
			join_lines: (filter, value) =>
				lines(value)
					.filter((line) => !isBlank(line))
					.join(filter.text),
			sort_lines: (filter, value) => sortLines(value, filter.text === 'desc'),
			unique_lines: (_, value) => rewriteAll(value, (list) => [...new Set(list)]),
			number_lines: (filter, value) =>
				mapFilled(value, (line, count) => `${filter.n + count - 1}. ${line}`),
			bullet_lines: (filter, value) => mapFilled(value, (line) => `${filter.text} ${line}`),
			quote_lines: (_, value) =>
				rewriteAll(value, (list) => list.map((line) => (isBlank(line) ? '>' : `> ${line}`))),
			count_lines: (_, value) => String(value === '' ? 0 : bodyLines(value).list.length),
			count_words: (_, value) => String((value.match(/[^ \t\r\n\f\v]+/g) || []).length)
		};
	}

	// ====================================
	// ====================================
	// ======= 3/ Encodings ===============
	// ====================================
	// ====================================

	const PARAGRAPH_MARK = '\u0001';
	const BLOCK_MARK = '\u0002';
	const BREAK_MARK = '\u0003';
	const BREAK_MARKS = { paragraph: PARAGRAPH_MARK, block: BLOCK_MARK };
	const HIDDEN_ELEMENTS = ['script', 'style', 'head'];
	const BAD_BASE64 = { reason: 'bad_base64' };
	const JSON_ESCAPES = {
		'"': '\\"',
		'\\': '\\\\',
		'\b': '\\b',
		'\f': '\\f',
		'\n': '\\n',
		'\r': '\\r',
		'\t': '\\t'
	};

	/** Index of the `>` that ends the tag starting at `start`, quoted attributes respected. */
	function tagEnd(html, start) {
		let quote = '';
		for (let index = start + 1; index < html.length; index++) {
			const character = html[index];
			if (quote !== '') {
				if (character === quote) quote = '';
			} else if (character === '"' || character === "'") quote = character;
			else if (character === '>') return index;
		}
		return -1;
	}

	/** Drops an element and everything in it. */
	function withoutElement(html, name) {
		const opening = new RegExp(`<${name}[ \\t\\r\\n\\f\\v>/]`, 'gi');
		const closing = new RegExp(`</${name}[ \\t\\r\\n\\f\\v]*>`, 'gi');
		let out = '';
		let index = 0;
		for (;;) {
			opening.lastIndex = index;
			const opened = opening.exec(html);
			if (!opened) return out + html.slice(index);
			out += html.slice(index, opened.index);
			closing.lastIndex = opening.lastIndex;
			if (!closing.exec(html)) return out;
			index = closing.lastIndex;
		}
	}

	/** The character of a numeric entity body such as `#233`, or null. */
	function numericEntity(body) {
		const hex = /^#[xX]([0-9A-Fa-f]{1,6})$/.exec(body);
		const decimal = /^#(\d{1,7})$/.exec(body);
		if (!hex && !decimal) return null;
		const code = hex ? parseInt(hex[1], 16) : Number(decimal[1]);
		if (code === 0 || code > 0x10ffff || (code >= 0xd800 && code <= 0xdfff)) return null;
		return code === 0xa0 ? ' ' : String.fromCodePoint(code);
	}

	/** The line break a run of marks and spaces stands for. */
	function breakOf(run) {
		if (run.includes(PARAGRAPH_MARK)) return '\n\n';
		const count = run.split(BREAK_MARK).length - 1;
		return '\n'.repeat(Math.max(1, Math.min(2, count)));
	}

	/** @param {object} registry The template registry. */
	function htmlReader(registry) {
		const marks = new Map();
		for (const [kind, elements] of Object.entries(registry.html_breaks)) {
			for (const element of elements) marks.set(element, BREAK_MARKS[kind]);
		}

		function markOf(tag) {
			const found = /^<\/?([A-Za-z][A-Za-z0-9]*)/.exec(tag);
			if (!found) return '';
			const name = found[1].toLowerCase();
			if (name === 'br') return BREAK_MARK;
			if (name === 'td' || name === 'th') return tag[1] === '/' ? '\t' : '';
			return marks.get(name) || '';
		}

		function withoutTags(html) {
			const start = /<[A-Za-z/!?]/g;
			let out = '';
			let index = 0;
			for (;;) {
				start.lastIndex = index;
				const found = start.exec(html);
				if (!found) return out + html.slice(index);
				const first = found.index;
				let last;
				if (html.startsWith('<!--', first)) {
					const closed = html.indexOf('-->', first + 4);
					last = closed < 0 ? html.length - 1 : closed + 2;
				} else last = tagEnd(html, first);
				if (last < 0) return out + html.slice(index);
				out += html.slice(index, first) + markOf(html.slice(first, last + 1));
				index = last + 1;
			}
		}

		return (value) => {
			let html = value.replace(/[\u0001-\u0003]/g, '');
			for (const name of HIDDEN_ELEMENTS) html = withoutElement(html, name);
			const text = withoutTags(html.replace(/[ \t\r\n\f\v]+/g, ' '))
				.replace(/[ \t]*[\u0001-\u0003][ \t\u0001-\u0003]*/g, breakOf)
				.replace(/ +/g, ' ');
			const decoded = text.replace(/&(#?[A-Za-z0-9]+);/g, (whole, body) => {
				if (Object.prototype.hasOwnProperty.call(registry.html_entities, body))
					return registry.html_entities[body];
				const character = numericEntity(body);
				return character === null ? whole : character;
			});
			return trim(decoded);
		};
	}

	function base64(value) {
		let binary = '';
		for (const byte of new TextEncoder().encode(value)) binary += String.fromCharCode(byte);
		return btoa(binary);
	}

	function base64Decode(value) {
		const compact = value
			.replace(/[ \t\r\n\f\v]+/g, '')
			.replace(/-/g, '+')
			.replace(/_/g, '/');
		const parts = /^([A-Za-z0-9+/]*)(=*)$/.exec(compact);
		if (!parts || parts[1].length % 4 === 1 || (parts[2] !== '' && compact.length % 4 !== 0))
			return BAD_BASE64;
		const padded = parts[1] + '='.repeat((4 - (parts[1].length % 4)) % 4);
		if (parts[2] !== '' && padded !== compact) return BAD_BASE64;
		const binary = atob(padded);
		// Stray bits after the last byte would decode to the same text twice.
		if (btoa(binary) !== padded || binary.includes('\0')) return BAD_BASE64;
		const bytes = Uint8Array.from(binary, (character) => character.charCodeAt(0));
		try {
			return new TextDecoder('utf-8', { fatal: true, ignoreBOM: true }).decode(bytes);
		} catch (failure) {
			if (failure.name === 'TypeError') return BAD_BASE64;
			throw failure;
		}
	}

	const jsonEscape = (value) =>
		value.replace(
			/[\u0000-\u001f"\\]/g,
			(character) =>
				JSON_ESCAPES[character] || '\\u' + codepoint(character).toString(16).padStart(4, '0')
		);

	// ====================================
	// ====================================
	// ======= 4/ Typography ==============
	// ====================================
	// ====================================

	const SPACES = ' \u00a0\u202f\u2009';
	const HIGH_MARKS = { ';': 'high', '!': 'high', '?': 'high', ':': 'colon' };
	const CLOSERS = '»)]”"’\'…';
	const isSpace = (character) => character !== undefined && SPACES.includes(character);
	const isBreak = (character) => character === '\n' || character === '\r';
	const isDoubled = (character) => character === '!' || character === '?';

	/** Pairs the straight double quotes of each line; an odd count is left alone. */
	function pairQuotes(list) {
		let start = 0;
		while (start < list.length) {
			const places = [];
			let stop = start;
			while (stop < list.length && !isBreak(list[stop])) {
				if (list[stop] === '"') places.push(stop);
				stop++;
			}
			if (places.length % 2 === 0)
				places.forEach((place, order) => (list[place] = order % 2 === 0 ? '«' : '»'));
			start = stop + 1;
		}
	}

	function curlApostrophes(list) {
		for (let index = 1; index < list.length - 1; index++) {
			const following = list[index + 1];
			if (
				list[index] === "'" &&
				isLetter(list[index - 1]) &&
				(isLetter(following) || following === '«')
			)
				list[index] = '’';
		}
	}

	/** Whether a high mark at an index ends a word, so it takes a space before it. */
	function isPunctuation(list, index) {
		const following = list[index + 1];
		if (following === undefined || isSpace(following) || isBreak(following) || following === '\t')
			return true;
		return isDoubled(list[index]) && (isDoubled(following) || CLOSERS.includes(following));
	}

	const dropSpaces = (out) => {
		while (isSpace(out[out.length - 1])) out.pop();
	};

	/** Puts the space a high mark needs before it. */
	function spaceMark(out, mark, spaces) {
		let kept = out.length;
		while (kept > 0 && isSpace(out[kept - 1])) kept--;
		const before = out[kept - 1];
		if (before === undefined || isBreak(before) || before === '\t') return;
		out.length = kept;
		if (!'([¿¡'.includes(before) && !isDoubled(before)) out.push(spaces[HIGH_MARKS[mark]]);
	}

	function frenchTypography(value, spaces) {
		const list = chars(value.split('...').join('…'));
		pairQuotes(list);
		curlApostrophes(list);
		const out = [];
		for (let index = 0; index < list.length; index++) {
			const character = list[index];
			if (HIGH_MARKS[character] && isPunctuation(list, index)) spaceMark(out, character, spaces);
			else if (character === '»') {
				dropSpaces(out);
				out.push(spaces.quotes);
			} else if (
				'%€$£¥‰°'.includes(character) &&
				isSpace(out[out.length - 1]) &&
				isDigit(out[out.length - 2] || '')
			)
				out[out.length - 1] = spaces.units;
			out.push(character);
			if (character === '«') {
				while (isSpace(list[index + 1])) index++;
				out.push(spaces.quotes);
			}
		}
		return out.join('');
	}

	/**
	 * The text functions over a registry.
	 * @param {object} registry The template registry.
	 * @returns {{unaccent: (text: string) => string, filters: Record<string,
	 *   (filter: object, value: string) => string|{reason: string}>}} Each function
	 *   returns the new text, or a refusal.
	 */
	function create(registry) {
		const unaccent = accentRemover(registry);
		const stripHtml = htmlReader(registry);
		return Object.freeze({
			unaccent,
			filters: Object.freeze({
				...caseFilters(registry, unaccent),
				...lineFilters(unaccent),
				strip_html: (_, value) => stripHtml(value),
				base64: (_, value) => base64(value),
				base64_decode: (_, value) => base64Decode(value),
				json_escape: (_, value) => jsonEscape(value),
				digits: (_, value) => value.replace(/[^0-9]/g, ''),
				quote: (filter, value) => {
					const [open, close] = registry.quote_styles[filter.text];
					return open + value + close;
				},
				french_typography: (_, value) => frenchTypography(value, registry.french_spaces)
			})
		});
	}

	HOTSTRING_TEMPLATE_TEXT = Object.freeze({ create });
}

// Node (tests) reads the module through a vm context or require().
if (typeof module !== 'undefined' && module.exports) module.exports = HOTSTRING_TEMPLATE_TEXT;
