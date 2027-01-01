// packages/analysis/analyzer/src/common/readers/pdf_text.js

/**
 * ==============================================================================
 * MODULE: PDF Text Reader
 * DESCRIPTION:
 * Reads the text of a PDF in the page, never uploading it, so the Comparer
 * can analyse a layout on it (corpus_files.js readText). No library: the
 * page already inflates .docx and .odt archives with the browser's
 * DecompressionStream, and a PDF's text sits in deflated content streams.
 *
 * FEATURES & RATIONALE:
 * 1. Objects, including those packed in object streams (PDF 1.5), and
 *    FlateDecode streams; a stream with another filter (an image) is skipped.
 * 2. Each page's fonts, inherited from its parents: a ToUnicode map gives the
 *    characters of its codes (LibreOffice, Word, Chrome's Skia write one); a
 *    simple font without one reads its bytes as Windows-1252.
 * 3. The text operators (Tj, TJ, ', ") in page order. The pen is followed
 *    with each font's glyph widths: a move to another baseline starts a new
 *    line, a move past the end of the text shown is a space, and a move within
 *    a word (Chrome places each glyph run apart) is nothing.
 * 4. Fail fast: an encrypted file (pdf_encrypted), a file that is not a PDF
 *    or cannot be parsed (file_unreadable), or one that holds no text, such
 *    as a scan (pdf_no_text), is refused with its code.
 * 5. One stage per rule, each published on the returned object: the lexer, the
 *    dictionary reader, the CMap and glyph widths, the pen, and the text tidy.
 *    A mutation is otherwise only visible through a whole document, so each
 *    rule is pinned on its own input by the harness (suite 27).
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page.
// eslint-disable-next-line no-unused-vars
var LAYOUT_ANALYSIS_PDF = (function () {
	'use strict';

	// A TJ gap wider than this many thousandths of an em reads as a space.
	const SPACE_GAP = 200;
	// A pen move past the text shown wider than this share of the font size is a space.
	const WORD_GAP = 0.2;
	// A pen move back past this share of the font size starts a new line.
	const BACK_GAP = 2;
	// A baseline move larger than this share of the font size is a new line.
	const LINE_GAP = 0.5;
	// How deep page trees and nested Form XObjects are followed.
	const MAX_DEPTH = 32;
	// The glyph width a font that states none is read with, in thousandths of an em.
	const DEFAULT_WIDTH = 1000;
	// The bytes binary() turns into characters at a time, under the stack limit.
	const BYTE_CHUNK = 0x8000;
	// The bytes of one code of a Type0 font whose CMap states no width.
	const TYPE0_WIDTH = 2;
	// The most codes one /W range or one CMap range may expand to.
	const MAX_RANGE = 0x10000;
	const LIGATURES = ['ff', 'fi', 'fl', 'ffi', 'ffl', 'st', 'st'];
	const CP1252_HIGH = '€\u0081‚ƒ„…†‡ˆ‰Š‹Œ\u008dŽ\u008f\u0090‘’“”•–—˜™š›œ\u009džŸ';
	// The PDF's whitespace characters, which separate two tokens.
	const WHITE = ' \t\n\r\f\0';
	// The PDF's delimiters, which end a keyword or a name.
	const DELIMITERS = '()<>[]{}/%';
	const HEX_DIGITS = '0123456789abcdefABCDEF';
	// The two keywords that bound a stream's bytes.
	const STREAM = 'stream';
	const END_STREAM = 'endstream';

	/** A rejection the page localizes. */
	const failure = (code) => Object.assign(new Error(code), { code });

	// ======================
	// ======= Bytes ========
	// ======================

	/**
	 * One character per byte: the PDF's own encoding of its structure, whose
	 * character offsets a byte index can be compared with.
	 * @param {Uint8Array} bytes
	 * @returns {string}
	 */
	function binary(bytes) {
		let out = '';
		for (let at = 0; bytes[at] !== undefined; at += BYTE_CHUNK)
			out += String.fromCharCode.apply(null, bytes.subarray(at, at + BYTE_CHUNK));
		return out;
	}

	/**
	 * Inflates a FlateDecode stream.
	 * @param {Uint8Array} bytes
	 * @returns {Promise<Uint8Array>}
	 */
	async function inflate(bytes) {
		if (typeof DecompressionStream !== 'function') throw failure('file_unreadable');
		const stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream('deflate'));
		return new Uint8Array(await new Response(stream).arrayBuffer());
	}

	// ======================
	// ======= Lexer ========
	// ======================

	/** Whether a character is an octal digit. */
	const isOctal = (c) => c >= '0' && c <= '7';

	/** Whether a character separates two tokens in the PDF's syntax. */
	const isWhite = (c) => WHITE.includes(c);

	/** Whether a character ends a keyword or a name in the PDF's syntax. */
	const isDelimiter = (c) => DELIMITERS.includes(c);

	/**
	 * Whether a keyword is a PDF number: one or more digits, one optional
	 * leading sign and one optional point.
	 * @param {string} word
	 * @returns {boolean}
	 */
	function isNumberText(word) {
		let digits = 0;
		for (let at = 0; at < word.length; at++) {
			const c = word[at];
			if (c >= '0' && c <= '9') digits++;
			else if (c === '-' || c === '+') {
				if (at > 0) return false;
			} else if (c !== '.') return false;
		}
		return digits > 0;
	}

	/**
	 * The bytes a hexadecimal string's digits spell; an odd last digit keeps its
	 * high nibble, the way a PDF reader pads it.
	 * @param {string} hex
	 * @returns {Uint8Array}
	 */
	function hexBytes(hex) {
		let digits = '';
		for (const c of hex) if (HEX_DIGITS.includes(c)) digits += c;
		const bytes = [];
		for (let at = 0; at < digits.length; at += 2) {
			const pair = digits.slice(at, at + 2);
			bytes.push(parseInt(pair.length === 1 ? `${pair}0` : pair, 16));
		}
		return new Uint8Array(bytes);
	}

	/**
	 * The bytes of a literal string « ( ) » from `at` (after the paren), and
	 * the offset just past its closing paren.
	 * @param {string} text
	 * @param {number} at
	 * @returns {{bytes: Uint8Array, end: number}}
	 */
	function literal(text, at) {
		const bytes = [];
		const escapes = { n: 10, r: 13, t: 9, b: 8, f: 12, '(': 40, ')': 41, '\\': 92 };
		let depth = 1;
		let i = at;
		while (i < text.length) {
			const c = text[i];
			if (c === '\\') {
				const next = text[i + 1];
				if (next in escapes) {
					bytes.push(escapes[next]);
					i += 2;
				} else if (isOctal(next)) {
					let octal = '';
					while (octal.length < 3 && isOctal(text[i + 1 + octal.length]))
						octal += text[i + 1 + octal.length];
					bytes.push(parseInt(octal, 8) & 0xff);
					i += 1 + octal.length;
				} else if (next === '\r' || next === '\n') {
					i += next === '\r' && text[i + 2] === '\n' ? 3 : 2;
				} else i += 1;
				continue;
			}
			if (c === '(') depth++;
			if (c === ')' && --depth === 0) return { bytes: new Uint8Array(bytes), end: i + 1 };
			bytes.push(c.charCodeAt(0) & 0xff);
			i++;
		}
		return { bytes: new Uint8Array(bytes), end: i };
	}

	/**
	 * The tokens of a PDF syntax text, in order, each with the offsets where it
	 * starts and ends: a number, a name without its slash, a string's bytes, an
	 * array or dictionary delimiter, or a keyword.
	 * @param {string} text
	 * @returns {Array<object>}
	 */
	function tokenize(text) {
		const tokens = [];
		let at = 0;
		while (at < text.length) {
			const c = text[at];
			if (isWhite(c)) {
				at++;
			} else if (c === '%') {
				while (text[at] !== undefined && text[at] !== '\n' && text[at] !== '\r') at++;
			} else if (c === '(') {
				const read = literal(text, at + 1);
				tokens.push({ type: 'string', bytes: read.bytes });
				at = read.end;
			} else if (c === '<' && text[at + 1] === '<') {
				tokens.push({ type: 'dict', open: true });
				at += 2;
			} else if (c === '<') {
				const close = text.indexOf('>', at);
				const end = close === -1 ? text.length : close;
				tokens.push({ type: 'string', bytes: hexBytes(text.slice(at + 1, end)) });
				at = end + 1;
			} else if (c === '>' && text[at + 1] === '>') {
				tokens.push({ type: 'dict', open: false });
				at += 2;
			} else if (c === '[' || c === ']') {
				tokens.push({ type: 'array', open: c === '[' });
				at++;
			} else if (c === '/') {
				let end = at + 1;
				while (text[end] !== undefined && !isWhite(text[end]) && !isDelimiter(text[end])) end++;
				tokens.push({ type: 'name', value: text.slice(at + 1, end) });
				at = end;
			} else if (isDelimiter(c)) {
				// A lone « > », a brace or an unbalanced paren: nothing to read.
				at++;
			} else {
				let end = at;
				while (text[end] !== undefined && !isWhite(text[end]) && !isDelimiter(text[end])) end++;
				const word = text.slice(at, end);
				if (isNumberText(word)) tokens.push({ type: 'number', value: Number(word) });
				else tokens.push({ type: 'keyword', value: word });
				at = end;
			}
		}
		return tokens;
	}

	// ======================
	// ======= Values =======
	// ======================

	/**
	 * The object a reference names. Only a reference names one, and no object is
	 * stored under an undefined id, so a value that is not a reference names
	 * nothing.
	 * @param {object} value
	 * @param {Map<number, object>} all
	 * @returns {object|undefined}
	 */
	const resolve = (value, all) => (value ? all.get(value.ref) : undefined);

	/** A value's number, or NaN when it is not a number. */
	const numberOf = (value) => (value && value.number !== undefined ? value.number : NaN);

	/** Whether a value is the name `name`. */
	const isName = (value, name) => Boolean(value) && value.name === name;

	/**
	 * The entries of a value that is a dictionary or a reference to one.
	 * @param {object} value
	 * @param {Map<number, object>} all
	 * @returns {Map<string, object>|null}
	 */
	function dictOf(value, all) {
		if (!value) return null;
		const target = value.ref !== undefined ? all.get(value.ref) : value;
		return target && target.dict ? target.dict : null;
	}

	/** The number a code's bytes spell. */
	const codeOf = (bytes) => {
		let code = 0;
		for (const byte of bytes) code = code * 256 + byte;
		return code;
	};

	/**
	 * The value that starts at token index `at`, and the index just after it.
	 * A number followed by « gen R » is a reference; a name keeps its value.
	 * @param {Array<object>} tokens
	 * @param {number} at
	 * @returns {{value: object, next: number}}
	 */
	function parseValue(tokens, at) {
		const token = tokens[at];
		if (!token) return { value: null, next: at };
		if (token.type === 'array' && token.open) {
			const array = [];
			let k = at + 1;
			while (k < tokens.length && !(tokens[k].type === 'array' && !tokens[k].open)) {
				const read = parseValue(tokens, k);
				array.push(read.value);
				k = read.next;
			}
			return { value: { array }, next: k + 1 };
		}
		if (token.type === 'dict') {
			// A closing bracket is no dictionary, and holds no value.
			if (!token.open) return { value: { keyword: token.value }, next: at + 1 };
			const dict = new Map();
			let k = at + 1;
			while (k < tokens.length && !(tokens[k].type === 'dict' && !tokens[k].open)) {
				const key = tokens[k];
				const read = parseValue(tokens, k + 1);
				if (key.type === 'name') dict.set(key.value, read.value);
				k = read.next;
			}
			return { value: { dict }, next: k + 1 };
		}
		if (token.type === 'number') {
			const generation = tokens[at + 1];
			const keyword = tokens[at + 2];
			if (generation && generation.type === 'number' && isKeyword(keyword, 'R'))
				return { value: { ref: token.value }, next: at + 3 };
			return { value: { number: token.value }, next: at + 1 };
		}
		if (token.type === 'name') return { value: { name: token.value }, next: at + 1 };
		if (token.type === 'string') return { value: { string: token.bytes }, next: at + 1 };
		return { value: { keyword: token.value }, next: at + 1 };
	}

	/** Whether a token is the keyword `value`. */
	const isKeyword = (token, value) =>
		token !== undefined && token.type === 'keyword' && token.value === value;

	/**
	 * A dictionary's entries, parsed from the text of an object.
	 * @param {string} text - The object's text, from « obj » to its stream or endobj.
	 * @returns {Map<string, object>}
	 */
	function dictionary(text) {
		const read = parseValue(tokenize(text), 0);
		return read.value && read.value.dict ? read.value.dict : new Map();
	}

	// ======================
	// ======= Objects ======
	// ======================

	/**
	 * Every object of the file: its parsed dictionary and, for a stream, its
	 * decoded bytes (null when its filter is not FlateDecode).
	 * @param {Uint8Array} bytes
	 * @param {string} text
	 * @returns {Promise<Map<number, {dict: Map<string, object>, data: Uint8Array|null}>>}
	 */
	async function objects(bytes, text) {
		const out = new Map();
		const pattern = /(\d+)\s+(\d+)\s+obj\b/g;
		let match;
		while ((match = pattern.exec(text))) {
			const id = Number(match[1]);
			const at = pattern.lastIndex;
			const end = text.indexOf('endobj', at);
			if (end === -1) throw failure('file_unreadable');
			// The object's own text, so nothing past its endobj can be its body.
			const body = text.slice(at, end);
			const streamAt = body.indexOf(STREAM);
			if (streamAt === -1) {
				out.set(id, { dict: dictionary(body), data: null });
				continue;
			}
			let dataAt = at + streamAt + STREAM.length;
			if (text[dataAt] === '\r') dataAt++;
			if (text[dataAt] === '\n') dataAt++;
			let dataEnd = text.lastIndexOf(END_STREAM, end);
			if (dataEnd < dataAt) throw failure('file_unreadable');
			while (text[dataEnd - 1] === '\n' || text[dataEnd - 1] === '\r') dataEnd--;
			const dict = dictionary(body);
			const filter = dict.get('Filter');
			const first = filter && filter.array ? filter.array[0] : filter;
			const name = first ? first.name : undefined;
			let data = null;
			if (!name) data = bytes.subarray(dataAt, dataEnd);
			else if (name === 'FlateDecode' && !dict.has('DecodeParms'))
				data = await inflate(bytes.subarray(dataAt, dataEnd)).catch(() => null);
			out.set(id, { dict, data });
		}
		// Objects packed in object streams: « id offset » pairs, then the objects.
		for (const object of [...out.values()]) {
			if (!object.data || !isName(object.dict.get('Type'), 'ObjStm')) continue;
			const body = binary(object.data);
			const count = numberOf(object.dict.get('N'));
			const first = numberOf(object.dict.get('First'));
			const header = body.slice(0, first).trim().split(/\s+/).map(Number);
			const offsets = header
				.filter((value, index) => index % 2 === 1)
				.map((offset) => first + offset);
			// The last object ends the stream.
			offsets.push(body.length);
			for (let k = 0; k < count; k++) {
				const id = header[2 * k];
				const from = offsets[k];
				const to = offsets[k + 1];
				if (!out.has(id)) out.set(id, { dict: dictionary(body.slice(from, to)), data: null });
			}
		}
		return out;
	}

	// ======================
	// ======= Fonts ========
	// ======================

	/**
	 * The values of a token slice, in order: the same values a dictionary holds.
	 * @param {Array<object>} tokens
	 * @returns {Array<object>}
	 */
	function valuesOf(tokens) {
		const values = [];
		for (let at = 0; at < tokens.length; ) {
			const read = parseValue(tokens, at);
			values.push(read.value);
			at = read.next;
		}
		return values;
	}

	/**
	 * A ToUnicode CMap: code (hex) → characters, and the byte length of a code.
	 * Its sections are the « begincodespacerange », « beginbfchar » and
	 * « beginbfrange » blocks a font writes; the values of each are read by the
	 * dictionary parser, so a range's target may be one string or an array.
	 * @param {string} text
	 * @returns {{map: Map<string, string>, width: number}}
	 */
	function cmap(text) {
		const map = new Map();
		const utf16 = (bytes) => {
			let out = '';
			for (let at = 0; at + 1 < bytes.length; at += 2)
				out += String.fromCharCode((bytes[at] << 8) | bytes[at + 1]);
			return out;
		};
		const hex = (bytes) => {
			let out = '';
			for (const byte of bytes) out += byte.toString(16).padStart(2, '0');
			return out;
		};
		// The tokens of each section, in the order the font writes them.
		const sections = [];
		let section = null;
		for (const token of tokenize(text)) {
			if (token.type === 'keyword') {
				section = { name: token.value, tokens: [] };
				sections.push(section);
			} else if (section) section.tokens.push(token);
		}
		let width = 0;
		for (const each of sections) {
			const values = valuesOf(each.tokens);
			if (each.name === 'begincodespacerange') {
				const first = values[0]?.string;
				if (first) width = first.length;
			} else if (each.name === 'beginbfchar') {
				for (let k = 0; k + 2 <= values.length; k += 2) {
					const code = values[k].string;
					const chars = values[k + 1].string;
					if (code && chars) {
						map.set(hex(code), utf16(chars));
						width = width || code.length;
					}
				}
			} else if (each.name === 'beginbfrange') {
				for (let k = 0; k + 2 < values.length; k += 3) {
					const low = values[k].string;
					const high = values[k + 1].string;
					const target = values[k + 2];
					if (!low || !high) continue;
					const digits = low.length * 2;
					const key = (code) => code.toString(16).padStart(digits, '0');
					const lowCode = codeOf(low);
					const highCode = codeOf(high);
					width = width || low.length;
					if (target.array) {
						target.array.forEach((value, index) =>
							map.set(key(lowCode + index), utf16(value.string || new Uint8Array(0)))
						);
					} else {
						const bytes = target.string || new Uint8Array(0);
						const prefix = utf16(bytes.slice(0, bytes.length - 2));
						// The code a sequential range counts from is the target's last two bytes.
						const base = codeOf(bytes) % 0x10000;
						for (let code = lowCode; code <= highCode && code - lowCode < MAX_RANGE; code++)
							map.set(key(code), prefix + String.fromCharCode(base + code - lowCode));
					}
				}
			}
		}
		return { map, width: width || 1 };
	}

	/**
	 * A font's glyph widths by code, in thousandths of an em: a simple font's
	 * /FirstChar and /Widths, a Type0 font's descendant /W and /DW.
	 * @param {{dict: Map<string, object>}} font
	 * @param {Map<number, object>} all
	 * @returns {{widths: Map<number, number>, fallback: number}}
	 */
	function fontWidths(font, all) {
		const widths = new Map();
		let fallback = DEFAULT_WIDTH;
		if (isName(font.dict.get('Subtype'), 'Type0')) {
			const kids = font.dict.get('DescendantFonts');
			const descendant = kids && kids.array ? resolve(kids.array[0], all) : undefined;
			if (!descendant) return { widths, fallback };
			const dw = descendant.dict.get('DW');
			if (dw) fallback = numberOf(dw);
			const w = descendant.dict.get('W');
			if (w && w.array) {
				const items = w.array;
				for (let k = 0; k + 1 < items.length; k += items[k + 1].array ? 2 : 3) {
					const first = numberOf(items[k]);
					const next = items[k + 1];
					if (next.array) {
						for (let step = 0; step < next.array.length; step++)
							widths.set(first + step, numberOf(next.array[step]));
					} else {
						for (let code = first; code - first <= MAX_RANGE && code <= numberOf(next); code++)
							widths.set(code, numberOf(items[k + 2]));
					}
				}
			}
			return { widths, fallback };
		}
		const firstChar = font.dict.get('FirstChar');
		const base = firstChar ? numberOf(firstChar) : 0;
		const list = font.dict.get('Widths');
		if (list && list.array)
			for (let k = 0; k < list.array.length; k++) widths.set(base + k, numberOf(list.array[k]));
		const missing = font.dict.get('MissingWidth');
		return { widths, fallback: missing ? numberOf(missing) : fallback };
	}

	/**
	 * One font of a resource dictionary: its character map and glyph widths.
	 * @param {{dict: Map<string, object>, data: Uint8Array|null}} font
	 * @param {Map<number, object>} all
	 * @returns {{map: Map<string, string>|null, width: number, widths: Map<number, number>, fallback: number}}
	 */
	function readFont(font, all) {
		const unicode = resolve(font.dict.get('ToUnicode'), all);
		const read =
			unicode && unicode.data
				? cmap(binary(unicode.data))
				: { map: null, width: isName(font.dict.get('Subtype'), 'Type0') ? TYPE0_WIDTH : 1 };
		return Object.assign(read, fontWidths(font, all));
	}

	/**
	 * What a content stream draws with: the fonts and Form XObjects of its
	 * resource dictionaries, the nearest first (a page's own, then its parents').
	 * @param {Array<Map<string, object>>} dicts - Parsed resource dictionaries.
	 * @param {Map<number, object>} all
	 * @returns {{fonts: Map<string, object>, forms: Map<string, object>}}
	 */
	function resources(dicts, all) {
		const fonts = new Map();
		const forms = new Map();
		for (const dict of dicts) {
			const fontDict = dictOf(dict.get('Font'), all);
			if (fontDict)
				for (const [name, value] of fontDict) {
					const font = resolve(value, all);
					if (font && !fonts.has(name)) fonts.set(name, readFont(font, all));
				}
			const xobjects = dictOf(dict.get('XObject'), all);
			if (xobjects)
				for (const [name, value] of xobjects) {
					const form = resolve(value, all);
					if (form && form.data && isName(form.dict.get('Subtype'), 'Form') && !forms.has(name))
						forms.set(name, form);
				}
		}
		return { fonts, forms };
	}

	/**
	 * A page's resource dictionaries: its own, then its parents' (inherited).
	 * @param {{dict: Map<string, object>}} page
	 * @param {Map<number, object>} all
	 * @returns {{fonts: Map<string, object>, forms: Map<string, object>}}
	 */
	function pageResources(page, all) {
		const dicts = [];
		for (let node = page, depth = 0; depth < MAX_DEPTH; depth++) {
			if (!node) break;
			const own = dictOf(node.dict.get('Resources'), all);
			if (own) dicts.push(own);
			node = resolve(node.dict.get('Parent'), all);
		}
		return resources(dicts, all);
	}

	/**
	 * The advance of a string's bytes in a font, in thousandths of an em.
	 * @param {Uint8Array} bytes
	 * @param {object|null} font
	 * @returns {number}
	 */
	function advance(bytes, font) {
		if (!font) return bytes.length * DEFAULT_WIDTH;
		let total = 0;
		for (let at = 0; at + font.width <= bytes.length; at += font.width) {
			let code = 0;
			for (let k = 0; k < font.width; k++) code = code * 256 + bytes[at + k];
			total += font.widths.has(code) ? font.widths.get(code) : font.fallback;
		}
		return total;
	}

	/**
	 * The characters of a string's bytes in a font: its CMap's characters, or
	 * the bytes themselves as Windows-1252 when it has none.
	 * @param {Uint8Array} bytes
	 * @param {object|null} font
	 * @returns {string}
	 */
	function decode(bytes, font) {
		if (!font || !font.map) {
			let plain = '';
			for (const byte of bytes)
				plain += byte >= 0x80 && byte < 0xa0 ? CP1252_HIGH[byte - 0x80] : String.fromCharCode(byte);
			return plain;
		}
		let out = '';
		for (let at = 0; at + font.width <= bytes.length; at += font.width) {
			let key = '';
			for (let k = 0; k < font.width; k++) key += bytes[at + k].toString(16).padStart(2, '0');
			const chars = font.map.get(key);
			if (chars !== undefined) out += chars;
		}
		return out;
	}

	// ==========================
	// ======= Content =========
	// ==========================

	/** The size of one em of a pen, in the page's units. */
	const em = (pen) => Math.abs(pen.size) || 1;

	/**
	 * The separator a move to (x, y) inserts after the text the pen shows: a
	 * move to another baseline starts a line, a move past the end of that text
	 * is a space, and a move back past two em starts a line too.
	 * @param {object} pen - Its endX, endY and size.
	 * @param {number} x - Where the move puts the next text.
	 * @param {number} y - Its baseline.
	 * @returns {string} '', ' ' or '\n'.
	 */
	function separator(pen, x, y) {
		if (!pen.shown) return '';
		if (Math.abs(y - pen.endY) > LINE_GAP * em(pen)) return '\n';
		if (x - pen.endX > WORD_GAP * em(pen)) return ' ';
		if (x < pen.endX - BACK_GAP * em(pen)) return '\n';
		return '';
	}

	/** A text that ends its line, so a drawn form keeps its own lines. */
	const endLine = (text) => (text === '' || text.endsWith('\n') ? text : `${text}\n`);

	/** The space that separates a word from the text before it. */
	const spaceBefore = (text) => (text === '' || isWhite(text[text.length - 1]) ? '' : ' ');

	/**
	 * The text a content stream shows, with what it draws with; a Form XObject
	 * it draws (Do) is read in place with its own resources.
	 * @param {Array<object>} tokens - The content stream's tokens.
	 * @param {{fonts: Map<string, object>, forms: Map<string, object>}} drawn
	 * @param {Map<number, object>} all
	 * @param {number} depth - How deep this stream sits in Form XObjects.
	 * @returns {string}
	 */
	function contentText(tokens, drawn, all, depth) {
		let out = '';
		let font = null;
		const pen = {
			// The text line matrix origin, its scale, size and leading.
			lineX: 0,
			lineY: 0,
			size: 1,
			leading: 0,
			// Where the text shown ends, and where a move put the next text.
			endX: 0,
			endY: 0,
			startX: null,
			startY: 0,
			shown: false
		};
		const operands = [];
		const itemOf = (value) => (value.string ? value.string : value.number);
		const moveTo = (x, y) => {
			pen.lineX = x;
			pen.lineY = y;
			pen.startX = x;
			pen.startY = y;
		};
		const show = (bytes) => {
			if (pen.startX !== null) {
				out += separator(pen, pen.startX, pen.startY);
				pen.endX = pen.startX;
				pen.endY = pen.startY;
				pen.startX = null;
			}
			out += decode(bytes, font);
			pen.endX += (advance(bytes, font) / 1000) * pen.size;
			pen.shown = true;
		};
		const showLast = () => {
			const value = operands[operands.length - 1];
			if (value instanceof Uint8Array) show(value);
		};
		const number = (back) => {
			const value = operands[operands.length - back];
			return typeof value === 'number' ? value : 0;
		};
		for (let at = 0; at < tokens.length; at++) {
			const token = tokens[at];
			if (token.type === 'number') operands.push(token.value);
			else if (token.type === 'name') operands.push(`/${token.value}`);
			else if (token.type === 'string') operands.push(token.bytes);
			else if (token.type === 'array' && token.open) {
				const read = parseValue(tokens, at);
				operands.push(read.value.array.map(itemOf));
				at = read.next - 1;
			} else {
				switch (token.value) {
					case 'Tf': {
						const name = operands.find((value) => typeof value === 'string');
						font = name ? drawn.fonts.get(name.slice(1)) || null : null;
						pen.size = number(1) || 1;
						break;
					}
					case 'TL':
						pen.leading = number(1) || 0;
						break;
					case 'BT':
						pen.lineX = 0;
						pen.lineY = 0;
						break;
					case 'Tm':
						moveTo(number(2), number(1));
						break;
					case 'Td':
						moveTo(pen.lineX + number(2), pen.lineY + number(1));
						break;
					case 'TD':
						pen.leading = -number(1);
						moveTo(pen.lineX + number(2), pen.lineY + number(1));
						break;
					case 'T*':
						moveTo(pen.lineX, pen.lineY - pen.leading);
						break;
					case 'Tj':
						showLast();
						break;
					case 'Do': {
						const name = operands.find((value) => typeof value === 'string');
						const form = name ? drawn.forms.get(name.slice(1)) : null;
						if (form && depth < MAX_DEPTH) {
							const own = dictOf(form.dict.get('Resources'), all);
							out = endLine(out);
							out += contentText(
								tokenize(binary(form.data)),
								own ? resources([own], all) : drawn,
								all,
								depth + 1
							);
							out = endLine(out);
						}
						break;
					}
					case "'":
					case '"':
						moveTo(pen.lineX, pen.lineY - pen.leading);
						showLast();
						break;
					case 'TJ': {
						const array = operands[operands.length - 1];
						if (Array.isArray(array))
							for (const item of array) {
								if (item instanceof Uint8Array) show(item);
								else if (typeof item === 'number') {
									pen.endX -= (item / 1000) * pen.size;
									if (item < -SPACE_GAP) out += spaceBefore(out);
								}
							}
						break;
					}
				}
				operands.length = 0;
			}
		}
		return out;
	}

	// ======================
	// ======= Text =========
	// ======================

	/**
	 * A text with its trailing blanks and its runs of blank lines tidied: no
	 * line keeps a trailing space or tab, no run of blank lines is longer than
	 * one line, and the text itself has no blank edge.
	 * @param {string} text
	 * @returns {string}
	 */
	function tidy(text) {
		const lines = [];
		for (const raw of text.split('\n')) {
			const line = raw.trimEnd();
			if (line === '' && lines[lines.length - 1] === '') continue;
			lines.push(line);
		}
		return lines.join('\n').trim();
	}

	/**
	 * A text with the typographic ligatures (ﬁ, ﬄ…) replaced by their letters,
	 * so a keyboard comparison counts them as the keys they stand for.
	 * @param {string} text
	 * @returns {string}
	 */
	function deLigature(text) {
		let out = '';
		for (const c of text)
			out += c >= '\ufb00' && c <= '\ufb06' ? LIGATURES[c.charCodeAt(0) - 0xfb00] : c;
		return out;
	}

	/**
	 * Whether a text holds a letter in any script: a PDF that only draws rules
	 * or digits has no text to compare.
	 * @param {string} text
	 * @returns {boolean}
	 */
	function hasLetter(text) {
		for (const c of text) if (c.toLowerCase() !== c.toUpperCase()) return true;
		return false;
	}

	/**
	 * Reads the text of a PDF.
	 * @param {ArrayBuffer} buffer - The file's bytes.
	 * @returns {Promise<string>} Its text, page after page.
	 * @throws {Error} pdf_encrypted, pdf_no_text or file_unreadable.
	 */
	async function read(buffer) {
		const bytes = new Uint8Array(buffer);
		const text = binary(bytes);
		if (!text.startsWith('%PDF-')) throw failure('file_unreadable');
		if (text.includes('/Encrypt')) throw failure('pdf_encrypted');
		const all = await objects(bytes, text);
		const pages = [...all.values()].filter((object) => isName(object.dict.get('Type'), 'Page'));
		// Page order: as the page tree lists them (Kids), else as stored.
		const pageIds = new Map([...all.entries()].map(([id, object]) => [object, id]));
		const order = [];
		const walk = (node, level) => {
			if (!node) return;
			if (level > MAX_DEPTH) return;
			if (isName(node.dict.get('Type'), 'Page')) {
				order.push(node);
				return;
			}
			const kids = node.dict.get('Kids');
			if (!kids || !kids.array) return;
			for (const kid of kids.array) walk(resolve(kid, all), level + 1);
		};
		const root = [...all.values()].find((object) => {
			return isName(object.dict.get('Type'), 'Pages') && !object.dict.has('Parent');
		});
		walk(root, 0);
		const sequence =
			order.length === pages.length ? order : pages.sort((a, b) => pageIds.get(a) - pageIds.get(b));
		const parts = [];
		for (const page of sequence) {
			const contents = page.dict.get('Contents');
			if (!contents) continue;
			const drawn = pageResources(page, all);
			const refs = contents.array ? contents.array : [contents];
			const text = refs
				.map((value) => resolve(value, all))
				.filter((stream) => stream?.data)
				.map((stream) => binary(stream.data))
				.join('\n');
			parts.push(contentText(tokenize(text), drawn, all, 0));
		}
		const out = tidy(deLigature(parts.join('\n')));
		if (!hasLetter(out)) throw failure('pdf_no_text');
		return out;
	}

	return {
		// The rules, published so the harness can pin each one on its own input.
		SPACE_GAP,
		WORD_GAP,
		BACK_GAP,
		LINE_GAP,
		MAX_DEPTH,
		DEFAULT_WIDTH,
		TYPE0_WIDTH,
		LIGATURES,
		CP1252_HIGH,
		binary,
		inflate,
		isWhite,
		isOctal,
		isDelimiter,
		isKeyword,
		isNumberText,
		hexBytes,
		literal,
		tokenize,
		resolve,
		numberOf,
		isName,
		dictOf,
		codeOf,
		parseValue,
		dictionary,
		objects,
		cmap,
		valuesOf,
		fontWidths,
		readFont,
		resources,
		pageResources,
		advance,
		decode,
		em,
		separator,
		endLine,
		spaceBefore,
		contentText,
		tidy,
		deLigature,
		hasLetter,
		read
	};
})();

// Node (tests) reads the module through a vm context or require().
if (typeof module !== 'undefined' && module.exports) module.exports = LAYOUT_ANALYSIS_PDF;
