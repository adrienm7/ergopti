// tools/lib/quality/system-folder-code.cjs

/**
 * ==============================================================================
 * MODULE: System Folder Code
 * DESCRIPTION:
 * Says which tracked file is production code of one system's folder
 * (the windows, macos, linux, android and ios folders below a `src`, in the
 * app and in every package), and finds in it what skill `shared-first` keeps
 * out of such a folder: lists of strings, named number constants, texts and
 * regular expressions.
 *
 * FEATURES & RATIONALE:
 * 1. One reader for both gates: test-adapter-only-folders.cjs counts what
 *    each file holds, test-cross-language-duplicates.cjs compares what two
 *    systems both hold. They cannot disagree on what a literal is.
 * 2. Literals are normalized across Java, Swift, Lua, AutoHotkey and
 *    JavaScript: a quoted text is its content whatever the quotes, a constant
 *    name loses its case and its underscores (MAX_WORD and maxWord are one).
 * 3. A line that says `system-api: <reason>` holds a value of that system's
 *    own API (a virtual key, an Android flag) and is never counted.
 * 4. Comments are blanked first, so an example in a comment is not data.
 * 5. A copy that the generator writes from a package (`mounts` of the paths
 *    manifest) is no production code of its own: its source is read, once.
 * 6. What a Swift text interpolates is code: `"\(hours / 60) h"` holds no word a
 *    person reads. It is read apart, so that a text inside it still counts.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const repoPaths = require('../repo-paths.cjs');
const { stripComments } = require('../drivers/script-source.cjs');
const { mountFiles } = require('../../build/mounts/build-module-mounts.cjs');

const SYSTEMS = Object.freeze(['windows', 'macos', 'linux', 'android', 'ios']);
const EXTENSIONS = new Set(['.java', '.swift', '.lua', '.ahk', '.js', '.cjs', '.mjs', '.ts']);
/** Folders that are no system's production code; a Swift package names its tests `Tests`. */
const NOT_PRODUCTION = /(^|\/)([Tt]ests?|_generated|vendor|fixtures|node_modules)(\/|$)/;
/** A line that holds a value of the system's own API, with its reason. */
const SYSTEM_API = /system-api:\s*\S/;
/** Fewer strings than this in one list are arguments, not a list. */
const LIST_MIN = 5;
/** A set compared across systems: fewer are too common to mean a shared rule. */
const SET_MIN = 3;
/** A text a person reads: three words or more. */
const TEXT_WORDS = 3;
/**
 * A line that logs, throws or asserts: its words are a developer's, owned by the log vocabulary. The AutoHotkey
 * loggers carry their level in their name (LoggerInfo, KLR_PrefetchDebug), and Swift stops a program with fatalError.
 */
const DEVELOPER_LINE =
	/\b(log|Log|LOG|logger|Logger|print|println|NSLog|os_log|throw|Error|error|assert|Assert|warn|debug|trace|fail|OutputDebug|Logger(?:Trace|Debug|Info|Success|Start|Done|Warn|Error|Evidence|AppendBootstrapLine)|\w+Debug|fatalError|precondition|preconditionFailure|assertionFailure)\b/;

const STRING = String.raw`"(?:[^"\\\n]|\\.)*"|'(?:[^'\\\n]|\\.)*'`;
/** AutoHotkey escapes with a backtick: the text of a folder may end with a backslash. */
const AHK_STRING = '"(?:[^"`\\n]|`.)*"|\'(?:[^\'`\\n]|`.)*\'';
const NUMBER = String.raw`-?(?:0x[0-9a-fA-F]+|\d+(?:\.\d+)?)[fFL]?`;
/** Named number constants, per language family. */
const CONSTANTS = Object.freeze({
	'.java': new RegExp(
		String.raw`(?:static)\s+final\s+(?:int|long|float|double|short|byte)\s+(\w+)\s*=\s*(${NUMBER})\s*[;,]`,
		'g'
	),
	'.swift': new RegExp(
		String.raw`(?:static)\s+let\s+(\w+)\s*(?::\s*\w+)?\s*=\s*(${NUMBER})\s*$`,
		'gm'
	),
	'.lua': new RegExp(
		String.raw`^[ \t]*(?:local\s+)?([A-Z][A-Z0-9_]{2,})\s*=\s*(${NUMBER})\s*,?\s*$`,
		'gm'
	),
	'.ahk': new RegExp(
		String.raw`^[ \t]*(?:global\s+|(?:static)\s+)?([A-Z][A-Z0-9_]{2,})\s*:=\s*(${NUMBER})\s*$`,
		'gm'
	),
	'.js': new RegExp(String.raw`\bconst\s+([A-Z][A-Z0-9_]{2,})\s*=\s*(${NUMBER})\s*;?\s*$`, 'gm')
});
/**
 * What reads the texts of a language.
 * @param {string} string How it writes one.
 * @returns {{list: RegExp, string: RegExp, regexes: RegExp[]}} A list of texts, one text, and the places where the
 *   languages write a regular expression as a text.
 */
