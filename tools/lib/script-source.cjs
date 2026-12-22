// tools/lib/script-source.cjs

/** Small lexical boundary for static Lua/AHK guards; this is not a flow analyzer. */
'use strict';

// Sticky patterns match at an offset without slicing the remaining source.
const LONG_COMMENT = /--\[(=*)\[/y;
const LONG_STRING = /\[(=*)\[/y;
const IDENTIFIER = /[A-Za-z_][A-Za-z_0-9]*/y;
const INCLUDE_DIRECTIVE = /#Include(?:Again)?(?=\s|$)/iy;

/** Matches a sticky pattern exactly at one offset. */
function matchAt(pattern, source, at) {
	pattern.lastIndex = at;
	return pattern.exec(source);
}

/** Returns tokens with literal boundaries intact, including comments for masking. */
function scan(source, extension) {
	const ahk = extension === '.ahk';
	const tokens = [];
	let at = 0;
	let ahkLineLeading = true;
	while (at < source.length) {
		if (/\s/.test(source[at])) {
			if (ahk && (source[at] === '\n' || source[at] === '\r')) ahkLineLeading = true;
			at += 1;
			continue;
		}
		const start = at;
		const include = ahk && ahkLineLeading ? matchAt(INCLUDE_DIRECTIVE, source, at) : null;
		if (ahk) ahkLineLeading = false;
		if (include) {
			// Native Include operands are literal paths, so an apostrophe cannot
			// open a language string and hide the following statement/comment.
			at += include[0].length;
			while (at < source.length && source[at] !== '\n' && source[at] !== '\r') {
				if (source[at] === ';' && /\s/.test(source[at - 1])) break;
				if (
					source[at] === '`' &&
					at + 1 < source.length &&
					source[at + 1] !== '\n' &&
					source[at + 1] !== '\r'
				)
					at += 1;
				at += 1;
			}
			tokens.push({
				kind: 'include',
				value: source.slice(start + include[0].length, at).trim(),
				start,
				end: at
			});
			continue;
		}
		if (
			(ahk && source[at] === ';' && (at === 0 || /\s/.test(source[at - 1]))) ||
			(!ahk && source.startsWith('--', at))
		) {
			const long = !ahk && matchAt(LONG_COMMENT, source, at);
			if (long) {
				const end = source.indexOf(']' + long[1] + ']', at + long[0].length);
				at = end < 0 ? source.length : end + long[1].length + 2;
			} else {
				const end = source.indexOf('\n', at);
				at = end < 0 ? source.length : end;
			}
			tokens.push({ kind: 'comment', start, end: at });
			continue;
		}
		if (ahk && source.startsWith('/*', at)) {
			const end = source.indexOf('*/', at + 2);
			at = end < 0 ? source.length : end + 2;
			tokens.push({ kind: 'comment', start, end: at });
			continue;
		}
		const long = !ahk && matchAt(LONG_STRING, source, at);
		if (long) {
			const end = source.indexOf(']' + long[1] + ']', at + long[0].length);
			at = end < 0 ? source.length : end + long[1].length + 2;
			tokens.push({
				kind: 'string',
				value: source.slice(start + long[0].length, end),
				start,
				end: at
			});
			continue;
		}
		if (source[at] === '"' || source[at] === "'") {
			const quote = source[at++];
			let value = '';
			while (at < source.length && source[at] !== quote) {
				if (source[at] === (ahk ? '`' : '\\') && at + 1 < source.length) at += 1;
				value += source[at++];
			}
			if (at < source.length) at += 1;
			tokens.push({ kind: 'string', value, start, end: at });
			continue;
		}
		const identifier = matchAt(IDENTIFIER, source, at);
		const value = identifier ? identifier[0] : source.startsWith(':=', at) ? ':=' : source[at];
		at += value.length;
		tokens.push({ kind: identifier ? 'identifier' : 'symbol', value, start, end: at });
	}
	return tokens;
}

const DEFAULT_SOURCE_BYTES = 8 * 1024 * 1024;

/**
 * Wraps a pure function of one text, so that it runs once per text. The menu
 * guards read the same driver files, and hundreds of altered copies of them,
 * thousands of times in one process. The key is the whole text; the least
 * recently read texts leave first; every caller receives the same frozen value.
 * @template T
 * @param {(source: string) => T} compute Function returning frozen data.
 * @param {number} [bound] Length of the texts remembered, all together.
 * @returns {(source: string) => T}
 */
function memoizeBySource(compute, bound = DEFAULT_SOURCE_BYTES) {
	const entries = new Map();
	let held = 0;
	return (source) => {
		const known = entries.get(source);
		if (known) {
			// Read again: it becomes the last to leave.
			entries.delete(source);
			entries.set(source, known);
			return known.value;
		}
		const value = compute(source);
		entries.set(source, { value });
		held += source.length;
		for (const [oldest] of entries) {
			if (held <= bound || oldest === source) break;
			entries.delete(oldest);
			held -= oldest.length;
		}
		return value;
	};
}

/**
 * Freezes a tree of plain objects and arrays.
 * @template T
 * @param {T} value Root of the tree.
 * @returns {T} The same root.
 */
function deepFreeze(value) {
	if (value === null || typeof value !== 'object' || Object.isFrozen(value)) return value;
	Object.freeze(value);
	for (const child of Object.values(value)) deepFreeze(child);
	return value;
}

// The menu guards tokenize the same driver files thousands of times in one
// process. Every caller reads one frozen scan per source: copying each token
// for each call took most of their time, and an edit throws instead of
// reaching another caller. One text reads differently in each language.
const frozenScan = (extension) => (source) => {
	const all = scan(source, extension);
	for (const token of all) Object.freeze(token);
	return Object.freeze({
		all: Object.freeze(all),
		code: Object.freeze(all.filter((token) => token.kind !== 'comment'))
	});
};
const ahkScan = memoizeBySource(frozenScan('.ahk'));
const luaScan = memoizeBySource(frozenScan('.lua'));

/** Returns the shared scan of one source. */
function cachedScan(source, extension) {
	return extension === '.ahk' ? ahkScan(source) : luaScan(source);
}

/** Removes comments without interpreting markers inside strings or other comments. */
function stripComments(source, extension) {
	let result = '',
		previous = 0;
	for (const token of cachedScan(source, extension).all) {
		if (token.kind !== 'comment') continue;
		result +=
			source.slice(previous, token.start) +
			source.slice(token.start, token.end).replace(/[^\n]/g, ' ');
		previous = token.end;
	}
	return result + source.slice(previous);
}

/**
 * Returns code/literal/directive tokens, excluding comments and whitespace.
 * The array and its tokens are frozen and shared: a caller that adds to them
 * builds its own.
 */
function scriptTokens(source, extension) {
	return cachedScan(source, extension).code;
}

// The words that open a Lua block; `do` opens one only outside a loop's head.
const LUA_OPENERS = new Set(['function', 'if', 'for', 'while', 'repeat']);

/** Whether the token at `at` is a field or method name, so never a block word. */
function isMemberName(tokens, at) {
	if (!['.', ':'].includes(tokens[at - 1]?.value)) return false;
	// A closing Lua label is followed by structural code, not a method name.
	// Actual Builder.load_top_level ends its native loop after ::continue::.
	const afterLabel =
		tokens[at - 1].value === ':' &&
		tokens[at - 2]?.value === ':' &&
		tokens[at - 3]?.kind === 'identifier' &&
		tokens[at - 4]?.value === ':' &&
		tokens[at - 5]?.value === ':';
	return !afterLabel;
}

/**
 * Nests the block words of Lua tokens.
 * @param {{kind: string, value: string}[]} tokens Lua code tokens.
 * @returns {{scopes: number[], functions: number[], closes: Map<number, number>}|null}
 *   Per token its open blocks and open functions, and the closing token of each
 *   opening one; null when the blocks do not balance.
 */
function luaBlocks(tokens) {
	const open = [];
	const [scopes, functions, closes] = [[], [], new Map()];
	// A loop's head ends with the `do` that belongs to it.
	let heads = 0;
	let depth = 0;
	/** Closes the innermost block; false when `word` cannot close it. */
	const close = (word, at) => {
		const block = open.pop();
		if (!block || (word === 'until') !== (block.word === 'repeat')) return false;
		if (block.word === 'function') depth--;
		closes.set(block.at, at);
		return true;
	};
	for (const [at, { kind, value }] of tokens.entries()) {
		scopes[at] = open.length;
		functions[at] = depth;
		if (kind !== 'identifier' || isMemberName(tokens, at)) continue;
		if (value === 'do' && heads > 0) heads--;
		else if (value === 'do' || LUA_OPENERS.has(value)) {
			open.push({ word: value, at });
			if (value === 'for' || value === 'while') heads++;
			if (value === 'function') depth++;
		} else if ((value === 'end' || value === 'until') && !close(value, at)) return null;
	}
	return open.length ? null : { scopes, functions, closes };
}

module.exports = { deepFreeze, luaBlocks, memoizeBySource, stripComments, scriptTokens };
