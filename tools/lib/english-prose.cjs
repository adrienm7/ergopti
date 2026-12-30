// tools/lib/english-prose.cjs

/**
 * ==============================================================================
 * MODULE: English Prose of a File
 * DESCRIPTION:
 * Finds the stretches of a tracked file that are English sentences: the texts of
 * the English catalogs and pages, the paragraphs of a document, the comments of
 * a source file and the sentences in its strings (logs, errors, test names).
 *
 * FEATURES & RATIONALE:
 * 1. Code is not prose: identifiers, keys, paths, values, code spans and fences
 *    are left out, since a check that touched them would ask to break them.
 * 2. Other languages are not English: a stretch counts only when its small
 *    words are English ones. « Utiliser le centre » shares its spelling with
 *    British words and stays as it is.
 * 3. A quotation of five words or more keeps the spelling of its author, except in
 *    a catalog, whose every word is ours.
 * 4. A string is a sentence from three words on: shorter ones are states, keys
 *    and wire values (« cancelled »).
 * ==============================================================================
 */

'use strict';

const acorn = require('acorn');

const ENGLISH = new Set(
	(
		'a an the of to is are was were be been and or in into for with without that this these those it its not no ' +
		'on by from as at when while which who whose than then only one every each any all has have had does do ' +
		'can could must may should would will never still there here them they their what how why if but so'
	).split(' ')
);
const FOREIGN = new Set(
	(
		'le la les des une un est sont pour dans sur avec qui que du et au aux ne pas par ce cette il elle nous vous ' +
		'votre vos ses son sa leur mais ou der die und das nicht mit ist el los las para una del por con che per ' +
		'della il lo gli het een van de en niet och att det som'
	).split(' ')
);
const MIN_STRING_WORDS = 3;
const MIN_QUOTATION_WORDS = 5;

/**
 * Whether a text reads as English rather than another language.
 * @param {string} text
 * @param {boolean} [unsure=false] The answer for a text without small words.
 */
function isEnglish(text, unsure = false) {
	let english = 0;
	let foreign = 0;
	for (const [word] of text.toLowerCase().matchAll(/[a-zà-öø-ÿ]+/g)) {
		if (ENGLISH.has(word)) english++;
		else if (FOREIGN.has(word)) foreign++;
	}
	if (english === foreign) return english === 0 ? unsure : false;
	return english > foreign;
}

// Code inside a paragraph or a comment, and the values of a directive.
const INLINE_CODE = /`+[^`]*`+|\b(?:https?|file):\/\/\S+|<[^<>\n]*>|\b[\w-]+="[^"\n]*"/;
// A text quoted as it stands on a screen: in English or in another language.
const QUOTATION = /«[^»]*»|“[^”]*”|"(?:[^"\n]|\n(?!\s*\n)){4,}"/;
const APART = new RegExp(`${INLINE_CODE.source}|${QUOTATION.source}`, 'g');

/**
 * Splits a stretch around the code and the quotations it holds: those in another
 * language, and the long ones, which are somebody else's words.
 * @param {string} text
 * @param {number} start
 * @param {number} end
 * @param {boolean} [ours=false] Whether every quoted word is ours.
 */
function outsideCode(text, start, end, ours = false) {
	const spans = [];
	let from = start;
	for (const match of text.slice(start, end).matchAll(APART)) {
		const [whole] = match;
		// Between guillemets a French label is the rule: it takes a clear sign to
		// be English. Between other quotes it takes one to be foreign.
		const quoted = /^[«“"]/.test(whole);
		const long = whole.trim().split(/\s+/).length >= MIN_QUOTATION_WORDS;
		if (quoted && (ours || !long) && isEnglish(whole, !whole.startsWith('«'))) continue;
		if (match.index + start > from) spans.push([from, match.index + start]);
		from = match.index + start + whole.length;
	}
	if (from < end) spans.push([from, end]);
	return spans;
}

/** Keeps a stretch when it is English, without its code. */
function english(text, start, end, unsure) {
	return isEnglish(text.slice(start, end), unsure) ? outsideCode(text, start, end) : [];
}

// ======================================
// ======================================
// ======= 1/ Source file lexers ========
// ======================================
// ======================================

const DOUBLE = { open: '"', close: '"', escape: '\\' };
const SINGLE = { open: "'", close: "'", escape: '\\' };
const C_BLOCK = { open: '/*', close: '*/' };
const C_LIKE = { line: ['//'], block: [C_BLOCK], string: [DOUBLE, SINGLE] };
const HASH = { line: ['#'], spaced: true, block: [], string: [DOUBLE, SINGLE] };

/** How each language writes a comment and a one-line string. */
const LANGUAGES = {
	c: C_LIKE,
	cpp: C_LIKE,
	cs: C_LIKE,
	go: C_LIKE,
	h: C_LIKE,
	hpp: C_LIKE,
	java: C_LIKE,
	kt: C_LIKE,
	swift: C_LIKE,
	ts: C_LIKE,
	tsx: C_LIKE,
	css: { line: [], block: [C_BLOCK], string: [] },
	lua: {
		line: ['--'],
		block: [{ open: '--[[', close: ']]' }],
		text: [{ open: '[[', close: ']]' }],
		string: [DOUBLE, SINGLE]
	},
	ahk: {
		line: [';'],
		spaced: true,
		block: [C_BLOCK],
		string: [
			{ open: '"', close: '"', escape: '`' },
			{ open: "'", close: "'", escape: '`' }
		]
	},
	py: {
		line: ['#'],
		block: [],
		text: [
			{ open: '"""', close: '"""' },
			{ open: "'''", close: "'''" }
		],
		string: [DOUBLE, SINGLE]
	},
	sh: HASH,
	ps1: { ...HASH, block: [{ open: '<#', close: '#>' }], string: [{ ...DOUBLE, escape: '`' }] },
	yml: HASH,
	toml: HASH,
	sql: { line: ['--'], block: [C_BLOCK], string: [] },
	html: { line: [], block: [{ open: '<!--', close: '-->' }], string: [] }
};
LANGUAGES.xml = LANGUAGES.html;
LANGUAGES.mm = C_LIKE;
LANGUAGES.rc = C_LIKE;
LANGUAGES.applescript = {
	...LANGUAGES.sql,
	block: [{ open: '(*', close: '*)' }],
	string: [DOUBLE]
};
LANGUAGES.psm1 = LANGUAGES.ps1;
LANGUAGES.yaml = LANGUAGES.yml;
LANGUAGES.iss = LANGUAGES.ahk;