const readersOf = (string) => ({
	list: new RegExp(
		String.raw`[\[{(]\s*((?:(?:${string})\s*,\s*)+(?:${string}))\s*,?\s*[\]})]`,
		'g'
	),
	string: new RegExp(string, 'g'),
	regexes: [
		new RegExp(String.raw`Pattern\.compile\(\s*(${string})`, 'g'),
		new RegExp(String.raw`NSRegularExpression\(\s*pattern:\s*(${string})`, 'g'),
		new RegExp(String.raw`RegEx(?:Match|Replace)\([^,]*,\s*(${string})`, 'g'),
		new RegExp(String.raw`new\s+RegExp\(\s*(${string})`, 'g')
	]
});
const READERS = readersOf(STRING);
const AHK_READERS = readersOf(AHK_STRING);

/** The family a file's extension reads as. */
function familyOf(rel) {
	const extension = path.extname(rel);
	return ['.cjs', '.mjs', '.ts'].includes(extension) ? '.js' : extension;
}

let mountCopies = null;

/** Whether the generator writes this file as the copy of a package's file. */
function isMountCopy(rel) {
	mountCopies ??= new Set(mountFiles().map(({ mount }) => mount));
	return mountCopies.has(rel);
}

/**
 * The system whose production folder holds this file, or null: also for a copy
 * that the generator writes, whose source answers for it.
 * @param {string} rel Repository-relative path.
 * @returns {string|null}
 */
function systemOf(rel) {
	if (!EXTENSIONS.has(path.extname(rel)) || NOT_PRODUCTION.test(rel)) return null;
	const app = `${path.posix.dirname(repoPaths.rel('ergoptia.android'))}/`;
	const packages = `${repoPaths.rel('packages')}/`;
	const parts = rel.split('/');
	if (rel.startsWith(app)) {
		const system = parts[app.split('/').length - 1];
		return SYSTEMS.includes(system) && !isMountCopy(rel) ? system : null;
	}
	if (!rel.startsWith(packages)) return null;
	const src = parts.indexOf('src');
	return src > 0 && SYSTEMS.includes(parts[src + 1]) ? parts[src + 1] : null;
}

/** Where a quoted literal that opens at `at` ends: after its closing quote, or at the line's end. */
function literalEnd(text, at) {
	let end = at + 1;
	while (end < text.length && text[end] !== text[at] && text[end] !== '\n')
		end += text[end] === '\\' ? 2 : 1;
	return end + 1;
}

/** What stands for the code a text interpolates: neither a letter nor a space (a character of private use). */
const HOLE = '\uE000';

/** Where the interpolation of a Swift text whose parenthesis opens at `at` ends. */
function interpolationEnd(text, at) {
	let depth = 0;
	for (let i = at; i < text.length; i++) {
		if (text[i] === '"') i = swiftLiteralEnd(text, i) - 1;
		else if (text[i] === '(') depth++;
		else if (text[i] === ')' && --depth === 0) return i + 1;
	}
	return text.length;
}

/** Where a Swift text that opens at `at` ends: a quote inside an interpolation closes nothing. */
function swiftLiteralEnd(text, at) {
	let end = at + 1;
	while (end < text.length && text[end] !== '"' && text[end] !== '\n')
		if (text.startsWith('\\(', end)) end = interpolationEnd(text, end + 1);
		else end += text[end] === '\\' ? 2 : 1;
	return end + 1;
}

/**
 * Swift code with each interpolation blanked in its text, and written apart at its own offset.
 * @param {string} code Code without comments.
 * @returns {string[]} Texts as long as the code: first the code itself, then what is interpolated.
 */
