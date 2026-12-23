// tools/lib/quality/code.cjs

/**
 * ==============================================================================
 * MODULE: Code Quality Scanner
 * DESCRIPTION:
 * Measures, per JavaScript, TypeScript and Lua file, the structural rules of
 * skill quality-bar: file length, long and complex functions, duplicated
 * blocks, membership in an import cycle and exports no other file names.
 *
 * FEATURES & RATIONALE:
 * 1. Per-file facts: `measureFile()` reads one file alone (js-facts.cjs or
 *    lua-facts.cjs) and keeps only what the joins need, small enough to cache.
 *    `crossFile()` joins the facts of the whole tree (cross-file.cjs) into
 *    per-file counts, which the ratchet compares with its baseline.
 * 2. Complexity is McCabe's: one plus each branch (if, loop, case, catch,
 *    ternary, short-circuit operator) of the function that owns it.
 * 3. Clone windows start at a line's first token only, which keeps the index
 *    small and aligns clones on statements.
 * 4. The thresholds are declared once, in limits.cjs.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const path = require('node:path');
const LIMITS = require('./limits.cjs');
const { jsFacts } = require('./js-facts.cjs');
const { luaFacts } = require('./lua-facts.cjs');
const { clones, importGraph, cycleMembers, deadExports } = require('./cross-file.cjs');

const READERS = {
	'.js': (rel, text) => ({ lang: 'js', ...jsFacts(rel, text) }),
	'.cjs': (rel, text) => ({ lang: 'js', ...jsFacts(rel, text) }),
	'.mjs': (rel, text) => ({ lang: 'js', ...jsFacts(rel, text) }),
	'.ts': (rel, text) => ({ lang: 'js', ...jsFacts(rel, text) }),
	'.lua': (_rel, text) => ({ lang: 'lua', ...luaFacts(text) })
};

/**
 * Hashes the clone windows that start a line: one string of fixed-width
 * hashes and the token index each starts at.
 * @param {{value: string, line: number}[]} tokens
 * @returns {{hashes: string, starts: number[]}}
 */
function cloneWindows(tokens) {
	let hashes = '';
	const starts = [];
	for (let k = 0; k + LIMITS.CLONE_TOKENS <= tokens.length; k++) {
		if (k > 0 && tokens[k - 1].line === tokens[k].line) continue;
		const run = tokens.slice(k, k + LIMITS.CLONE_TOKENS).map((t) => t.value);
		hashes += crypto
			.createHash('sha1')
			.update(run.join('\u0001'))
			.digest('base64')
			.slice(0, LIMITS.HASH_CHARS);
		starts.push(k);
	}
	return { hashes, starts };
}

/**
 * Measures one file, or returns null for a language the scanner does not read.
 * @param {string} rel Repository-relative path.
 * @param {string} text Its text.
 * @returns {null|{lang: string, lines: number, functions: object[], exports: string[],
 *   imports: string[], windows: {hashes: string, starts: number[]}}}
 */
function measureFile(rel, text) {
	const read = READERS[path.extname(rel).toLowerCase()];
	if (!read) return null;
	const { tokens, ...facts } = read(rel, text);
	const lines = text.split('\n').length - (text.endsWith('\n') ? 1 : 0);
	return { ...facts, lines, windows: cloneWindows(tokens) };
}

/**
 * The counts a file earns on its own: length, long and complex functions.
 * @param {object} facts A measureFile() result.
 * @returns {Record<string, number>}
 */
function localCounts(facts) {
	const out = {};
	if (facts.lines > LIMITS.FILE_LINES)
		out.long_file = Math.ceil((facts.lines - LIMITS.FILE_LINES) / LIMITS.LONG_FILE_STEP);
	const long = facts.functions.filter((f) => f.lines > LIMITS.FUNCTION_LINES).length;
	const complex = facts.functions.filter((f) => f.complexity > LIMITS.FUNCTION_COMPLEXITY).length;
	if (long) out.long_function = long;
	if (complex) out.complex_function = complex;
	return out;
}

/**
 * Joins the facts of every measured file into per-file counts.
 * @param {Map<string, object>} facts File -> measureFile() result.
 * @param {Map<string, Iterable<string>>} wordsByFile File -> identifiers it spells.
 * @returns {Record<string, Record<string, number>>}
 */
function crossFile(facts, wordsByFile, places) {
	const out = {};
	const add = (file, kind, n) => {
		if (!n) return;
		out[file] = out[file] || {};
		out[file][kind] = n;
	};
	for (const [file, f] of facts)
		for (const [k, n] of Object.entries(localCounts(f))) add(file, k, n);
	for (const [file, n] of clones(facts)) add(file, 'duplicate_block', n);
	for (const file of cycleMembers(importGraph(facts, places))) add(file, 'import_cycle', 1);
	for (const [file, n] of deadExports(facts, wordsByFile)) add(file, 'dead_export', n);
	return out;
}

/** The identifiers a text spells, for the dead-export join. */
function wordsOf(text) {
	return new Set(text.match(/[A-Za-z_$][\w$]*/g) || []);
}

module.exports = { measureFile, localCounts, crossFile, wordsOf };