/** The comments and strings of a source file, in order. */
function lex(text, { line, spaced = false, block, text: long = [], string }) {
	const parts = [];
	let at = 0;
	const starts = (sign) => text.startsWith(sign, at);
	const until = (sign, from) => {
		const end = text.indexOf(sign, from);
		return end === -1 ? text.length : end;
	};
	while (at < text.length) {
		const opened = block.find(({ open }) => starts(open));
		if (opened) {
			const end = until(opened.close, at + opened.open.length);
			parts.push({ kind: 'comment', start: at, end });
			at = end + opened.close.length;
			continue;
		}
		const literal = long.find(({ open }) => starts(open));
		if (literal) {
			const end = until(literal.close, at + literal.open.length);
			parts.push({ kind: 'text', start: at + literal.open.length, end });
			at = end + literal.close.length;
			continue;
		}
		if (line.some(starts) && (!spaced || at === 0 || /\s/.test(text[at - 1]))) {
			const end = until('\n', at);
			parts.push({ kind: 'comment', start: at, end });
			at = end;
			continue;
		}
		const quoted = string.find(({ open }) => starts(open));
		if (quoted) {
			let end = at + 1;
			while (end < text.length && text[end] !== '\n' && !text.startsWith(quoted.close, end))
				end += text[end] === quoted.escape ? 2 : 1;
			// An apostrophe or a quote that never closes opens nothing.
			if (text[end] === '\n' || end >= text.length) {
				at++;
				continue;
			}
			parts.push({ kind: 'string', start: at + 1, end });
			at = end + 1;
			continue;
		}
		at++;
	}
	return parts;
}

/** The comments and strings of a JavaScript text, through its real grammar. */
function lexJavaScript(text) {
	const parts = [];
	const options = {
		ecmaVersion: 'latest',
		allowHashBang: true,
		allowReturnOutsideFunction: true,
		allowAwaitOutsideFunction: true,
		allowImportExportEverywhere: true,
		allowSuperOutsideMethod: true,
		onComment: (_block, _value, start, end) => parts.push({ kind: 'comment', start, end }),
		onToken: ({ type, start, end }) => {
			if (type.label === 'string') parts.push({ kind: 'string', start: start + 1, end: end - 1 });
			if (type.label === 'template') parts.push({ kind: 'string', start, end });
		}
	};
	try {
		acorn.parse(text, { ...options, sourceType: 'module' });
	} catch {
		parts.length = 0;
		acorn.parse(text, { ...options, sourceType: 'script' });
	}
	return parts.sort((a, b) => a.start - b.start);
}

// What a sentence for a reader does not hold and code, patterns and markup do.
const CODE_SIGNS = /[<>|\\^]|=>|==|\$\(|\(\?|\]\)|;\s*\S+\s*=|\b(?:SELECT|INSERT|CREATE)\b/;