function swiftLayers(code) {
	const blank = (piece) => piece.replace(/[^\n]/g, ' ');
	// No space: « words/\(code).txt » is one name, not three words.
	const hole = (piece) => piece.replace(/[^\n]/g, HOLE);
	let [outer, inner] = ['', ''];
	for (let at = 0; at < code.length; ) {
		const end = code[at] === '"' ? swiftLiteralEnd(code, at) : at + 1;
		while (at < end) {
			const isInside = end - at > 1 && code.startsWith('\\(', at);
			const next = isInside ? interpolationEnd(code, at + 1) : Math.min(at + 1, code.length);
			const piece = code.slice(at, next);
			outer += isInside ? hole(piece) : piece;
			inner += isInside ? piece.replace('\\', ' ') : blank(piece);
			at = Math.max(next, at + 1);
		}
	}
	return inner.trim() === '' ? [outer] : [outer, ...swiftLayers(inner)];
}

/** Where a comment that opens at `at` ends, or -1 when no comment opens there. */
function commentEnd(text, at) {
	const pair = text.slice(at, at + 2);
	if (pair === '//') {
		const end = text.indexOf('\n', at);
		return end < 0 ? text.length : end;
	}
	if (pair !== '/*') return -1;
	const end = text.indexOf('*/', at + 2);
	return end < 0 ? text.length : end + 2;
}

/** Blanks comments: Lua and AutoHotkey through their scanner, the C family by hand. */
function codeOf(text, family) {
	if (family === '.lua' || family === '.ahk') return stripComments(text, family);
	let out = '';
	for (let at = 0; at < text.length; ) {
		const comment = commentEnd(text, at);
		const endOf = family === '.swift' && text[at] === '"' ? swiftLiteralEnd : literalEnd;
		const end = '"\'`'.includes(text[at]) ? endOf(text, at) : comment < 0 ? at + 1 : comment;
		const piece = text.slice(at, end);
		out += comment < 0 ? piece : piece.replace(/[^\n]/g, ' ');
		at = end;
	}
	return out;
}

/** The content of a quoted literal, whatever its quotes. */
const unquote = (literal) => literal.slice(1, -1).replace(/\\(.)/g, '$1');

/** A constant's name compared across languages: MAX_WORD and maxWord are one. */
const normalName = (name) => name.toLowerCase().replace(/_/g, '');

/** The line of an offset, and whether that line holds a system's own API value. */
function lineAt(code, offset) {
	const start = code.lastIndexOf('\n', offset - 1) + 1;
	const end = code.indexOf('\n', offset);
	return code.slice(start, end < 0 ? code.length : end);
}

/**
 * What a system-folder file holds that skill shared-first keeps out of it.
 * @param {string} rel Repository-relative path.
 * @param {string} text Its content.
 * @returns {{lists: string[][], constants: {name: string, value: string}[], texts: string[], regexes: string[]}}
 */
function findings(rel, text) {
	const family = familyOf(rel);
	const readers = family === '.ahk' ? AHK_READERS : READERS;
	const whole = codeOf(text, family);
	const layers = family === '.swift' ? swiftLayers(whole) : [whole];
	const [code] = layers;
	// The raw text keeps the system-api reason, which is a comment.
	const kept = (match) => !SYSTEM_API.test(lineAt(text, match.index));
	const lists = [...code.matchAll(readers.list)]
		.filter(kept)
		.map((match) => [...match[1].matchAll(readers.string)].map(([literal]) => unquote(literal)));
	const constants = [...code.matchAll(CONSTANTS[family] ?? /$^/g)]
		.filter(kept)
		.map((match) => ({ name: match[1], value: match[2].replace(/[fFL]$/, '') }));
	const texts = layers
		.flatMap((layer) => [...layer.matchAll(readers.string)])
		.filter(
			(match) =>
				kept(match) && isText(unquote(match[0])) && !DEVELOPER_LINE.test(lineAt(whole, match.index))
		)
		.map((match) => unquote(match[0]));
	const regexes = readers.regexes.flatMap((pattern) =>
		[...code.matchAll(pattern)].filter(kept).map((match) => unquote(match[1]))
	);
	return { lists, constants, texts, regexes };
}

/** Whether a literal reads as words a person reads. */
function isText(content) {
	return (content.match(/\p{L}{2,}/gu) ?? []).length >= TEXT_WORDS && /\s/.test(content);
}

module.exports = { LIST_MIN, SET_MIN, SYSTEMS, findings, normalName, systemOf };
