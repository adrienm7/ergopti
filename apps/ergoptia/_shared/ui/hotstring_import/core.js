// _shared/ui/hotstring_import/core.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import Core
 * DESCRIPTION:
 * The one parser library that moves snippets from another text expander into
 * Ergoptia's personal hotstrings. The personal hotstrings editor loads it on
 * Windows, macOS and Linux (the editor's save path then writes the file, the
 * same on the three drivers), and the `npm run migrate` command line requires
 * it under Node, so there is one copy of every reader, never one per driver.
 *
 * FEATURES & RATIONALE:
 * 1. Registry: each source format registers a reader (adapters/*.js) with a
 *    detector and a parser; the catalogue of the tools themselves (names,
 *    extensions, default export folders) is data in
 *    _shared/hotstrings/data/import_sources.json.
 * 2. One intermediate model: a reader turns each snippet into an item
 *    (trigger, output built with the output builder, flags, category path) or
 *    a skipped record with a closed reason code; a line it cannot read is a
 *    warning and the rest of the file still imports.
 * 3. Output builder: text, Ergoptia variables, keys and the cursor become a
 *    plain output when nothing needs the template language and a `template =
 *    true` output otherwise; every template is compiled with the shared
 *    template engine and refused with its reason when it does not parse.
 * 4. Plan: every item is compared with the user's current hotstrings and with
 *    the items before it: new, duplicate (same trigger and output) or
 *    conflict (same trigger, other output), with the resolutions keep,
 *    replace and rename; folders become categories and reuse an existing
 *    category of the same name.
 * 5. Apply and undo: apply() returns the new model and the exact snapshot to
 *    put back, so the whole import is one undo step.
 * 6. Diagnostics: an unknown file gets a report of its structure only (kind,
 *    key paths, element names, column counts), never one of its values.
 *
 * No DOM, no fetch, no file system: the page and the command line hand the
 * bytes in. Contract: docs/design/hotstring-import.md.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var HOTSTRING_IMPORT = (function () {
	'use strict';

	// ====================================
	// ====================================
	// ======= 1/ Dependencies ============
	// ====================================
	// ====================================

	/**
	 * Reads a dependency the page loads as a classic script before this one
	 * (the command line loads the same scripts in the same order in a vm
	 * context, tools/lib/hotstring-import.cjs). A page's top-level const is no
	 * property of window, so each binding is read through its own typeof guard.
	 * @param {function(): *} read - Reads the binding, or undefined.
	 * @param {string} name - The binding, for the error.
	 * @returns {*} The module.
	 */
	function dependency(read, name) {
		const value = read();
		if (value === undefined) throw new Error(`hotstring import: the page must load ${name} first`);
		return value;
	}

	/* global jsyaml, fflate, HOTSTRING_IMPORT_SOURCES, HOTSTRING_TEMPLATE, HOTSTRING_TEMPLATE_REGISTRY */
	const deps = {
		yaml: () => dependency(() => (typeof jsyaml !== 'undefined' ? jsyaml : undefined), 'jsyaml'),
		zip: () => dependency(() => (typeof fflate !== 'undefined' ? fflate : undefined), 'fflate'),
		sources: () =>
			dependency(
				() =>
					typeof HOTSTRING_IMPORT_SOURCES !== 'undefined' ? HOTSTRING_IMPORT_SOURCES : undefined,
				'HOTSTRING_IMPORT_SOURCES'
			),
		template: () =>
			dependency(
				() => (typeof HOTSTRING_TEMPLATE !== 'undefined' ? HOTSTRING_TEMPLATE : undefined),
				'HOTSTRING_TEMPLATE'
			).create(
				dependency(
					() =>
						typeof HOTSTRING_TEMPLATE_REGISTRY !== 'undefined'
							? HOTSTRING_TEMPLATE_REGISTRY
							: undefined,
					'HOTSTRING_TEMPLATE_REGISTRY'
				)
			)
	};

	// ====================================
	// ====================================
	// ======= 2/ Closed vocabularies =====
	// ====================================
	// ====================================

	// Why an item is not imported. The page and the command line name each
	// code through the import.skip.* locale keys.
	const SKIP = Object.freeze({
		SCRIPT: 'script',
		FORM: 'form',
		IMAGE: 'image',
		REGEX: 'regex',
		NESTED_SNIPPET: 'nested_snippet',
		NO_TRIGGER: 'no_trigger',
		EMPTY_OUTPUT: 'empty_output',
		DISABLED: 'disabled',
		TEMPLATE_REFUSED: 'template_refused',
		UNSUPPORTED_VARIABLE: 'unsupported_variable',
		UNSUPPORTED_KIND: 'unsupported_kind'
	});

	// What a reader could not read, while the rest of the file imports.
	const WARN = Object.freeze({
		UNREADABLE_LINE: 'unreadable_line',
		UNREADABLE_ENTRY: 'unreadable_entry',
		STRAY_APOSTROPHE: 'stray_apostrophe',
		RICH_TEXT_FLATTENED: 'rich_text_flattened',
		ENCODING_REPLACED: 'encoding_replaced'
	});

	// A source token translated to an Ergoptia one that does not behave exactly
	// the same: the preview flags it so the user checks it.
	const LOOKALIKE = Object.freeze({
		DATE_TOKEN_APPROXIMATED: 'date_token_approximated',
		DATE_TOKEN_DROPPED: 'date_token_dropped',
		CLIPBOARD_HISTORY: 'clipboard_history',
		CASE_PROPAGATION: 'case_propagation',
		KEY_APPROXIMATED: 'key_approximated',
		OPTION_IGNORED: 'option_ignored'
	});

	// What the advice says (advice.js); each has an import.advice.* locale key.
	const ADVICE = Object.freeze({
		SAME_TEXT: 'same_text',
		NEAR_DUPLICATE: 'near_duplicate',
		COMMON_WORD: 'common_word',
		PREFIX_OF_WORD: 'prefix_of_word',
		SHORT_INSTANT: 'short_instant'
	});

	const STATUS = Object.freeze({ NEW: 'new', DUPLICATE: 'duplicate', CONFLICT: 'conflict' });
	const RESOLUTION = Object.freeze({ KEEP: 'keep', REPLACE: 'replace', RENAME: 'rename' });
	const DEFAULT_RESOLUTION = Object.freeze({
		[STATUS.NEW]: null,
		[STATUS.DUPLICATE]: RESOLUTION.KEEP,
		[STATUS.CONFLICT]: RESOLUTION.KEEP
	});

	const FLAGS = ['is_word', 'auto_expand', 'is_case_sensitive', 'final_result'];

	// ====================================
	// ====================================
	// ======= 3/ Format registry =========
	// ====================================
	// ====================================

	const formats = [];

	/**
	 * Registers a source reader.
	 * @param {Object} format - { id, detect(source) -> 0..1, parse(source, ctx) }.
	 * @returns {Object} The format.
	 */
	function registerFormat(format) {
		if (!format || typeof format.id !== 'string' || !format.id)
			throw new Error('hotstring import: a format needs an id');
		if (typeof format.detect !== 'function' || typeof format.parse !== 'function')
			throw new Error(`hotstring import: format ${format.id} needs detect() and parse()`);
		if (formats.some((known) => known.id === format.id))
			throw new Error(`hotstring import: format ${format.id} is registered twice`);
		if (!catalogueEntry(format.id))
			throw new Error(`hotstring import: format ${format.id} is not in import_sources.json`);
		formats.push(Object.freeze(format));
		return format;
	}

	const syntaxes = new Map();
	let advisor = null;

	/**
	 * Registers the advice reader (advice.js), once.
	 * @param {function(Object, Object, Set<string>, Object): Array<Object>} fn - (plan, model, words, settings).
	 */
	function registerAdvisor(fn) {
		if (advisor) throw new Error('hotstring import: the advisor is registered twice');
		advisor = fn;
	}

	/* global HOTSTRING_IMPORT_WORDS */
	let wordSet = null;

	/**
	 * The advice on a plan: duplicates to clean up and triggers that would fire
	 * at the wrong time, each with a better trigger to consider.
	 * @param {Object} planned - plan() result.
	 * @param {Object} data - The editor model.
	 * @returns {Array<Object>} { code, triggers, word?, suggestion?, output? }.
	 */
	function advise(planned, data) {
		if (!advisor) throw new Error('hotstring import: the page must load advice.js');
		const table = dependency(
			() => (typeof HOTSTRING_IMPORT_WORDS !== 'undefined' ? HOTSTRING_IMPORT_WORDS : undefined),
			'HOTSTRING_IMPORT_WORDS'
		);
		if (!wordSet) wordSet = new Set(table.words);
		return advisor(planned, data, wordSet, table.settings);
	}

	/**
	 * Registers a placeholder syntax several tools share (adapters/_*.js), such
	 * as TextExpander's % macros, read by aText and Breevy too.
	 * @param {string} id - The syntax id.
	 * @param {function(string, Object): Object} translator - (body, ctx) -> translate() result.
	 */
	function registerSyntax(id, translator) {
		if (syntaxes.has(id)) throw new Error(`hotstring import: syntax ${id} is registered twice`);
		syntaxes.set(id, translator);
	}

	/**
	 * The catalogue row of a source tool.
	 * @param {string} id - The tool id.
	 * @returns {Object|undefined} The row of import_sources.json.
	 */
	function catalogueEntry(id) {
		return deps.sources().sources.find((row) => row.id === id);
	}

	// ====================================
	// ====================================
	// ======= 4/ Sources and bytes =======
	// ====================================
	// ====================================

	/**
	 * Decodes bytes as text: UTF-8 with or without its mark, UTF-16 by its mark.
	 * A byte sequence that is not UTF-8 is read as Windows-1252, the encoding of
	 * the older Windows expanders' exports, and the caller is told.
	 * @param {Uint8Array} bytes - The bytes.
	 * @returns {{text: string, replaced: boolean}} The text.
	 */
	function decodeText(bytes) {
		if (bytes.length >= 2 && bytes[0] === 0xff && bytes[1] === 0xfe)
			return { text: new TextDecoder('utf-16le').decode(bytes.subarray(2)), replaced: false };
		if (bytes.length >= 2 && bytes[0] === 0xfe && bytes[1] === 0xff)
			return { text: new TextDecoder('utf-16be').decode(bytes.subarray(2)), replaced: false };
		const body =
			bytes.length >= 3 && bytes[0] === 0xef && bytes[1] === 0xbb && bytes[2] === 0xbf
				? bytes.subarray(3)
				: bytes;
		try {
			return { text: new TextDecoder('utf-8', { fatal: true }).decode(body), replaced: false };
		} catch (_) {
			return { text: new TextDecoder('windows-1252').decode(body), replaced: true };
		}
	}

	const ZIP_MAGIC = [0x50, 0x4b, 0x03, 0x04];

	function isZip(bytes) {
		return ZIP_MAGIC.every((value, index) => bytes[index] === value);
	}

	/**
	 * A file as the readers see it: its path, its bytes and its text on demand.
	 * @param {string} path - The path inside its source ('/'-separated).
	 * @param {Uint8Array} bytes - The bytes.
	 * @returns {Object} The file.
	 */
	function makeFile(path, bytes) {
		let decoded = null;
		const name = path.split('/').pop();
		const dot = name.lastIndexOf('.');
		return {
			path,
			name,
			extension: dot > 0 ? name.slice(dot + 1).toLowerCase() : '',
			bytes,
			get text() {
				if (!decoded) decoded = decodeText(bytes);
				return decoded.text;
			},
			get replaced() {
				if (!decoded) decoded = decodeText(bytes);
				return decoded.replaced;
			}
		};
	}

	/**
	 * Builds a source from what the user handed in: one file, the entries of
	 * an archive, or the files of a dropped folder.
	 * @param {string} name - What the user chose (a file or folder name).
	 * @param {Array<{path: string, bytes: Uint8Array}>} entries - Its files.
	 * @returns {Object} The source { name, files }.
	 */
	function makeSource(name, entries) {
		const files = [];
		for (const entry of entries) {
			if (entries.length === 1 && isZip(entry.bytes)) {
				const unzipped = deps.zip().unzipSync(entry.bytes);
				for (const inner of Object.keys(unzipped).sort()) {
					if (inner.endsWith('/') || inner.startsWith('__MACOSX/')) continue;
					files.push(makeFile(inner, unzipped[inner]));
				}
			} else files.push(makeFile(entry.path, entry.bytes));
		}
		return { name, files };
	}

	// ====================================
	// ====================================
	// ======= 5/ Shared readers ==========
	// ====================================
	// ====================================

	/**
	 * Parses delimited text (RFC 4180 quoting, any line ending).
	 * @param {string} text - The text.
	 * @param {string} delimiter - One character.
	 * @returns {Array<{cells: string[], line: number}>} The rows and their first lines.
	 */
	function parseDelimited(text, delimiter) {
		const rows = [];
		let cells = [];
		let cell = '';
		let quoted = false;
		let line = 1;
		let rowLine = 1;
		let started = false;
		for (let index = 0; index < text.length; index++) {
			const character = text[index];
			if (quoted) {
				if (character === '"' && text[index + 1] === '"') {
					cell += '"';
					index++;
				} else if (character === '"') quoted = false;
				else {
					if (character === '\n') line++;
					cell += character;
				}
				continue;
			}
			if (character === '"' && cell === '') {
				quoted = true;
				started = true;
			} else if (character === delimiter) {
				cells.push(cell);
				cell = '';
				started = true;
			} else if (character === '\n' || character === '\r') {
				if (character === '\r' && text[index + 1] === '\n') index++;
				if (started || cell !== '') {
					cells.push(cell);
					rows.push({ cells, line: rowLine });
				}
				cells = [];
				cell = '';
				started = false;
				line++;
				rowLine = line;
			} else {
				cell += character;
				started = true;
			}
		}
		if (started || cell !== '') {
			cells.push(cell);
			rows.push({ cells, line: rowLine });
		}
		return rows;
	}

	const DELIMITER_SAMPLE_CHARS = 8192;

	/**
	 * Picks the delimiter of a table: the one whose parse (quotes honoured)
	 * splits most rows into the same number of columns, the wider table on a
	 * tie, tab first. A broken row or a quoted line break never decides alone.
	 * @param {string} text - The text.
	 * @returns {string} The delimiter.
	 */
	function guessDelimiter(text) {
		const sample = text.slice(0, DELIMITER_SAMPLE_CHARS);
		let best = { delimiter: ',', share: 0, columns: 0 };
		for (const delimiter of ['\t', ';', ',', '|']) {
			const rows = parseDelimited(sample, delimiter);
			const counts = new Map();
			for (const row of rows)
				if (row.cells.length > 1)
					counts.set(row.cells.length, (counts.get(row.cells.length) || 0) + 1);
			if (!counts.size) continue;
			const [columns, hits] = [...counts.entries()].sort((a, b) => b[1] - a[1] || b[0] - a[0])[0];
			const share = hits / rows.length;
			if (share > best.share || (share === best.share && columns > best.columns))
				best = { delimiter, share, columns };
		}
		return best.delimiter;
	}

	/**
	 * Removes the apostrophe a spreadsheet puts before a cell so it is not read
	 * as a formula or a number ('=, '+, '-, '@, '0…). Exports written by Excel,
	 * LibreOffice and Google Sheets keep it; a trigger « '+tel » never fires.
	 * @param {string} value - The cell.
	 * @returns {{value: string, fixed: boolean}} The cell without it.
	 */
	function stripStrayApostrophe(value) {
		if (/^'[=+\-@0-9]/.test(value)) return { value: value.slice(1), fixed: true };
		return { value, fixed: false };
	}

	/**
	 * Parses an XML property list (the format of macOS exports).
	 * @param {string} text - The XML.
	 * @returns {*} The value of its root element.
	 */
	function parsePlist(text) {
		let index = 0;
		const fail = (why) => {
			throw new Error(`plist: ${why} at character ${index}`);
		};
		const decodeEntities = (value) =>
			value.replace(/&(#x[0-9a-f]+|#[0-9]+|lt|gt|amp|quot|apos);/gi, (_, entity) => {
				const lower = entity.toLowerCase();
				if (lower[0] === '#')
					return String.fromCodePoint(
						lower[1] === 'x' ? parseInt(lower.slice(2), 16) : parseInt(lower.slice(1), 10)
					);
				return { lt: '<', gt: '>', amp: '&', quot: '"', apos: "'" }[lower];
			});
		const skip = () => {
			for (;;) {
				const rest = text.slice(index);
				const space = /^\s+/.exec(rest);
				if (space) {
					index += space[0].length;
					continue;
				}
				if (rest.startsWith('<?') || rest.startsWith('<!')) {
					const end = rest.startsWith('<!--')
						? text.indexOf('-->', index) + 3
						: text.indexOf('>', index) + 1;
					if (end <= index) fail('unterminated declaration');
					index = end;
					continue;
				}
				return;
			}
		};
		const tag = () => {
			skip();
			const match = /^<(\/?)([A-Za-z]+)[^>]*?(\/?)>/.exec(text.slice(index));
			if (!match) fail('tag expected');
			index += match[0].length;
			return { name: match[2], closing: match[1] === '/', empty: match[3] === '/' };
		};
		const textUntil = (name) => {
			const end = text.indexOf(`</${name}>`, index);
			if (end < 0) fail(`</${name}> expected`);
			const raw = text.slice(index, end);
			index = end + name.length + 3;
			return decodeEntities(raw.replace(/^<!\[CDATA\[([\s\S]*)\]\]>$/, '$1'));
		};
		const value = (open) => {
			const { name, empty } = open;
			if (name === 'plist') {
				const inner = value(tag());
				if (!tag().closing) fail('</plist> expected');
				return inner;
			}
			if (name === 'dict') {
				const result = {};
				if (empty) return result;
				for (;;) {
					const next = tag();
					if (next.closing) return result;
					if (next.name !== 'key') fail('<key> expected');
					const key = textUntil('key');
					result[key] = value(tag());
				}
			}
			if (name === 'array') {
				const result = [];
				if (empty) return result;
				for (;;) {
					const next = tag();
					if (next.closing) return result;
					result.push(value(next));
				}
			}
			if (name === 'true' || name === 'false') return name === 'true';
			if (empty) return '';
			const raw = textUntil(name);
			if (name === 'integer' || name === 'real') return Number(raw);
			return raw;
		};
		return value(tag());
	}

	/**
	 * Flattens rich text (HTML) to the plain text a hotstring can type: block
	 * ends become line breaks and a link keeps its address beside its words.
	 * @param {string} html - The HTML.
	 * @returns {string} The text.
	 */
	function htmlToText(html) {
		const decode = (value) =>
			value.replace(/&(#x[0-9a-f]+|#[0-9]+|[a-z]+);/gi, (whole, entity) => {
				const lower = entity.toLowerCase();
				if (lower[0] === '#')
					return String.fromCodePoint(
						lower[1] === 'x' ? parseInt(lower.slice(2), 16) : parseInt(lower.slice(1), 10)
					);
				const named = { lt: '<', gt: '>', amp: '&', quot: '"', apos: "'", nbsp: '\u00a0' };
				return named[lower] === undefined ? whole : named[lower];
			});
		return decode(
			html
				.replace(/<(script|style|head)[\s\S]*?<\/\1>/gi, '')
				.replace(
					/<a\b[^>]*\bhref\s*=\s*["']([^"']+)["'][^>]*>([\s\S]*?)<\/a>/gi,
					(_, href, words) => {
						const label = words.replace(/<[^>]+>/g, '').trim();
						return label && label !== href ? `${label} (${href})` : href;
					}
				)
				.replace(/<br\s*\/?>/gi, '\n')
				.replace(/<\/(p|div|li|h[1-6]|tr)>/gi, '\n')
				.replace(/<li\b[^>]*>/gi, '• ')
				.replace(/<[^>]+>/g, '')
		)
			.replace(/\n{3,}/g, '\n\n')
			.replace(/^\n+|\n+$/g, '');
	}

	/**
	 * Flattens an RTF body to its plain text (TextExpander and aText rich snippets).
	 * @param {string} rtf - The RTF.
	 * @returns {string} The text.
	 */
	function rtfToText(rtf) {
		let out = '';
		let depth = 0;
		const skipped = [];
		for (let index = 0; index < rtf.length; index++) {
			const character = rtf[index];
			if (character === '{') {
				depth++;
				continue;
			}
			if (character === '}') {
				if (skipped.length && skipped[skipped.length - 1] === depth) skipped.pop();
				depth--;
				continue;
			}
			if (character === '\\') {
				const control = /^\\([a-z]+)(-?\d+)? ?|^\\'([0-9a-f]{2})|^\\([^a-z])/i.exec(
					rtf.slice(index)
				);
				if (!control) continue;
				index += control[0].length - 1;
				if (skipped.length) continue;
				if (control[3])
					out += new TextDecoder('windows-1252').decode(new Uint8Array([parseInt(control[3], 16)]));
				else if (control[4]) {
					if (control[4] === '*') skipped.push(depth);
					else if (control[4] !== '\n' && control[4] !== '\r') out += control[4];
				} else if (['par', 'line'].includes(control[1])) out += '\n';
				else if (control[1] === 'tab') out += '\t';
				else if (control[1] === 'u') {
					out += String.fromCharCode((Number(control[2]) + 65536) % 65536);
					// \uN is followed by its one-character fallback (\uc1), never typed.
					if (rtf[index + 1] && !'\\{}'.includes(rtf[index + 1])) index++;
				} else if (
					['fonttbl', 'colortbl', 'stylesheet', 'info', 'expandedcolortbl'].includes(control[1])
				)
					skipped.push(depth);
				continue;
			}
			if (skipped.length || character === '\n' || character === '\r') continue;
			out += character;
		}
		return out.replace(/\n+$/, '');
	}

	// ====================================
	// ====================================
	// ======= 6/ Date formats ============
	// ====================================
	// ====================================

	// The tokens of Ergoptia's date formats (docs/design/hotstring-templates.md).
	const EXACT = 'exact';
	const APPROX = 'approx';

	// Each dialect maps its tokens, longest first, to an Ergoptia token and
	// whether the result is exactly the same text.
	const DATE_DIALECTS = {
		// strftime, read by Espanso and TextExpander (%Y), and ICU/Unicode
		// patterns, read by Raycast, Beeftext and PhraseExpress (yyyy).
		strftime: [
			['%Y', 'YYYY', EXACT],
			['%y', 'YY', EXACT],
			['%m', 'MM', EXACT],
			['%d', 'DD', EXACT],
			['%e', 'DD', APPROX],
			['%H', 'HH', EXACT],
			['%I', 'HH', APPROX],
			['%M', 'mm', EXACT],
			['%S', 'ss', EXACT],
			['%A', 'dddd', EXACT],
			['%a', 'ddd', EXACT],
			['%B', 'MMMM', EXACT],
			['%b', 'MMM', EXACT],
			['%h', 'MMM', EXACT],
			['%F', 'YYYY[-]MM[-]DD', EXACT],
			['%T', 'HH[:]mm[:]ss', EXACT],
			['%R', 'HH[:]mm', EXACT],
			['%D', 'MM[/]DD[/]YY', EXACT],
			['%%', '[%]', EXACT]
		],
		icu: [
			['yyyy', 'YYYY', EXACT],
			['yy', 'YY', EXACT],
			['y', 'YYYY', EXACT],
			['MMMM', 'MMMM', EXACT],
			['MMM', 'MMM', EXACT],
			['MM', 'MM', EXACT],
			['M', 'MM', APPROX],
			['dd', 'DD', EXACT],
			['d', 'DD', APPROX],
			['EEEE', 'dddd', EXACT],
			['EEE', 'ddd', EXACT],
			['dddd', 'dddd', EXACT],
			['ddd', 'ddd', EXACT],
			['HH', 'HH', EXACT],
			['H', 'HH', APPROX],
			['hh', 'HH', APPROX],
			['h', 'HH', APPROX],
			['mm', 'mm', EXACT],
			['m', 'mm', APPROX],
			['ss', 'ss', EXACT],
			['s', 'ss', APPROX]
		],
		// Moment.js patterns, read by Text Blaze (YYYY), equal to Ergoptia's
		// own tokens where they exist.
		moment: [
			['YYYY', 'YYYY', EXACT],
			['YY', 'YY', EXACT],
			['MMMM', 'MMMM', EXACT],
			['MMM', 'MMM', EXACT],
			['MM', 'MM', EXACT],
			['M', 'MM', APPROX],
			['DD', 'DD', EXACT],
			['Do', 'DD', APPROX],
			['D', 'DD', APPROX],
			['dddd', 'dddd', EXACT],
			['ddd', 'ddd', EXACT],
			['HH', 'HH', EXACT],
			['H', 'HH', APPROX],
			['hh', 'HH', APPROX],
			['h', 'HH', APPROX],
			['mm', 'mm', EXACT],
			['m', 'mm', APPROX],
			['ss', 'ss', EXACT],
			['s', 'ss', APPROX]
		]
	};

	/**
	 * Translates a date pattern of another tool to an Ergoptia date format.
	 * Letters that are no token are kept as literal text in [brackets]; a token
	 * with no Ergoptia twin is approximated or dropped, and said so.
	 * @param {string} pattern - The source pattern.
	 * @param {string} dialect - 'strftime', 'icu' or 'moment'.
	 * @returns {{format: string, lookalikes: string[]}} The Ergoptia format.
	 */
	function translateDate(pattern, dialect) {
		if (!DATE_DIALECTS[dialect])
			throw new Error(`hotstring import: unknown date dialect ${dialect}`);
		// Longest token first: « dddd » is one token, never « dd » twice.
		const table = DATE_DIALECTS[dialect].slice().sort((a, b) => b[0].length - a[0].length);
		let format = '';
		let literal = '';
		const lookalikes = new Set();
		// Literal text needs brackets only where a letter could read as a token.
		const flush = () => {
			if (literal) format += /[A-Za-z]/.test(literal) ? `[${literal}]` : literal;
			literal = '';
		};
		for (let index = 0; index < pattern.length; ) {
			if (dialect === 'icu' && pattern[index] === "'") {
				const end = pattern.indexOf("'", index + 1);
				const quoted = end < 0 ? pattern.slice(index + 1) : pattern.slice(index + 1, end);
				literal += quoted === '' ? "'" : quoted;
				index = end < 0 ? pattern.length : end + 1;
				continue;
			}
			if (dialect === 'moment' && pattern[index] === '[') {
				const end = pattern.indexOf(']', index + 1);
				literal += end < 0 ? pattern.slice(index + 1) : pattern.slice(index + 1, end);
				index = end < 0 ? pattern.length : end + 1;
				continue;
			}
			const match = table.find(([token]) => pattern.startsWith(token, index));
			if (match) {
				flush();
				format += match[1];
				if (match[2] === APPROX) lookalikes.add(LOOKALIKE.DATE_TOKEN_APPROXIMATED);
				index += match[0].length;
				continue;
			}
			const character = pattern[index];
			const unknownToken =
				(dialect === 'strftime' && character === '%') ||
				(dialect !== 'strftime' && /[A-Za-z]/.test(character));
			if (unknownToken) {
				lookalikes.add(LOOKALIKE.DATE_TOKEN_DROPPED);
				index += dialect === 'strftime' ? 2 : 1;
				continue;
			}
			literal += character === '[' || character === ']' ? '' : character;
			index++;
		}
		flush();
		return { format, lookalikes: [...lookalikes] };
	}

	// ====================================
	// ====================================
	// ======= 7/ Output builder ==========
	// ====================================
	// ====================================

	const PLAIN_KEY_NAMES = {
		enter: 'Enter',
		tab: 'Tab',
		escape: 'Escape',
		backspace: 'Backspace',
		delete: 'Delete',
		space: 'Space',
		up: 'Up',
		down: 'Down',
		left: 'Left',
		right: 'Right',
		home: 'Home',
		end: 'End',
		page_up: 'Page_Up',
		page_down: 'Page_Down',
		insert: 'Insert'
	};

	let templateEngine = null;

	function engine() {
		if (!templateEngine) templateEngine = deps.template();
		return templateEngine;
	}

	/**
	 * Escapes a template argument (backslash protects the tag characters).
	 * @param {string} value - The argument.
	 * @returns {string} The escaped argument.
	 */
	function escapeArgument(value) {
		return String(value).replace(/[\\{}|,:=~]/g, (character) => '\\' + character);
	}

	/**
	 * Starts an output. Readers append text, variables, keys and the cursor;
	 * build() chooses the plain or the template form and validates it.
	 * @returns {Object} The builder.
	 */
	function output() {
		const parts = [];
		const lookalikes = new Set();
		const builder = {
			/** Appends literal text. */
			text(value) {
				if (value) parts.push({ kind: 'text', value: String(value) });
				return builder;
			},
			/** Appends an Ergoptia template variable, {name} or {name:argument}. */
			variable(name, argument, raw) {
				const tail =
					argument === undefined || argument === null
						? ''
						: ':' + (raw ? argument : escapeArgument(argument));
				parts.push({ kind: 'variable', value: `{${name}${tail}}` });
				return builder;
			},
			/** Appends a key press, repeated count times. */
			key(name, count) {
				if (!PLAIN_KEY_NAMES[name]) throw new Error(`hotstring import: unknown key ${name}`);
				parts.push({ kind: 'key', name, count: count || 1 });
				return builder;
			},
			/** Appends a chord such as ctrl+a (template only). */
			chord(chord) {
				parts.push({ kind: 'variable', value: `{key:${chord}}` });
				return builder;
			},
			/**
			 * Appends a date or time in another tool's pattern, translated.
			 * @param {string} name - 'date', 'time' or 'datetime'.
			 * @param {string} pattern - The source pattern.
			 * @param {string} dialect - See translateDate().
			 */
			date(name, pattern, dialect) {
				const translated = translateDate(pattern, dialect);
				translated.lookalikes.forEach((code) => lookalikes.add(code));
				// A comma could read as the offset separator: protect it like the
				// other tag characters; the colon of a time stays readable.
				const format = translated.format.replace(/[\\{}|,=~]/g, (character) => '\\' + character);
				parts.push({ kind: 'variable', value: `{${name}:${format}}` });
				return builder;
			},
			/** Places the caret here once the text is typed. */
			cursor() {
				parts.push({ kind: 'variable', value: '{cursor}' });
				return builder;
			},
			/** Flags a look-alike translation. */
			lookalike(code) {
				lookalikes.add(code);
				return builder;
			},
			/** Whether anything was appended. */
			get empty() {
				return parts.length === 0;
			},
			/**
			 * Builds the output.
			 * @returns {{output: string, template: boolean, lookalikes: string[], refusal: ?Object}}
			 */
			build() {
				const template = parts.some((part) => part.kind === 'variable');
				let text = '';
				for (const part of parts) {
					if (part.kind === 'text') {
						text += template
							? part.value.replace(/[{}]/g, (brace) => brace + brace)
							: part.value.replace(/[{}]/g, (brace) => `{${brace}}`);
					} else if (part.kind === 'variable') text += part.value;
					else if (template) text += `{key:${part.name}${part.count > 1 ? '*' + part.count : ''}}`;
					else text += `{${PLAIN_KEY_NAMES[part.name]}${part.count > 1 ? ' ' + part.count : ''}}`;
				}
				let refusal = null;
				if (template) {
					const check = engine().compile(text);
					if (!check.ok) refusal = { reason: check.reason, name: check.name || null };
				}
				return { output: text, template, lookalikes: [...lookalikes], refusal };
			}
		};
		return builder;
	}

	// ====================================
	// ====================================
	// ======= 8/ Parsing =================
	// ====================================
	// ====================================

	/**
	 * The collector a reader fills: items, skipped records and warnings.
	 * @param {Object} source - The source being read.
	 * @param {string} formatId - The reader.
	 * @returns {Object} The collector.
	 */
	function collector(source, formatId) {
		const result = { format: formatId, source: source.name, items: [], skipped: [], warnings: [] };
		return {
			result,
			/**
			 * Adds a snippet.
			 * @param {Object} entry - { trigger, builder, skip, flags, category: string[], label, where }.
			 */
			item(entry) {
				const trigger = typeof entry.trigger === 'string' ? entry.trigger : '';
				if (!trigger.trim()) return this.skip(SKIP.NO_TRIGGER, entry.label || '', entry.where);
				if (entry.skip) return this.skip(entry.skip.code, trigger, entry.where, entry.skip.detail);
				if (entry.builder.empty) return this.skip(SKIP.EMPTY_OUTPUT, trigger, entry.where);
				const built = entry.builder.build();
				if (built.refusal)
					return this.skip(SKIP.TEMPLATE_REFUSED, trigger, entry.where, built.refusal.reason);
				const flags = Object.assign(
					{ is_word: true, auto_expand: false, is_case_sensitive: false, final_result: false },
					entry.flags || {}
				);
				result.items.push({
					trigger,
					output: built.output,
					template: built.template,
					flags,
					category: (entry.category || []).filter(Boolean),
					label: entry.label || '',
					where: entry.where || '',
					lookalikes: built.lookalikes
				});
			},
			/** Records a snippet that is not imported. */
			skip(code, label, where, detail) {
				if (!Object.values(SKIP).includes(code))
					throw new Error(`hotstring import: unknown skip ${code}`);
				result.skipped.push({
					code,
					label: label || '',
					where: where || '',
					detail: detail || null
				});
			},
			/** Records what could not be read. */
			warn(code, where, detail) {
				if (!Object.values(WARN).includes(code))
					throw new Error(`hotstring import: unknown warning ${code}`);
				result.warnings.push({ code, where: where || '', detail: detail || null });
			}
		};
	}

	/**
	 * Ranks the formats that recognize a source, best first.
	 * @param {Object} source - The source.
	 * @returns {Array<{id: string, score: number}>} The candidates.
	 */
	function detect(source) {
		const candidates = [];
		for (const format of formats) {
			let score = 0;
			try {
				score = format.detect(source, context());
			} catch (_) {
				score = 0;
			}
			if (score > 0) candidates.push({ id: format.id, score });
		}
		return candidates.sort((a, b) => b.score - a.score);
	}

	/**
	 * Translates a snippet body: the text between matches is literal, each
	 * match goes to the handler, which appends to the builder and returns true,
	 * or returns the skip code of what Ergoptia cannot reproduce (the first one
	 * found skips the snippet, with that placeholder as the detail).
	 * @param {string} text - The body.
	 * @param {RegExp} pattern - A global pattern of the source's placeholders.
	 * @param {function(RegExpMatchArray, Object): (true|string)} handler - Translates one.
	 * @returns {{builder: Object, skip: ?{code: string, detail: string}}} The output.
	 */
	function translate(text, pattern, handler) {
		if (!pattern.global) throw new Error('hotstring import: translate() needs a global pattern');
		const builder = output();
		let last = 0;
		let skip = null;
		for (const match of String(text).matchAll(pattern)) {
			builder.text(text.slice(last, match.index));
			const handled = handler(match, builder);
			if (handled !== true && !skip)
				skip = { code: handled || SKIP.UNSUPPORTED_VARIABLE, detail: match[0] };
			last = match.index + match[0].length;
		}
		builder.text(text.slice(last));
		return { builder, skip };
	}

	const TABLE_FIELDS = ['trigger', 'output', 'label', 'category', 'html'];

	/**
	 * Reads a table export (CSV, TSV, the tab-separated text of the older
	 * tools): a header row naming the columns when there is one, the reader's
	 * column order otherwise. Each cell loses a spreadsheet's stray apostrophe;
	 * a row with too few cells is a warning and the next row still imports.
	 * @param {Object} file - The file.
	 * @param {Object} collect - The collector.
	 * @param {Object} spec - { headers: { field: [lowercase names] }, positional: [fields],
	 *   translate(body) -> translate() result, category: [default path], flags }.
	 */
	function readTable(file, collect, spec) {
		const rows = parseDelimited(file.text, guessDelimiter(file.text));
		if (!rows.length) return;
		const header = rows[0].cells.map((cell) => cell.trim().toLowerCase());
		const columns = {};
		for (const field of TABLE_FIELDS) {
			const names = (spec.headers && spec.headers[field]) || [];
			const index = header.findIndex((cell) => names.includes(cell));
			if (index >= 0) columns[field] = index;
		}
		const named =
			columns.trigger !== undefined && (columns.output !== undefined || columns.html !== undefined);
		if (!named) spec.positional.forEach((field, index) => (columns[field] = index));
		const needed =
			Math.max(columns.trigger, columns.output === undefined ? columns.html : columns.output) + 1;
		for (const row of named ? rows.slice(1) : rows) {
			const where = `${file.path}:${row.line}`;
			if (row.cells.length < needed) {
				collect.warn(WARN.UNREADABLE_LINE, where);
				continue;
			}
			let apostrophe = false;
			const cell = (field) => {
				if (columns[field] === undefined || row.cells[columns[field]] === undefined) return '';
				const cleaned = stripStrayApostrophe(row.cells[columns[field]]);
				apostrophe = apostrophe || cleaned.fixed;
				return cleaned.value;
			};
			let body = cell('output');
			if (!body && cell('html')) {
				body = htmlToText(cell('html'));
				collect.warn(WARN.RICH_TEXT_FLATTENED, where);
			}
			const translated = spec.translate
				? spec.translate(body)
				: { builder: output().text(body), skip: null };
			const category = cell('category');
			const trigger = cell('trigger').trim();
			if (apostrophe) collect.warn(WARN.STRAY_APOSTROPHE, where);
			collect.item({
				trigger,
				builder: translated.builder,
				skip: translated.skip,
				flags: spec.flags,
				label: cell('label'),
				category: category ? category.split(/\s*[/>\\]\s*/) : spec.category || [],
				where
			});
		}
	}

	function context() {
		return {
			SKIP,
			WARN,
			LOOKALIKE,
			output,
			translateDate,
			parseDelimited,
			guessDelimiter,
			stripStrayApostrophe,
			parsePlist,
			htmlToText,
			rtfToText,
			yaml: deps.yaml,
			escapeArgument,
			translate,
			readTable,
			syntax(id, body) {
				const translator = syntaxes.get(id);
				if (!translator) throw new Error(`hotstring import: unknown syntax ${id}`);
				return translator(body, context());
			}
		};
	}

	/**
	 * Reads a source with the chosen format, or with the best detected one.
	 * @param {Object} source - The source.
	 * @param {string} [formatId] - The format the user picked.
	 * @returns {Object} { format, source, items, skipped, warnings } or { format: null, diagnostic }.
	 */
	function parse(source, formatId) {
		const id = formatId || (detect(source)[0] || {}).id;
		if (!id) return { format: null, source: source.name, diagnostic: diagnose(source) };
		const format = formats.find((known) => known.id === id);
		if (!format) throw new Error(`hotstring import: unknown format ${id}`);
		const collect = collector(source, id);
		for (const file of source.files)
			if (file.replaced) collect.warn(WARN.ENCODING_REPLACED, file.path);
		format.parse(source, context(), collect);
		return collect.result;
	}

	// ====================================
	// ====================================
	// ======= 9/ Diagnostics =============
	// ====================================
	// ====================================

	const DIAGNOSTIC_KEYS_MAX = 60;

	/**
	 * Describes the structure of a file no reader recognized, so a user can send
	 * it to the maintainer: kinds, key paths, element names and counts, and
	 * never a single value, trigger or snippet text.
	 * @param {Object} source - The source.
	 * @returns {Object} The report.
	 */
	function diagnose(source) {
		return {
			files: source.files.map((file) => {
				const report = { extension: file.extension, bytes: file.bytes.length, kind: 'binary' };
				const text = file.text;
				const trimmed = text.trimStart();
				const printable = !/[\u0000-\u0008\u000e-\u001f]/.test(text.slice(0, 4096));
				if (!printable) return report;
				try {
					const keys = new Set();
					const walk = (value, prefix) => {
						if (keys.size >= DIAGNOSTIC_KEYS_MAX) return;
						if (Array.isArray(value)) {
							keys.add(`${prefix}[]`);
							value.slice(0, 5).forEach((child) => walk(child, `${prefix}[]`));
						} else if (value && typeof value === 'object') {
							for (const key of Object.keys(value)) {
								keys.add(
									`${prefix}.${key}:${Array.isArray(value[key]) ? 'array' : typeof value[key]}`
								);
								walk(value[key], `${prefix}.${key}`);
							}
						}
					};
					if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
						walk(JSON.parse(text), '$');
						return Object.assign(report, { kind: 'json', keys: [...keys] });
					}
					if (trimmed.startsWith('<')) {
						const names = new Set();
						for (const match of text.matchAll(/<([A-Za-z_][\w:.-]*)((?:\s+[\w:.-]+\s*=)?)/g)) {
							names.add(match[1]);
							if (names.size >= DIAGNOSTIC_KEYS_MAX) break;
						}
						return Object.assign(report, { kind: 'xml', elements: [...names] });
					}
				} catch (_) {
					// Not that structure: the line statistics below still describe it.
				}
				const lines = text.split(/\r?\n/).filter((line) => line.trim());
				const delimiter = guessDelimiter(text);
				return Object.assign(report, {
					kind: 'text',
					lines: lines.length,
					columns: [...new Set(lines.slice(0, 20).map((line) => line.split(delimiter).length))],
					delimiter: JSON.stringify(delimiter)
				});
			})
		};
	}

	// ====================================
	// ====================================
	// ======= 10/ Plan ===================
	// ====================================
	// ====================================

	/**
	 * Folds a category name for matching: case, accents and spacing.
	 * @param {string} name - The name.
	 * @returns {string} The folded name.
	 */
	function foldName(name) {
		return String(name || '')
			.normalize('NFD')
			.replace(/[\u0300-\u036f]/g, '')
			.toLowerCase()
			.replace(/[^a-z0-9]+/g, ' ')
			.trim();
	}

	/**
	 * A section id for a new category: lowercase ASCII words joined by « _ »,
	 * unique among the taken ids.
	 * @param {string} name - The category name.
	 * @param {Set<string>} taken - The ids in use.
	 * @returns {string} The id.
	 */
	function sectionId(name, taken) {
		const base = foldName(name).replace(/ /g, '_') || 'imported';
		let id = base;
		for (let index = 2; taken.has(id); index++) id = `${base}_${index}`;
		taken.add(id);
		return id;
	}

	/**
	 * The first free trigger after a conflict: trigger2, trigger3…
	 * @param {string} trigger - The trigger.
	 * @param {Set<string>} taken - The triggers in use.
	 * @returns {string} The free trigger.
	 */
	function freeTrigger(trigger, taken) {
		for (let index = 2; ; index++) {
			const candidate = trigger + index;
			if (!taken.has(candidate)) return candidate;
		}
	}

	/**
	 * Compares every parsed item with the user's hotstrings and with the items
	 * before it, and places it in a category.
	 * @param {Array<Object>} results - parse() results.
	 * @param {Object} data - The editor model { sections: [{ name, description, entries }] }.
	 * @param {Object} options - { defaultCategory: string } the category of items without a folder.
	 * @returns {Object} The plan { groups: [{ format, source, rows, skipped, warnings }] }.
	 */
	function plan(results, data, options) {
		if (!options || typeof options.defaultCategory !== 'string' || !options.defaultCategory)
			throw new Error('hotstring import: plan() needs a default category name');
		const existing = new Map();
		for (const section of data.sections || [])
			for (const entry of section.entries || [])
				if (!existing.has(entry.trigger))
					existing.set(entry.trigger, { section: section.name, entry });
		const categories = new Map();
		for (const section of data.sections || []) {
			categories.set(foldName(section.description || section.name), section.name);
			categories.set(foldName(section.name), section.name);
		}
		const seen = new Map();
		const groups = [];
		for (const result of results) {
			if (!result.format) {
				groups.push({
					format: null,
					source: result.source,
					rows: [],
					skipped: [],
					warnings: [],
					diagnostic: result.diagnostic
				});
				continue;
			}
			const rows = result.items.map((item) => {
				const categoryName = item.category.length
					? item.category.join(' / ')
					: options.defaultCategory;
				const reuse = categories.get(foldName(categoryName)) || null;
				const before = existing.get(item.trigger);
				const earlier = seen.get(item.trigger);
				const other = before
					? { output: before.entry.output, template: before.entry.template === true }
					: earlier;
				let status = STATUS.NEW;
				if (other)
					status =
						other.output === item.output && other.template === item.template
							? STATUS.DUPLICATE
							: STATUS.CONFLICT;
				if (!earlier) seen.set(item.trigger, { output: item.output, template: item.template });
				return {
					item,
					status,
					category: { name: categoryName, existing: reuse },
					against: before ? 'existing' : earlier ? 'import' : null,
					resolution: DEFAULT_RESOLUTION[status]
				};
			});
			groups.push({
				format: result.format,
				source: result.source,
				rows,
				skipped: result.skipped,
				warnings: result.warnings
			});
		}
		return { groups };
	}

	/**
	 * Applies a plan to a copy of the model. New rows are added, duplicates are
	 * kept as they are, and each conflict follows its resolution.
	 * @param {Object} planned - plan() result, with any resolution changed by the user.
	 * @param {Object} data - The editor model.
	 * @returns {{data: Object, undo: Object, summary: Object, changes: Array<Object>}} The new
	 *   model, the snapshot to restore and the edits in order ({ op: 'section', name,
	 *   description }, { op: 'remove', trigger, section, entry }, { op: 'add', section,
	 *   entry }), which a writer that keeps the rest of a file as it is (the command
	 *   line) replays and revert() takes back.
	 */
	function apply(planned, data) {
		const undo = JSON.parse(JSON.stringify(data));
		const next = JSON.parse(JSON.stringify(data));
		next.sections = next.sections || [];
		const taken = new Set(next.sections.map((section) => section.name));
		const byName = new Map(next.sections.map((section) => [section.name, section]));
		const created = new Map();
		const triggers = new Set();
		for (const section of next.sections)
			for (const entry of section.entries || []) triggers.add(entry.trigger);
		const summary = { added: 0, replaced: 0, renamed: 0, kept: 0, categories: 0 };
		const changes = [];
		const sectionFor = (category) => {
			if (category.existing) return byName.get(category.existing);
			const key = foldName(category.name);
			if (!created.has(key)) {
				const section = {
					name: sectionId(category.name, taken),
					description: category.name,
					entries: []
				};
				next.sections.push(section);
				changes.push({ op: 'section', name: section.name, description: section.description });
				byName.set(section.name, section);
				created.set(key, section);
				summary.categories++;
			}
			return created.get(key);
		};
		const entryOf = (item, trigger) =>
			Object.assign(
				{ trigger, output: item.output },
				item.flags,
				{ is_case_sensitive_strict: item.flags.is_case_sensitive === true },
				item.template ? { template: true } : {}
			);
		for (const group of planned.groups) {
			for (const row of group.rows) {
				const { item } = row;
				const add = (trigger, into) => {
					const section = into || sectionFor(row.category);
					const entry = entryOf(item, trigger);
					section.entries.push(entry);
					changes.push({ op: 'add', section: section.name, entry });
					triggers.add(trigger);
				};
				if (row.status === STATUS.NEW && !triggers.has(item.trigger)) {
					add(item.trigger);
					summary.added++;
				} else if (row.resolution === RESOLUTION.REPLACE) {
					let replacedAdd = false;
					for (let index = changes.length - 1; index >= 0; index--)
						if (changes[index].op === 'add' && changes[index].entry.trigger === item.trigger) {
							changes.splice(index, 1);
							replacedAdd = true;
						}
					// The replacement stays in the category the user filed the row in.
					let home = null;
					for (const section of next.sections) {
						const kept = [];
						for (const entry of section.entries || []) {
							if (entry.trigger !== item.trigger) kept.push(entry);
							else {
								home = home || section;
								// An entry this import added leaves no trace to restore.
								if (!replacedAdd)
									changes.push({
										op: 'remove',
										trigger: item.trigger,
										section: section.name,
										entry
									});
							}
						}
						section.entries = kept;
					}
					add(item.trigger, replacedAdd ? null : home);
					summary.replaced++;
				} else if (row.resolution === RESOLUTION.RENAME) {
					const trigger = freeTrigger(item.trigger, triggers);
					add(trigger);
					row.renamedTo = trigger;
					summary.renamed++;
				} else summary.kept++;
			}
		}
		for (const section of next.sections)
			(section.entries || []).sort((a, b) =>
				a.trigger < b.trigger ? -1 : a.trigger > b.trigger ? 1 : 0
			);
		return { data: next, undo, summary, changes };
	}

	/**
	 * Takes an import back from the model as it is now: each row the import
	 * added leaves, each row it replaced comes back, and each category it
	 * created goes when it is empty. A row the user edited since the import is
	 * left as the user made it and counted, never overwritten.
	 * @param {Object} data - The current model.
	 * @param {Array<Object>} changes - apply().changes.
	 * @returns {{data: Object, edited: number}} The model without the import.
	 */
	function revert(data, changes) {
		const next = JSON.parse(JSON.stringify(data));
		next.sections = next.sections || [];
		let edited = 0;
		const sectionNamed = (name) => next.sections.find((section) => section.name === name);
		for (const change of changes.slice().reverse()) {
			if (change.op === 'add') {
				const section = sectionNamed(change.section);
				const index = section
					? section.entries.findIndex(
							(entry) =>
								entry.trigger === change.entry.trigger && entry.output === change.entry.output
						)
					: -1;
				if (index >= 0) section.entries.splice(index, 1);
				else edited++;
			} else if (change.op === 'remove') {
				if (
					next.sections.some((section) =>
						(section.entries || []).some((entry) => entry.trigger === change.trigger)
					)
				) {
					edited++;
					continue;
				}
				let section = sectionNamed(change.section);
				if (!section) {
					section = { name: change.section, description: change.section, entries: [] };
					next.sections.push(section);
				}
				const restored = Object.assign({}, change.entry);
				delete restored.origin_id;
				section.entries.push(restored);
				section.entries.sort((a, b) =>
					a.trigger < b.trigger ? -1 : a.trigger > b.trigger ? 1 : 0
				);
			} else if (change.op === 'section') {
				const index = next.sections.findIndex((section) => section.name === change.name);
				if (index >= 0 && !(next.sections[index].entries || []).length)
					next.sections.splice(index, 1);
			}
		}
		return { data: next, edited };
	}

	// ====================================
	// ====================================
	// ======= 11/ TOML rendering =========
	// ====================================
	// ====================================

	/**
	 * Escapes a TOML basic string body, as the drivers' writer does, with the
	 * line breaks and tabs of an output turned into its key tokens.
	 * @param {string} value - The text.
	 * @param {boolean} [asOutput] - Whether the value is a hotstring output.
	 * @param {boolean} [template] - Whether that output is a template.
	 * @returns {string} The escaped body.
	 */
	function tomlEscape(value, asOutput, template) {
		let text = String(value);
		if (asOutput) {
			const enter = template ? '{enter}' : '{Enter}';
			text = text.replace(/\r\n|\r|\n/g, enter).replace(/\t/g, template ? '{tab}' : '{Tab}');
		}
		return text.replace(/[\\"\u0000-\u001f\u007f]/g, (character) => {
			const named = {
				'\\': '\\\\',
				'"': '\\"',
				'\b': '\\b',
				'\t': '\\t',
				'\n': '\\n',
				'\f': '\\f',
				'\r': '\\r'
			};
			return (
				named[character] ||
				'\\u' + character.charCodeAt(0).toString(16).toUpperCase().padStart(4, '0')
			);
		});
	}

	/**
	 * Renders one entry as the drivers' writer renders it.
	 * @param {Object} entry - The entry.
	 * @returns {string} Its TOML line.
	 */
	function renderEntry(entry) {
		let line =
			`"${tomlEscape(entry.trigger)}" = { output = "${tomlEscape(entry.output, true, entry.template === true)}"` +
			FLAGS.map((flag) => `, ${flag} = ${entry[flag] === true}`).join('');
		if (entry.is_case_sensitive_strict === true) line += ', is_case_sensitive_strict = true';
		if (entry.template === true) line += ', template = true';
		return line + ' }';
	}

	return Object.freeze({
		SKIP,
		WARN,
		LOOKALIKE,
		STATUS,
		RESOLUTION,
		registerFormat,
		registerSyntax,
		registerAdvisor,
		advise,
		ADVICE,
		catalogueEntry,
		get formats() {
			return formats.slice();
		},
		decodeText,
		makeSource,
		parseDelimited,
		guessDelimiter,
		stripStrayApostrophe,
		parsePlist,
		htmlToText,
		rtfToText,
		translateDate,
		output,
		detect,
		parse,
		diagnose,
		foldName,
		plan,
		apply,
		revert,
		tomlEscape,
		renderEntry
	});
})();