/** Whether a string is a sentence, not a state, a key, a pattern or code. */
function isSentence(value) {
	const words = value.match(/[A-Za-z]+(?=[\s.,:;!?)]|$)/g) ?? [];
	return words.length >= MIN_STRING_WORDS && /\s/.test(value.trim()) && !CODE_SIGNS.test(value);
}

// A generator writes the comments of another file from its strings.
const WRITTEN_COMMENT = /^(?:\\[nt]|\s)*(?:;|--+|\/\/|#+|\*|\/\*+)(?:\s|$)/;

/** The English stretches of a string: its sentences and the comments it writes. */
function stringSpans(text, start, end) {
	const spans = [];
	let at = start;
	for (const line of text.slice(start, end).split('\n')) {
		const stop = at + line.length;
		if (WRITTEN_COMMENT.test(line)) spans.push(...english(text, at, stop, true));
		else if (isSentence(line)) spans.push(...english(text, at, stop, false));
		at = stop + 1;
	}
	return spans;
}

/** The English stretches of a source file's comments and strings. */
function sourceSpans(text, parts) {
	const spans = [];
	// Comment lines that follow each other are one paragraph: its language is
	// read on the whole.
	let paragraph = [];
	const close = () => {
		if (paragraph.length === 0) return;
		const whole = paragraph.map(({ start, end }) => text.slice(start, end)).join('\n');
		if (isEnglish(whole, true))
			for (const { start, end } of paragraph) spans.push(...outsideCode(text, start, end));
		paragraph = [];
	};
	for (const part of parts) {
		const last = paragraph.at(-1);
		if (last && (part.kind !== 'comment' || text.slice(last.end, part.start).trim() !== ''))
			close();
		if (part.kind === 'comment') paragraph.push(part);
		else if (part.kind === 'text') spans.push(...english(text, part.start, part.end, false));
		else spans.push(...stringSpans(text, part.start, part.end));
	}
	close();
	return spans;
}

// =============================
// =============================
// ======= 2/ Documents ========
// =============================
// =============================

const FENCE = /^\s*(```+|~~~+)/;
// The front matter fields a reader sees; the others are values.
const FRONT_FIELD = /^(title|description|summary|lead|question|answer|definition|label|name):\s*/;
const LINK_TARGET = /\]\((?:[^()\n]|\([^()\n]*\))*\)|^\s*\[[^\]]+\]:\s*\S+.*$/gm;

/** The English stretches of a Markdown document. */
function markdownSpans(text) {
	const spans = [];
	let fence = null;
	let at = 0;
	let front = text.startsWith('---\n') ? 0 : 2;
	let paragraph = [];
	const close = () => {
		if (paragraph.length === 0) return;
		const [start] = paragraph[0];
		const end = paragraph.at(-1)[1];
		if (isEnglish(text.slice(start, end), true)) {
			let from = start;
			for (const match of text.slice(start, end).matchAll(LINK_TARGET)) {
				spans.push(...outsideCode(text, from, start + match.index));
				from = start + match.index + match[0].length;
			}
			spans.push(...outsideCode(text, from, end));
		}
		paragraph = [];
	};
	for (const line of text.split('\n')) {
		const start = at;
		at += line.length + 1;
		if (front < 2) {
			if (line.trim() === '---') front++;
			const field = line.match(FRONT_FIELD);
			if (field) spans.push(...english(text, start + field[0].length, start + line.length, true));
			continue;
		}
		const mark = line.match(FENCE)?.[1];
		if (fence) {
			if (mark?.startsWith(fence)) fence = null;
			continue;
		}
		if (mark) {
			close();
			fence = mark;
			continue;
		}
		if (line.trim() === '') close();
		else paragraph.push([start, start + line.length]);
	}
	close();
	return spans;
}

// The fields of a data file that hold a text for a reader, whatever the file.
const TEXT_FIELD = /^(?:en|description|summary|reason|comment|_comment|note|notes|why|title)$/;

/**
 * The English stretches of a JSON file: every value of an English catalog; the
 * text fields and the sentences of any other.
 */
function jsonSpans(text, { everyValue, identifiers = [] }) {
	const spans = [];
	const TOKEN = /"((?:[^"\\]|\\.)*)"(\s*:)?|[{}[\],]/g;
	const keys = [];
	let key = null;
	for (const match of text.matchAll(TOKEN)) {
		const [whole, value, colon] = match;
		if (whole === '{' || whole === '[') {
			keys.push(key);
			continue;
		}
		if (whole === '}' || whole === ']') {
			key = keys.pop() ?? null;
			continue;
		}
		if (whole === ',') continue;
		if (colon) {
			key = value;
			continue;
		}
		if (identifiers.includes(key)) continue;
		const start = match.index + 1;
		if (everyValue)
			spans.push(...outsideCode(text, start, start + value.length, identifiers.length === 0));
		else if ([key, ...keys].some((name) => name && TEXT_FIELD.test(name)))
			spans.push(...english(text, start, start + value.length, key === 'en'));
		else if (isSentence(value)) spans.push(...english(text, start, start + value.length, false));
	}
	return spans;
}

const SCRIPT = /<script(?![^>]*lang="ts")[^>]*>([\s\S]*?)<\/script>/g;
const TYPED_SCRIPT = /<script[^>]*lang="ts"[^>]*>([\s\S]*?)<\/script>/g;
const STYLE = /<style[^>]*>([\s\S]*?)<\/style>/g;

/** The comments and strings of each block of a component: scripts, styles, markup. */
function componentBlocks(text) {
	const blocks = [];
	let markup = text;
	for (const [pattern, read] of [
		[SCRIPT, lexJavaScript],
		[TYPED_SCRIPT, (script) => lex(script, C_LIKE)],
		[STYLE, (style) => lex(style, LANGUAGES.css)]
	])
		for (const match of text.matchAll(pattern)) {
			const offset = match.index + match[0].indexOf('>') + 1;
			blocks.push(
				read(match[1]).map(({ kind, start, end }) => ({
					kind,
					start: start + offset,
					end: end + offset
				}))
			);
			markup =
				markup.slice(0, match.index) +
				' '.repeat(match[0].length) +
				markup.slice(match.index + match[0].length);
		}
	blocks.push(lex(markup, LANGUAGES.html));
	return blocks;
}

/** An English catalog or page: every value is a text. */
const isEnglishCatalog = (file) => /(?:^|\/)locales\/en\.json$|\/learn\/en\//.test(file);
/** The notes of a comparison: too short for their language to be recognized. */
const isComparison = (file) => /(?:^|\/)competitors\.json$/.test(file);

// A catalog or a page in another language: Norwegian « modeller » are models.
const OTHER_LANGUAGE = new RegExp(
	String.raw`(?:^|/)(?:locales/(?!en\.)[a-z]{2}(?:-[A-Za-z]+)?\.\w+$|(?:learn|legal)/(?!en/)[a-z]{2}/)` +
		String.raw`|\.(?!en\.)[a-z]{2}\.(?:md|json)$`
);

const JAVASCRIPT = /\.(?:js|cjs|mjs|jsx)$/;

/** The kind of a file: a dotted configuration file and a Git hook have the comments of a shell. */
const kindOf = (file) =>
	/(?:^|\/)\.[a-z]+$|^\.husky\/[a-z-]+$/.test(file) ? 'sh' : file.split('.').pop();

/**
 * The comments and strings of a source file, one list for each block that is
 * read apart (a component has several).
 * @param {string} file Repository-relative path: its extension names the language.
 * @param {string} text
 * @returns {Array<Array<{kind: 'comment'|'string'|'text', start: number, end: number}>>|null}
 *   Null for a file that is no source.
 */
function sourceBlocks(file, text) {
	const kind = kindOf(file);
	if (JAVASCRIPT.test(file)) return [lexJavaScript(text)];
	if (kind === 'svelte' || kind === 'html') return componentBlocks(text);
	return Object.hasOwn(LANGUAGES, kind) ? [lex(text, LANGUAGES[kind])] : null;
}

/**
 * The stretches of English prose of a file, in order.
 * @param {string} file Repository-relative path: its extension names the language.
 * @param {string} text
 * @returns {Array<[number, number]>|null} Null for a kind that holds none.
 */
function englishSpans(file, text) {
	if (OTHER_LANGUAGE.test(file)) return null;
	const kind = kindOf(file);
	let spans = null;
	if (kind === 'md') spans = markdownSpans(text);
	else if (kind === 'json')
		spans = jsonSpans(
			text,
			isComparison(file)
				? { everyValue: true, identifiers: ['key', 'id'] }
				: { everyValue: isEnglishCatalog(file) }
		);
	else spans = sourceBlocks(file, text)?.flatMap((parts) => sourceSpans(text, parts)) ?? null;
	return spans && spans.sort((a, b) => a[0] - b[0]);
}

/**
 * A text whose written line breaks and tabs are blanks, at the same places: in
 * « greyed.\\n\\nThe rows », the escape is no part of the words around it.
 * @param {string} file
 * @param {string} text
 */
function withoutEscapes(file, text) {
	return text.replace(file.endsWith('.ahk') ? /[`\\][nrt]/g : /\\[nrt]/g, '  ');
}

module.exports = { englishSpans, sourceBlocks, withoutEscapes };
