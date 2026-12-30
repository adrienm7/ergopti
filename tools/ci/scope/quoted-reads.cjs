// tools/ci/scope/quoted-reads.cjs

/**
 * ==============================================================================
 * MODULE: Quoted Reads
 * DESCRIPTION:
 * Which paths the strings of a source read, for the planner (change-impact.cjs):
 * a path written whole, or one under the folder a manifest id names.
 *
 * FEATURES & RATIONALE:
 * 1. A path that starts with an id is a read of that path. Looked for as written,
 *    it is found nowhere, and the lane that reads it lost the change (2026-12-30).
 * 2. A file that names an id is read whole: a formatter breaks the call of a
 *    reader over lines.
 * ==============================================================================
 */

'use strict';

const { ids: PATHS } = require('#paths');
const { spelledIds } = require('../../lib/path-literals/spelled.cjs');
const { isPlainWord } = require('./impact-classes.cjs');

/**
 * The extended pattern of a quoted read of a path: the path alone, or the start
 * of a longer one, inside a quoted string. Prose and Markdown code spans read nothing.
 * @param {string} name Repository-relative path or folder.
 * @returns {string}
 */
function quotedReadPattern(name) {
	const quotes = '["\']';
	return quotes + name.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '(/[^"\']*)?' + quotes;
}

/** A path and every folder above it, the longest first. */
function prefixesOf(name) {
	const prefixes = [name];
	for (let cut = name.lastIndexOf('/'); cut > 0; cut = name.lastIndexOf('/', cut - 1))
		prefixes.push(name.slice(0, cut));
	return prefixes;
}

/**
 * The quoted strings of a source text that read one of the spellings: the
 * spelling itself or a path below it, between two identical quotes on one
 * line, as quotedReadPattern matches them.
 * @param {string} text Source text.
 * @param {Set<string>} spellings The names and manifest ids looked for.
 * @returns {string[]} Each such string, without its quotes.
 */
function quotedReadsOf(text, spellings) {
	const reads = [];
	const quote = /["'\n]/g;
	let start = -1;
	let opening = '';
	for (let match = quote.exec(text); match; match = quote.exec(text)) {
		if (match[0] === opening && opening !== '\n') {
			const read = text.slice(start + 1, match.index);
			if (prefixesOf(read).some((name) => spellings.has(name))) reads.push(read);
		}
		start = match.index;
		opening = match[0];
	}
	return reads;
}

const READER_LINE = /["'`](?:\{([a-z][\w.]*)\}|([a-z][\w.]*)["'`])|\bP_[A-Z]/g;

/** Whether a line names a folder by an id of the manifest, alone in quotes or between braces. */
function namesAnId(line) {
	for (const [, braced, quoted] of line.matchAll(READER_LINE))
		if ((braced ?? quoted) === undefined || Object.hasOwn(PATHS, braced ?? quoted)) return true;
	return false;
}

/**
 * The paths a search's lines read, each with the file that reads it. A read counts
 * for the path it names and for every folder above it; the folder of an id alone
 * counts for itself, as the id does.
 * @param {string[]} lines Lines of git grep -z: the file, a NUL, the line.
 * @param {Set<string>} spellings The names and manifest ids looked for.
 * @param {(file: string) => string} readFile Reads a file of the checkout.
 * @returns {Generator<[string, string]>} The reading file and the path it reads.
 */
function* readsOf(lines, spellings, readFile) {
	const asWritten = new Map();
	const byId = new Set();
	for (const line of lines) {
		const nul = line.indexOf('\0');
		if (nul < 0) continue;
		const file = line.slice(0, nul);
		const reads = quotedReadsOf(line.slice(nul + 1), spellings);
		if (!asWritten.has(file)) asWritten.set(file, new Set());
		for (const read of reads) asWritten.get(file).add(read);
		if (namesAnId(line)) byId.add(file);
		for (const name of reads.flatMap(prefixesOf)) if (!isPlainWord(name, line)) yield [file, name];
	}
	const folders = new Set(Object.values(PATHS));
	for (const file of byId) {
		const reads = new Set(quotedReadsOf(spelledIds(readFile(file)), spellings));
		for (const read of reads)
			if (!asWritten.get(file).has(read))
				for (const name of folders.has(read) ? [read] : prefixesOf(read)) yield [file, name];
	}
}

module.exports = { quotedReadPattern, quotedReadsOf, readsOf };
