// _shared/ui/hotstring_import.js

/**
 * ==============================================================================
 * MODULE: Hotstring Library Import
 * DESCRIPTION:
 * Reads the snippet libraries of other text expanders and of Ergoptia's own
 * library export, so the personal hotstring editor can preview and import
 * them: Espanso (YAML), TextExpander (plist and CSV), Alfred (JSON and the
 * .alfredsnippets archive), Raycast (JSON), Text Blaze (JSON), aText and
 * Rocket Typist (CSV), macOS text replacements (plist), AutoHotkey hotstrings
 * and any CSV. The format is recognised from the content; a file can hold
 * several folders, which become the editor's sections.
 *
 * FEATURES & RATIONALE:
 * 1. Nothing is written here: every source becomes a list of entries, warnings
 *    (a line that could not be read, with its line number) and skipped
 *    snippets (a script, a form), which the editor previews before importing.
 * 2. Variables are translated to the template language only where an exact
 *    equivalent exists (clipboard, cursor, a date format made of the shared
 *    tokens); an entry with a variable that has none is kept with a warning
 *    and left unticked, never typed half-translated.
 * 3. Plain text stays plain: braces of a plain entry are protected ({{} and
 *    {}}), since the output grammar would read « {Enter} » as a key.
 * 4. Pure and synchronous except unzip(), which uses the platform's
 *    DecompressionStream (every WebView of the three drivers has it, and Node).
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var HOTSTRING_IMPORT = (function () {
	'use strict';

	// ============================
	// ======= 1/ Constants =======
	// ============================

	const FORMAT = Object.freeze({
		espanso: 'espanso',
		textexpander: 'textexpander',
		alfred: 'alfred',
		raycast: 'raycast',
		textblaze: 'textblaze',
		macos: 'macos',
		ahk: 'ahk',
		csv: 'csv',
		ergoptia: 'ergoptia'
	});
	// Product names, the same in every language; Ergoptia's own export needs none.
	const FORMAT_LABEL = Object.freeze({
		espanso: 'Espanso',
		textexpander: 'TextExpander',
		alfred: 'Alfred',
		raycast: 'Raycast',
		textblaze: 'Text Blaze',
		macos: 'macOS',
		ahk: 'AutoHotkey',
		csv: 'CSV'
	});
	// Reasons are locale-key suffixes the editor names (editor.hotstrings.import_reason_*).
	const REASON = Object.freeze({
		unreadable: 'unreadable',
		noTrigger: 'no_trigger',
		noOutput: 'no_output',
		script: 'script',
		untranslated: 'untranslated',
		badFile: 'bad_file',
		unknownFormat: 'unknown_format',
		rich: 'rich'
	});
	// strftime → the shared date tokens (_shared/hotstrings/data/template_variables.json).
	const STRFTIME = Object.freeze({
		Y: 'YYYY',
		y: 'YY',
		m: 'MM',
		d: 'DD',
		H: 'HH',
		M: 'mm',
		S: 'ss',
		a: 'ddd',
		A: 'dddd',
		b: 'MMM',
		B: 'MMMM'
	});
	// ICU (Alfred, Raycast) → the shared date tokens, longest first.
	const ICU = Object.freeze([
		['yyyy', 'YYYY'],
		['yy', 'YY'],
		['MMMM', 'MMMM'],
		['MMM', 'MMM'],
		['MM', 'MM'],
		['dd', 'DD'],
		['EEEE', 'dddd'],
		['EEE', 'ddd'],
		['HH', 'HH'],
		['mm', 'mm'],
		['ss', 'ss']
	]);
	// moment.js (Text Blaze) uses the shared tokens already.
	const MOMENT = Object.freeze(
		['YYYY', 'YY', 'MMMM', 'MMM', 'MM', 'DD', 'dddd', 'ddd', 'HH', 'mm', 'ss'].map((t) => [t, t])
	);
	const CSV_TRIGGER = /^(abbreviation|abbr|shortcut|keyword|trigger|snippet\s*abbreviation)$/i;
	const CSV_OUTPUT = /^(content|text|snippet|phrase|replacement|expansion|plain\s*text|value)$/i;
	const CSV_GROUP = /^(label|folder|group|category|collection|section)$/i;
	// The guard a spreadsheet puts before a field that would read as a formula.
	const CSV_APOSTROPHE = /^'(?=[=+\-@0-9])/;
	const TEXTEXPANDER_SCRIPT_TYPES = new Set(['2', '3', '4']);
	const ZIP_END = 0x06054b50;
	const ZIP_END_SIZE = 22;
	const ZIP_CENTRAL = 0x02014b50;
	const ZIP_STORED = 0;
	const ZIP_DEFLATED = 8;

	// ============================
	// ======= 2/ Results =========
	// ============================

	/**
	 * Starts the result of one source.
	 * @param {string} name - The file name, shown in the preview.
	 * @param {string|null} format - The recognised format.
	 * @returns {{name: string, format: string|null, entries: Object[], warnings: Object[], skipped: Object[]}}
	 */
	function source(name, format) {
		return { name, format, entries: [], warnings: [], skipped: [] };
	}

	/**
	 * Adds an entry, translating nothing: `output` is already in the editor's
	 * spelling.
	 * @param {Object} result - The source result.
	 * @param {Object} fields - { trigger, output, template, section, flags, line, note }.
	 */
	function addEntry(result, fields) {
		const trigger = (fields.trigger || '').trim();
		if (!trigger) {
			result.warnings.push({ line: fields.line || null, reason: REASON.noTrigger });
			return;
		}
		if (!fields.output) {
			result.warnings.push({ line: fields.line || null, reason: REASON.noOutput, trigger });
			return;
		}
		const flags = Object.assign(
			{ is_word: true, auto_expand: true, is_case_sensitive: false },
			fields.flags || {}
		);
		const entry = {
			trigger,
			output: fields.output,
			is_word: flags.is_word === true,
			auto_expand: flags.auto_expand === true,
			is_case_sensitive: flags.is_case_sensitive === true,
			final_result: false,
			is_case_sensitive_strict: flags.is_case_sensitive === true,
			section: fields.section || null,
			line: fields.line || null,
			// A variable without an equivalent: shown, never ticked by default.
			note: fields.note || null
		};
		if (fields.template) entry.template = true;
		result.entries.push(entry);
	}

	// ============================
	// ======= 3/ Text spelling ===
	// ============================

	/**
	 * Spells plain text as the editor stores a plain output: braces protected,
	 * line breaks as the Enter key.
	 * @param {string} text - The snippet text.
	 * @returns {string} The output.
	 */
	function plainOutput(text) {
		return String(text)
			.replace(/\r\n?/g, '\n')
			.replace(/[{}]/g, (c) => '{' + c + '}')
			.replace(/\n/g, '{Enter}');
	}

	/**
	 * Spells literal text inside a template: braces doubled, line breaks as
	 * {enter}.
	 * @param {string} text - Literal text.
	 * @returns {string} Template text.
	 */
	function templateLiteral(text) {
		return String(text)
			.replace(/\r\n?/g, '\n')
			.replace(/\{/g, '{{')
			.replace(/\}/g, '}}')
			.replace(/\n/g, '{enter}');
	}

	/**
	 * Builds an output from pieces of literal text and template tags.
	 * @param {Array<{text?: string, tag?: string}>} pieces - In order.
	 * @returns {{output: string, template: boolean}} The editor output.
	 */
	function assemble(pieces) {
		const template = pieces.some((p) => p.tag);
		if (!template) return { output: plainOutput(pieces.map((p) => p.text).join('')), template };
		return {
			output: pieces.map((p) => (p.tag ? p.tag : templateLiteral(p.text))).join(''),
			template
		};
	}

	/**
	 * Translates a date format with a token table.
	 * @param {string} format - The source format.
	 * @param {Array<[string,string]>} table - Source token → shared token, longest first.
	 * @returns {string|null} The shared format, or null when a letter has no equivalent.
	 */
	function translateTokens(format, table) {
		let out = '';
		let literal = '';
		const flush = () => {
			if (literal) out += /[A-Za-z]/.test(literal) ? '[' + literal + ']' : literal;
			literal = '';
		};
		for (let i = 0; i < format.length; ) {
			const hit = table.find(([from]) => format.startsWith(from, i));
			if (hit) {
				flush();
				out += hit[1];
				i += hit[0].length;
			} else if (/[A-Za-z]/.test(format[i]) && !/^'/.test(format[i])) {
				return null;
			} else {
				literal += format[i];
				i++;
			}
		}
		flush();
		return out;
	}

	/**
	 * Translates a strftime format (Espanso, TextExpander).
	 * @param {string} format - The format with % directives.
	 * @returns {string|null} The shared format, or null.
	 */
	function fromStrftime(format) {
		let out = '';
		for (let i = 0; i < format.length; i++) {
			if (format[i] !== '%') {
				out += /[A-Za-z]/.test(format[i]) ? '[' + format[i] + ']' : format[i];
				continue;
			}
			const token = STRFTIME[format[i + 1]];
			if (!token) return null;
			out += token;
			i++;
		}
		return out;
	}

	/**
	 * Protects the characters the template language reserves inside a tag.
	 * @param {string} argument - A tag argument.
	 * @returns {string} The protected argument.
	 */
	function tagArgument(argument) {
		return argument.replace(/[{}|,=~\\]/g, (c) => '\\' + c);
	}

	/** @returns {string} The date tag for a shared format. */
	function dateTag(format) {
		return '{date:' + tagArgument(format) + '}';
	}

	// ============================
	// ======= 4/ Small parsers ===
	// ============================

	/**
	 * Reads a CSV text (comma, semicolon or tab, detected on the first line).
	 * @param {string} text - The CSV text.
	 * @returns {{rows: string[][], lines: number[]}} The rows and their first line numbers.
	 */
	function readCsv(text) {
		const firstLine = text.split(/\r?\n/, 1)[0];
		const counts = [',', ';', '\t'].map((d) => [d, firstLine.split(d).length]);
		const delimiter = counts.sort((a, b) => b[1] - a[1])[0][0];
		const rows = [];
		const lines = [];
		let row = [];
		let field = '';
		let quoted = false;
		let line = 1;
		let rowLine = 1;
		for (let i = 0; i < text.length; i++) {
			const c = text[i];
			if (quoted) {
				if (c === '"' && text[i + 1] === '"') {
					field += '"';
					i++;
				} else if (c === '"') quoted = false;
				else {
					if (c === '\n') line++;
					field += c;
				}
			} else if (c === '"' && field === '') quoted = true;
			else if (c === delimiter) {
				row.push(field);
				field = '';
			} else if (c === '\n' || c === '\r') {
				if (c === '\r' && text[i + 1] === '\n') i++;
				row.push(field);
				rows.push(row);
				lines.push(rowLine);
				row = [];
				field = '';
				line++;
				rowLine = line;
			} else field += c;
		}
		if (field !== '' || row.length) {
			row.push(field);
			rows.push(row);
			lines.push(rowLine);
		}
		return { rows, lines };
	}

	/** Decodes the five XML entities and numeric references. */
	function xmlText(text) {
		return text
			.replace(/&#x([0-9a-f]+);/gi, (_, h) => String.fromCodePoint(parseInt(h, 16)))
			.replace(/&#(\d+);/g, (_, d) => String.fromCodePoint(parseInt(d, 10)))
			.replace(/&lt;/g, '<')
			.replace(/&gt;/g, '>')
			.replace(/&quot;/g, '"')
			.replace(/&apos;/g, "'")
			.replace(/&amp;/g, '&');
	}

	/**
	 * Reads an XML property list into plain values (dict, array, string,
	 * integer, real, true, false, data, date).
	 * @param {string} text - The plist XML.
	 * @returns {*} The root value.
	 */
	function readPlist(text) {
		const tokens = text.match(/<\/?[a-z]+\s*\/?>|[^<]+/gi) || [];
		let i = 0;
		const next = () => tokens[i++];
		const value = (open) => {
			const tag = open.replace(/[<>/\s]/g, '');
			if (/\/>$/.test(open)) return tag === 'true' ? true : tag === 'false' ? false : '';
			if (tag === 'dict') {
				const out = {};
				for (let t = next(); t && t !== '</dict>'; t = next()) {
					if (t.trim() === '') continue;
					if (t !== '<key>') throw new Error('plist: key expected');
					const key = xmlText(next());
					next();
					let v = next();
					while (v && v.trim() === '') v = next();
					out[key] = value(v);
				}
				return out;
			}
			if (tag === 'array') {
				const out = [];
				for (let t = next(); t && t !== '</array>'; t = next()) {
					if (t.trim() !== '') out.push(value(t));
				}
				return out;
			}
			let content = '';
			let t = next();
			if (t === '</' + tag + '>') return '';
			content = t;
			next();
			return xmlText(content);
		};
		for (let t = next(); t; t = next()) {
			if (/^<(dict|array)>$/.test(t)) return value(t);
		}
		throw new Error('plist: no root');
	}

	/**
	 * Reads the YAML subset of Espanso match files: nested maps and lists,
	 * plain, single- and double-quoted scalars, and | or > block scalars.
	 * @param {string} text - The YAML text.
	 * @returns {*} The root value.
	 */
	function readYaml(text) {
		const lines = text.split(/\r?\n/).map((raw, n) => ({ raw, n: n + 1 }));
		let i = 0;
		const indentOf = (s) => s.match(/^ */)[0].length;
		const meaningful = (l) => l && !/^\s*(#.*)?$/.test(l.raw);
		const skip = () => {
			while (i < lines.length && !meaningful(lines[i])) i++;
		};
		const scalar = (s) => {
			s = s.trim();
			if (s.startsWith('"')) return JSON.parse(s.replace(/\\(?!["\\/bfnrtu])/g, '\\\\'));
			if (s.startsWith("'")) return s.slice(1, -1).replace(/''/g, "'");
			const bare = s.replace(/\s+#.*$/, '');
			if (bare === 'true') return true;
			if (bare === 'false') return false;
			if (bare === '' || bare === '~' || bare === 'null') return null;
			if (/^-?\d+(\.\d+)?$/.test(bare)) return Number(bare);
			if (/^\[.*\]$/.test(bare))
				return bare
					.slice(1, -1)
					.split(',')
					.map((x) => scalar(x))
					.filter((x) => x !== null);
			return bare;
		};
		const block = (style, parentIndent) => {
			const body = [];
			let indent = null;
			while (i < lines.length) {
				const l = lines[i].raw;
				if (l.trim() !== '' && indentOf(l) <= parentIndent) break;
				if (indent === null && l.trim() !== '') indent = indentOf(l);
				body.push(l.trim() === '' ? '' : l.slice(indent || 0));
				i++;
			}
			while (body.length && body[body.length - 1] === '') body.pop();
			const keep = /\+$/.test(style);
			const strip = /-$/.test(style);
			const joined = style[0] === '>' ? body.join(' ').replace(/ ?\n ?/g, '\n') : body.join('\n');
			return strip ? joined : joined + (keep ? '\n' : '\n');
		};
		const valueAt = (rest, indent) => {
			const t = rest.trim();
			if (/^[|>][+-]?$/.test(t)) return block(t, indent);
			if (t !== '') return scalar(t);
			skip();
			if (i >= lines.length) return null;
			const child = indentOf(lines[i].raw);
			if (child < indent || (child === indent && !/^\s*- /.test(lines[i].raw))) return null;
			return node(child);
		};
		const node = (indent) => {
			skip();
			const first = lines[i];
			if (/^\s*- ?/.test(first.raw) && indentOf(first.raw) === indent) {
				const list = [];
				while (i < lines.length) {
					skip();
					if (i >= lines.length) break;
					const l = lines[i];
					if (indentOf(l.raw) !== indent || !/^\s*-( |$)/.test(l.raw)) break;
					const after = l.raw.slice(indent + 1);
					const inner = indent + 1 + indentOf(after);
					if (/^\s*[^\s"'][^:]*:( |$)/.test(after)) {
						// « - key: value » opens a map at the item's indent.
						lines[i] = { raw: ' '.repeat(inner) + after.trimStart(), n: l.n, item: l.n };
						const m = node(inner);
						m.__line = l.n;
						list.push(m);
					} else {
						i++;
						list.push(valueAt(after, indent));
					}
				}
				return list;
			}
			const map = {};
			while (i < lines.length) {
				skip();
				if (i >= lines.length) break;
				const l = lines[i];
				if (indentOf(l.raw) !== indent) break;
				const m = l.raw.match(/^\s*("[^"]*"|'[^']*'|[^:]+?)\s*:(?: (.*)|$)/);
				if (!m) throw Object.assign(new Error('yaml'), { line: l.n });
				i++;
				map[scalar(m[1])] = valueAt(m[2] || '', indent);
			}
			return map;
		};
		skip();
		return i < lines.length ? node(indentOf(lines[i].raw)) : null;
	}

	// ============================
	// ======= 5/ Sources =========
	// ============================

	/**
	 * Espanso: `matches` with `trigger`/`triggers`, `replace`, `vars`, `word`.
	 * @param {string} text - The YAML file.
	 * @param {string} name - The file name, used as the section.
	 * @returns {Object} The source result.
	 */
	function fromEspanso(text, name) {
		const result = source(name, FORMAT.espanso);
		let doc;
		try {
			doc = readYaml(text);
		} catch (error) {
			result.warnings.push({ line: error.line || null, reason: REASON.badFile });
			return result;
		}
		const section = stem(name);
		const globals = varTable((doc && doc.global_vars) || []);
		((doc && doc.matches) || []).forEach((match) => {
			const line = match && match.__line;
			if (!match || typeof match !== 'object') {
				result.warnings.push({ line, reason: REASON.unreadable });
				return;
			}
			const triggers = match.triggers || (match.trigger ? [match.trigger] : []);
			if (!triggers.length && !match.regex) {
				result.warnings.push({ line, reason: REASON.noTrigger });
				return;
			}
			if (match.regex) {
				result.skipped.push({ trigger: match.regex, reason: REASON.script, line });
				return;
			}
			if (match.html || match.markdown || match.image_path) {
				result.skipped.push({ trigger: triggers[0] || '', reason: REASON.rich, line });
				return;
			}
			const vars = Object.assign({}, globals, varTable(match.vars || []));
			const translated = espansoText(String(match.replace || ''), vars);
			triggers.forEach((trigger) => {
				if (translated.script) {
					result.skipped.push({ trigger, reason: REASON.script, line });
					return;
				}
				addEntry(result, {
					trigger,
					output: translated.output,
					template: translated.template,
					note: translated.note,
					section,
					line,
					// Espanso expands as soon as the trigger is typed, inside a word
					// unless the match says `word: true`.
					flags: { is_word: match.word === true, auto_expand: true }
				});
			});
		});
		return result;
	}

	/** Indexes Espanso variables by name. */
	function varTable(list) {
		const out = {};
		(Array.isArray(list) ? list : []).forEach((v) => {
			if (v && v.name) out[v.name] = v;
		});
		return out;
	}

	/**
	 * Translates an Espanso replacement.
	 * @returns {{output: string, template: boolean, script: boolean, note: string|null}}
	 */
	function espansoText(text, vars) {
		const pieces = [];
		let note = null;
		let script = false;
		const re = /\$\|\$|\{\{\s*([\w.]+)\s*\}\}/g;
		let last = 0;
		let m;
		while ((m = re.exec(text)) !== null) {
			pieces.push({ text: text.slice(last, m.index) });
			last = re.lastIndex;
			if (m[0] === '$|$') {
				pieces.push({ tag: '{cursor}' });
				continue;
			}
			const v = vars[m[1]];
			const type = v ? v.type : m[1] === 'clipboard' ? 'clipboard' : null;
			if (type === 'clipboard') pieces.push({ tag: '{clipboard}' });
			else if (type === 'date' && v.params && v.params.format) {
				const format = fromStrftime(String(v.params.format));
				if (format) pieces.push({ tag: dateTag(format) });
				else {
					note = REASON.untranslated;
					pieces.push({ text: m[0] });
				}
			} else if (type === 'shell' || type === 'script') {
				script = true;
			} else {
				note = REASON.untranslated;
				pieces.push({ text: m[0] });
			}
		}
		pieces.push({ text: text.slice(last) });
		return Object.assign(assemble(pieces), { script, note });
	}

	/**
	 * Translates the % placeholders of TextExpander.
	 * @returns {{output: string, template: boolean, note: string|null}}
	 */
	function textExpanderText(text) {
		const pieces = [];
		let note = null;
		const re = /%clipboard|%\||(?:%[YymdHMSaAbB](?:[^%\s\w]{0,3})?)+|%[a-zA-Z]+(?::[^%]*)?%?/g;
		let last = 0;
		let m;
		while ((m = re.exec(text)) !== null) {
			pieces.push({ text: text.slice(last, m.index) });
			last = re.lastIndex;
			if (m[0] === '%clipboard') pieces.push({ tag: '{clipboard}' });
			else if (m[0] === '%|') pieces.push({ tag: '{cursor}' });
			else {
				const trailing = m[0].match(/[^%\w]*$/)[0];
				const core = m[0].slice(0, m[0].length - trailing.length);
				const format = /^(%[YymdHMSaAbB][^%\s\w]{0,3})+$/.test(core) ? fromStrftime(core) : null;
				if (format) {
					pieces.push({ tag: dateTag(format) });
					pieces.push({ text: trailing });
				} else {
					note = REASON.untranslated;
					pieces.push({ text: m[0] });
				}
			}
		}
		pieces.push({ text: text.slice(last) });
		return Object.assign(assemble(pieces), { note });
	}

	/**
	 * Translates the {braces} of Alfred, Raycast and Text Blaze.
	 * @param {string} text - The snippet.
	 * @param {Array<[string,string]>} dateTable - The source date tokens.
	 * @returns {{output: string, template: boolean, note: string|null, script: boolean}}
	 */
	function braceText(text, dateTable) {
		const pieces = [];
		let note = null;
		let script = false;
		const re = /\{([^{}]*)\}/g;
		let last = 0;
		let m;
		while ((m = re.exec(text)) !== null) {
			pieces.push({ text: text.slice(last, m.index) });
			last = re.lastIndex;
			const body = m[1].trim();
			const named = body.match(/^(\w+)\s*(?::\s*(.*)|\s+format\s*=\s*"([^"]*)")?$/);
			const word = named ? named[1].toLowerCase() : '';
			const argument = named ? (named[2] !== undefined ? named[2] : named[3]) : undefined;
			if (body.startsWith('=') || /^(run|import|button|click)\b/i.test(body)) {
				script = true;
			} else if (word === 'clipboard' && argument === undefined) {
				pieces.push({ tag: '{clipboard}' });
			} else if (word === 'cursor' && argument === undefined) {
				pieces.push({ tag: '{cursor}' });
			} else if ((word === 'date' || word === 'time') && argument !== undefined) {
				const format = translateTokens(argument.trim(), dateTable);
				if (format) pieces.push({ tag: dateTag(format) });
				else {
					note = REASON.untranslated;
					pieces.push({ text: m[0] });
				}
			} else if (word === 'uuid' && argument === undefined) {
				pieces.push({ tag: '{uuid}' });
			} else {
				note = REASON.untranslated;
				pieces.push({ text: m[0] });
			}
		}
		pieces.push({ text: text.slice(last) });
		return Object.assign(assemble(pieces), { note, script });
	}

	/** TextExpander: a plist (.textexpander, Settings) or snippets in groups. */
	function fromTextExpander(text, name) {
		const result = source(name, FORMAT.textexpander);
		let root;
		try {
			root = readPlist(text);
		} catch (_) {
			result.warnings.push({ line: null, reason: REASON.badFile });
			return result;
		}
		const groups = [];
		const walk = (node, group) => {
			if (Array.isArray(node)) node.forEach((n) => walk(n, group));
			else if (node && typeof node === 'object') {
				const here = node.groupInfo && node.groupInfo.groupName ? node.groupInfo.groupName : group;
				if (node.abbreviation !== undefined) groups.push({ snippet: node, group: here });
				Object.keys(node).forEach((k) => walk(node[k], here));
			}
		};
		walk(root, stem(name));
		groups.forEach(({ snippet, group }, index) => {
			const trigger = String(snippet.abbreviation || '');
			if (TEXTEXPANDER_SCRIPT_TYPES.has(String(snippet.snippetType))) {
				result.skipped.push({ trigger, reason: REASON.script, line: index + 1 });
				return;
			}
			const t = textExpanderText(String(snippet.plainText || snippet.snippetPlainText || ''));
			addEntry(result, {
				trigger,
				output: t.output,
				template: t.template,
				note: t.note,
				section: group,
				line: index + 1
			});
		});
		return result;
	}

	/** macOS text replacements: an array of { phrase, shortcut }. */
	function fromMacos(text, name) {
		const result = source(name, FORMAT.macos);
		let root;
		try {
			root = readPlist(text);
		} catch (_) {
			result.warnings.push({ line: null, reason: REASON.badFile });
			return result;
		}
		(Array.isArray(root) ? root : []).forEach((item, index) => {
			addEntry(result, {
				trigger: item && item.shortcut,
				output: item && item.phrase ? plainOutput(item.phrase) : '',
				line: index + 1,
				// macOS replaces a shortcut once a word ends.
				flags: { is_word: true, auto_expand: false }
			});
		});
		return result;
	}

	/** Alfred: one snippet JSON, as the .alfredsnippets archive holds them. */
	function fromAlfred(text, name, collection) {
		const result = source(name, FORMAT.alfred);
		let item;
		try {
			item = JSON.parse(text).alfredsnippet;
		} catch (_) {
			result.warnings.push({ line: null, reason: REASON.badFile });
			return result;
		}
		const t = braceText(String(item.snippet || ''), ICU);
		if (t.script) result.skipped.push({ trigger: item.keyword || '', reason: REASON.script });
		else
			addEntry(result, {
				trigger: item.keyword,
				output: t.output,
				template: t.template,
				note: t.note,
				section: collection || null,
				flags: { auto_expand: item.dontautoexpand !== true }
			});
		return result;
	}

	/** Raycast: an array of { name, text, keyword }. */
	function fromRaycast(list, name) {
		const result = source(name, FORMAT.raycast);
		list.forEach((item, index) => {
			const t = braceText(String((item && item.text) || ''), ICU);
			if (t.script) result.skipped.push({ trigger: item.keyword || '', reason: REASON.script });
			else
				addEntry(result, {
					trigger: item && item.keyword,
					output: t.output,
					template: t.template,
					note: t.note,
					line: index + 1
				});
		});
		return result;
	}

	/** Text Blaze: { folders: [{ name, snippets: [{ shortcut, text }] }] }. */
	function fromTextBlaze(doc, name) {
		const result = source(name, FORMAT.textblaze);
		(doc.folders || []).forEach((folder) => {
			(folder.snippets || []).forEach((item, index) => {
				const t = braceText(String(item.text || item.content || ''), MOMENT);
				if (t.script) result.skipped.push({ trigger: item.shortcut || '', reason: REASON.script });
				else
					addEntry(result, {
						trigger: item.shortcut,
						output: t.output,
						template: t.template,
						note: t.note,
						section: folder.name || null,
						line: index + 1
					});
			});
		});
		return result;
	}

	/** Ergoptia's own library export: { format, sections: [{ name, description, entries }] }. */
	function fromErgoptia(doc, name) {
		const result = source(name, FORMAT.ergoptia);
		(doc.sections || []).forEach((section) => {
			(section.entries || []).forEach((entry, index) => {
				if (!entry || typeof entry.trigger !== 'string' || typeof entry.output !== 'string') {
					result.warnings.push({ line: index + 1, reason: REASON.unreadable });
					return;
				}
				addEntry(result, {
					trigger: entry.trigger,
					output: entry.output,
					template: entry.template === true,
					section: section.description || section.name || null,
					line: index + 1,
					flags: entry
				});
			});
		});
		return result;
	}

	/**
	 * AutoHotkey hotstrings: `:options:trigger::replacement`, continuation
	 * sections, and the code ones (option X, or a body that runs commands),
	 * which are skipped.
	 */
	function fromAhk(text, name) {
		const result = source(name, FORMAT.ahk);
		const lines = text.split(/\r?\n/);
		const unescape = (s) =>
			s.replace(/`(.)/g, (_, c) => ({ n: '\n', t: '\t', r: '', '`': '`', ';': ';' })[c] ?? c);
		for (let i = 0; i < lines.length; i++) {
			const m = lines[i].match(/^\s*:([^:\n]*):(.+?)::(.*)$/);
			if (!m) continue;
			const options = m[1];
			const trigger = unescape(m[2]);
			let body = m[3].replace(/\s+;.*$/, '');
			const line = i + 1;
			if (/x/i.test(options)) {
				result.skipped.push({ trigger, reason: REASON.script, line });
				continue;
			}
			if (body.trim() === '') {
				// A continuation section in parentheses is text; anything else is code.
				let j = i + 1;
				while (j < lines.length && lines[j].trim() === '') j++;
				if (j < lines.length && /^\s*\(/.test(lines[j])) {
					const parts = [];
					let k = j + 1;
					while (k < lines.length && !/^\s*\)/.test(lines[k])) parts.push(lines[k++]);
					if (k >= lines.length) {
						result.warnings.push({ line, reason: REASON.unreadable, trigger });
						break;
					}
					body = parts.join('\n');
					i = k;
				} else {
					result.skipped.push({ trigger, reason: REASON.script, line });
					while (j < lines.length && !/^\s*return\b/i.test(lines[j])) j++;
					i = j;
					continue;
				}
			}
			// R (raw) and T (text) send the body as written; otherwise braces
			// name keys, as the shared output grammar reads them.
			const raw = /[rt](?!0)/i.test(options);
			const output = raw
				? plainOutput(unescape(body))
				: unescape(body).replace(/\r\n?/g, '\n').replace(/\n/g, '{Enter}');
			addEntry(result, {
				trigger,
				output,
				line,
				flags: {
					auto_expand: options.includes('*') && !/\*0/.test(options),
					is_word: !options.includes('?'),
					is_case_sensitive: /c(?!0|1)/i.test(options)
				}
			});
		}
		return result;
	}

	/** Any CSV: a header names the columns, else trigger, text, folder. */
	function fromCsv(text, name) {
		const result = source(name, FORMAT.csv);
		const { rows, lines } = readCsv(text.replace(/^\uFEFF/, ''));
		if (!rows.length) return result;
		let ti = 0;
		let oi = 1;
		let gi = 2;
		let start = 0;
		const header = rows[0].map((h) => h.trim());
		if (header.some((h) => CSV_TRIGGER.test(h)) && header.some((h) => CSV_OUTPUT.test(h))) {
			ti = header.findIndex((h) => CSV_TRIGGER.test(h));
			oi = header.findIndex((h) => CSV_OUTPUT.test(h));
			gi = header.findIndex((h) => CSV_GROUP.test(h));
			start = 1;
		}
		for (let r = start; r < rows.length; r++) {
			const row = rows[r].map((f) => f.replace(CSV_APOSTROPHE, ''));
			if (row.length === 1 && row[0].trim() === '') continue;
			if (row.length <= Math.max(ti, oi)) {
				result.warnings.push({ line: lines[r], reason: REASON.unreadable });
				continue;
			}
			addEntry(result, {
				trigger: row[ti],
				output: plainOutput(row[oi]),
				section: gi >= 0 && row[gi] ? row[gi].trim() : null,
				line: lines[r]
			});
		}
		return result;
	}

	// ============================
	// ======= 6/ Detection =======
	// ============================

	/** @returns {string} The file name without folders and extension. */
	function stem(name) {
		return String(name || '')
			.split(/[\\/]/)
			.pop()
			.replace(/\.[^.]+$/, '');
	}

	/**
	 * Recognises a format from the content (the name only breaks ties).
	 * @param {string} name - The file name.
	 * @param {string} text - The file text.
	 * @returns {string|null} A FORMAT value, or null.
	 */
	function detect(name, text) {
		const t = String(text || '').replace(/^\uFEFF/, '');
		const head = t.trimStart();
		if (head.startsWith('{') || head.startsWith('[')) {
			try {
				const doc = JSON.parse(t);
				if (doc && doc.format && String(doc.format).startsWith('ergoptia-hotstrings'))
					return FORMAT.ergoptia;
				if (doc && doc.alfredsnippet) return FORMAT.alfred;
				if (doc && Array.isArray(doc.folders)) return FORMAT.textblaze;
				if (Array.isArray(doc) && doc.some((x) => x && 'keyword' in x && 'text' in x))
					return FORMAT.raycast;
			} catch (_) {
				return null;
			}
			return null;
		}
		if (head.startsWith('<?xml') || head.startsWith('<plist')) {
			if (/<key>abbreviation<\/key>/.test(t)) return FORMAT.textexpander;
			if (/<key>shortcut<\/key>/.test(t) && /<key>phrase<\/key>/.test(t)) return FORMAT.macos;
			return null;
		}
		if (/^\s*(matches|global_vars)\s*:/m.test(t)) return FORMAT.espanso;
		if (/^\s*:[^:\n]*:[^\n]+?::/m.test(t)) return FORMAT.ahk;
		if (/\.(csv|tsv|txt)$/i.test(name) || /[,;\t]/.test(t.split(/\r?\n/, 1)[0])) return FORMAT.csv;
		return null;
	}

	/**
	 * Reads one text file of any supported format.
	 * @param {string} name - The file name.
	 * @param {string} text - The file text.
	 * @param {string} [collection] - The archive it came from, as the section.
	 * @returns {Object} The source result.
	 */
	function parse(name, text, collection) {
		const format = detect(name, text);
		const body = String(text || '').replace(/^\uFEFF/, '');
		switch (format) {
			case FORMAT.espanso:
				return fromEspanso(body, name);
			case FORMAT.textexpander:
				return fromTextExpander(body, name);
			case FORMAT.macos:
				return fromMacos(body, name);
			case FORMAT.alfred:
				return fromAlfred(body, name, collection);
			case FORMAT.raycast:
				return fromRaycast(JSON.parse(body), name);
			case FORMAT.textblaze:
				return fromTextBlaze(JSON.parse(body), name);
			case FORMAT.ergoptia:
				return fromErgoptia(JSON.parse(body), name);
			case FORMAT.ahk:
				return fromAhk(body, name);
			case FORMAT.csv:
				return fromCsv(body, name);
			default: {
				const result = source(name, null);
				result.warnings.push({ line: null, reason: REASON.unknownFormat });
				return result;
			}
		}
	}

	// ============================
	// ======= 7/ Archives ========
	// ============================

	/**
	 * Lists the files of a ZIP archive (an .alfredsnippets collection), read
	 * through its central directory, which holds the sizes even when the local
	 * headers defer them to a data descriptor.
	 * @param {ArrayBuffer} buffer - The archive bytes.
	 * @returns {Promise<{name: string, text: string}[]>} The files, decoded as UTF-8.
	 */
	async function unzip(buffer) {
		const view = new DataView(buffer);
		const bytes = new Uint8Array(buffer);
		const decoder = new TextDecoder('utf-8');
		let end = -1;
		for (let at = bytes.length - ZIP_END_SIZE; at >= 0; at--) {
			if (view.getUint32(at, true) === ZIP_END) {
				end = at;
				break;
			}
		}
		if (end < 0) throw new Error('zip: no central directory');
		const count = view.getUint16(end + 10, true);
		let at = view.getUint32(end + 16, true);
		const files = [];
		for (let n = 0; n < count; n++) {
			if (view.getUint32(at, true) !== ZIP_CENTRAL) throw new Error('zip: bad central entry');
			const method = view.getUint16(at + 10, true);
			const size = view.getUint32(at + 20, true);
			const nameLength = view.getUint16(at + 28, true);
			const extraLength = view.getUint16(at + 30, true);
			const commentLength = view.getUint16(at + 32, true);
			const local = view.getUint32(at + 42, true);
			const name = decoder.decode(bytes.subarray(at + 46, at + 46 + nameLength));
			at += 46 + nameLength + extraLength + commentLength;
			if (name.endsWith('/')) continue;
			const start =
				local + 30 + view.getUint16(local + 26, true) + view.getUint16(local + 28, true);
			const data = bytes.subarray(start, start + size);
			let raw;
			if (method === ZIP_STORED) raw = data;
			else if (method === ZIP_DEFLATED) {
				const stream = new Blob([data])
					.stream()
					.pipeThrough(new DecompressionStream('deflate-raw'));
				raw = new Uint8Array(await new Response(stream).arrayBuffer());
			} else throw new Error('zip: method ' + method);
			files.push({ name, text: decoder.decode(raw) });
		}
		return files;
	}

	return Object.freeze({
		FORMAT,
		FORMAT_LABEL,
		REASON,
		detect,
		parse,
		unzip,
		readYaml,
		readCsv,
		readPlist
	});
})();
