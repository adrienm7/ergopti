// tools/lib/code-quality.cjs

/**
 * ==============================================================================
 * MODULE: Code Quality Scanner
 * DESCRIPTION:
 * Measures, per JavaScript, TypeScript and Lua file, the structural rules of
 * skill quality-bar: file length, long and complex functions, duplicated
 * blocks, membership in an import cycle and exports no other file names.
 *
 * FEATURES & RATIONALE:
 * 1. Per-file facts: `measureFile()` reads one file alone (length, functions,
 *    exports, imports, clone windows); `crossFile()` joins the facts of the
 *    whole tree (clones, cycles, dead exports). The ratchet compares the
 *    per-file counts with its baseline, like every literal ratchet.
 * 2. JavaScript and TypeScript are parsed by @babel/parser, so a function is
 *    a node, not a guessed brace. Lua is tokenized here (no maintained Lua
 *    parser ships for Node); the block keywords are unambiguous once comments
 *    and strings are removed, which the tokenizer does first.
 * 3. Complexity is McCabe's: one plus each branch (if, loop, case, catch,
 *    ternary, short-circuit operator), counted in the function that owns it,
 *    not in a nested one.
 * 4. A clone is a run of at least CLONE_TOKENS tokens that also occurs
 *    elsewhere (another file, or a non-overlapping place in the same file).
 *    Windows start at a line's first token only, which keeps the index small
 *    and aligns clones on statements.
 * 5. Thresholds are named once below; the ratchet holds today's counts, so a
 *    lower threshold later re-baselines instead of silently passing.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const path = require('node:path');
const babel = require('@babel/parser');

const LIMITS = Object.freeze({
	/** Lines above which a file is long; each further LONG_FILE_STEP lines counts once more. */
	FILE_LINES: 500,
	LONG_FILE_STEP: 100,
	/** Lines above which a function is long. */
	FUNCTION_LINES: 80,
	/** McCabe complexity above which a function is complex. */
	FUNCTION_COMPLEXITY: 15,
	/** Tokens a duplicated run must span to count as a clone. */
	CLONE_TOKENS: 80
});

const JS_EXTENSIONS = new Set(['.js', '.cjs', '.mjs', '.ts', '.mts', '.cts']);
const LUA_EXTENSIONS = new Set(['.lua']);

const KINDS = [
	'long_file',
	'long_function',
	'complex_function',
	'duplicate_block',
	'import_cycle',
	'dead_export'
];

// ---------------------------------------------------------------------------
// JavaScript and TypeScript
// ---------------------------------------------------------------------------

const FUNCTION_TYPES = new Set([
	'FunctionDeclaration',
	'FunctionExpression',
	'ArrowFunctionExpression',
	'ObjectMethod',
	'ClassMethod',
	'ClassPrivateMethod'
]);

const BRANCH_TYPES = new Set([
	'IfStatement',
	'ConditionalExpression',
	'ForStatement',
	'ForInStatement',
	'ForOfStatement',
	'WhileStatement',
	'DoWhileStatement',
	'CatchClause'
]);

function parseJs(rel, text) {
	const ts = /\.[mc]?ts$/.test(rel);
	const plugins = ts ? ['typescript'] : ['jsx'];
	const base = {
		errorRecovery: false,
		allowReturnOutsideFunction: true,
		allowAwaitOutsideFunction: true,
		allowHashBang: true,
		allowImportExportEverywhere: true,
		plugins,
		tokens: true
	};
	try {
		return babel.parse(text, { ...base, sourceType: 'module' });
	} catch (moduleError) {
		try {
			return babel.parse(text, { ...base, sourceType: 'script' });
		} catch {
			throw new Error(`${rel}: does not parse: ${moduleError.message}`);
		}
	}
}

/** Walks every child node of an AST node. */
function children(node) {
	const out = [];
	for (const key of Object.keys(node)) {
		if (key === 'loc' || key === 'start' || key === 'end' || key === 'extra') continue;
		const v = node[key];
		if (Array.isArray(v)) {
			for (const c of v) if (c && typeof c.type === 'string') out.push(c);
		} else if (v && typeof v.type === 'string' && key !== 'tokens' && key !== 'comments') {
			out.push(v);
		}
	}
	return out;
}

function jsFunctions(ast) {
	const functions = [];
	const visit = (node, owner) => {
		let current = owner;
		if (FUNCTION_TYPES.has(node.type)) {
			current = {
				lines: node.loc.end.line - node.loc.start.line + 1,
				complexity: 1,
				line: node.loc.start.line
			};
			functions.push(current);
		} else if (current) {
			if (BRANCH_TYPES.has(node.type)) current.complexity++;
			else if (node.type === 'SwitchCase' && node.test) current.complexity++;
			else if (node.type === 'LogicalExpression') current.complexity++;
		}
		for (const c of children(node)) visit(c, current);
	};
	visit(ast.program, null);
	return functions;
}

function jsExportsAndImports(ast) {
	const exports = new Set();
	const imports = [];
	const addImport = (src) => {
		if (typeof src === 'string' && src.startsWith('.')) imports.push(src);
	};
	const visit = (node) => {
		switch (node.type) {
			case 'ImportDeclaration':
			case 'ExportAllDeclaration':
				addImport(node.source.value);
				break;
			case 'ExportNamedDeclaration':
				if (node.source) addImport(node.source.value);
				else if (node.declaration) {
					const d = node.declaration;
					if (d.id && d.id.name) exports.add(d.id.name);
					for (const v of d.declarations || []) if (v.id && v.id.name) exports.add(v.id.name);
				} else
					for (const s of node.specifiers || [])
						if (s.exported && s.exported.name) exports.add(s.exported.name);
				break;
			case 'CallExpression':
				if (
					(node.callee.type === 'Identifier' && node.callee.name === 'require') ||
					node.callee.type === 'Import'
				) {
					const a = node.arguments[0];
					if (a && a.type === 'StringLiteral') addImport(a.value);
				}
				break;
			case 'AssignmentExpression': {
				const l = node.left;
				if (l.type === 'MemberExpression' && !l.computed && l.property.type === 'Identifier') {
					const isModuleExports =
						l.object.type === 'Identifier' &&
						l.object.name === 'module' &&
						l.property.name === 'exports';
					if (isModuleExports && node.right.type === 'ObjectExpression') {
						for (const p of node.right.properties)
							if (p.key && (p.key.name || p.key.value)) exports.add(p.key.name || p.key.value);
					} else if (l.object.type === 'Identifier' && l.object.name === 'exports') {
						exports.add(l.property.name);
					} else if (
						l.object.type === 'MemberExpression' &&
						l.object.object.type === 'Identifier' &&
						l.object.object.name === 'module' &&
						l.object.property.name === 'exports'
					) {
						exports.add(l.property.name);
					}
				}
				break;
			}
			default:
		}
		for (const c of children(node)) visit(c);
	};
	visit(ast.program);
	return { exports: [...exports], imports };
}

function jsTokens(ast) {
	return ast.tokens
		.filter((t) => t.type !== 'CommentLine' && t.type !== 'CommentBlock')
		.map((t) => ({
			value:
				t.value === undefined || t.value === null
					? t.type.label || String(t.type)
					: String(t.value),
			line: t.loc.start.line
		}));
}

// ---------------------------------------------------------------------------
// Lua
// ---------------------------------------------------------------------------

/**
 * Tokenizes Lua: comments and strings are consumed so a keyword inside them
 * never opens a block.
 * @param {string} text
 * @returns {{value: string, line: number, kind: string}[]}
 */
function luaTokens(text) {
	const tokens = [];
	let i = 0;
	let line = 1;
	const n = text.length;
	const longBracket = (at) => {
		const m = /^\[(=*)\[/.exec(text.slice(at, at + 64));
		if (!m) return -1;
		const close = `]${m[1]}]`;
		const end = text.indexOf(close, at + m[0].length);
		return end === -1 ? n : end + close.length;
	};
	const advanceTo = (end) => {
		for (let k = i; k < end; k++) if (text[k] === '\n') line++;
		i = end;
	};
	while (i < n) {
		const c = text[i];
		if (c === '\n') {
			line++;
			i++;
		} else if (c === ' ' || c === '\t' || c === '\r') i++;
		else if (c === '-' && text[i + 1] === '-') {
			const end = text[i + 2] === '[' ? longBracket(i + 2) : -1;
			if (end !== -1) advanceTo(end);
			else {
				const nl = text.indexOf('\n', i);
				i = nl === -1 ? n : nl;
			}
		} else if (c === '[' && (text[i + 1] === '[' || text[i + 1] === '=')) {
			const end = longBracket(i);
			if (end === -1) {
				tokens.push({ value: c, line, kind: 'op' });
				i++;
			} else {
				tokens.push({ value: 'STR', line, kind: 'str' });
				advanceTo(end);
			}
		} else if (c === '"' || c === "'") {
			let k = i + 1;
			while (k < n && text[k] !== c && text[k] !== '\n') k += text[k] === '\\' ? 2 : 1;
			tokens.push({ value: text.slice(i, k + 1), line, kind: 'str' });
			advanceTo(Math.min(k + 1, n));
		} else if (/[A-Za-z_]/.test(c)) {
			const m = /^[A-Za-z_]\w*/.exec(text.slice(i, i + 256));
			tokens.push({ value: m[0], line, kind: 'name' });
			i += m[0].length;
		} else if (/[0-9]/.test(c)) {
			const m = /^(?:0[xX][0-9a-fA-F.]+(?:[pP][+-]?\d+)?|\d*\.?\d+(?:[eE][+-]?\d+)?)/.exec(
				text.slice(i, i + 64)
			);
			const len = m ? m[0].length : 1;
			tokens.push({ value: text.slice(i, i + len), line, kind: 'num' });
			i += len;
		} else {
			const three = text.slice(i, i + 3);
			const two = text.slice(i, i + 2);
			const op =
				three === '...'
					? three
					: ['==', '~=', '<=', '>=', '..', '::', '//', '<<', '>>'].includes(two)
						? two
						: c;
			tokens.push({ value: op, line, kind: 'op' });
			i += op.length;
		}
	}
	return tokens;
}

const LUA_BRANCHES = new Set(['if', 'elseif', 'while', 'for', 'repeat', 'and', 'or']);

function luaFunctions(tokens) {
	const functions = [];
	const blocks = [];
	const owners = [];
	for (let k = 0; k < tokens.length; k++) {
		const t = tokens[k];
		if (t.kind !== 'name') continue;
		const prev = tokens[k - 1];
		// A field named like a keyword (`t.end`, `t:if`) is not a keyword.
		if (prev && (prev.value === '.' || prev.value === ':') && prev.kind === 'op') continue;
		switch (t.value) {
			case 'function': {
				const fn = { line: t.line, complexity: 1, lines: 1 };
				functions.push(fn);
				blocks.push(fn);
				owners.push(fn);
				break;
			}
			case 'if':
			case 'do':
				blocks.push(t.value);
				break;
			case 'repeat':
				blocks.push('repeat');
				break;
			case 'until':
			case 'end': {
				const open = blocks.pop();
				if (open && typeof open === 'object') {
					open.lines = t.line - open.line + 1;
					owners.pop();
				}
				break;
			}
			default:
		}
		if (LUA_BRANCHES.has(t.value) && owners.length) owners[owners.length - 1].complexity++;
	}
	return functions;
}

function luaExportsAndImports(tokens) {
	const exports = new Set();
	const imports = [];
	// The module table is the name of the file's last `return <name>`.
	let moduleName = null;
	for (let k = tokens.length - 2; k >= 0; k--) {
		if (tokens[k].value === 'return' && tokens[k + 1].kind === 'name') {
			moduleName = tokens[k + 1].value;
			break;
		}
	}
	for (let k = 0; k < tokens.length; k++) {
		const t = tokens[k];
		if (t.value === 'require' && t.kind === 'name') {
			const a = tokens[k + 1] && tokens[k + 1].value === '(' ? tokens[k + 2] : tokens[k + 1];
			if (a && a.kind === 'str' && a.value.length > 2) imports.push(a.value.slice(1, -1));
		}
		if (
			moduleName &&
			t.value === moduleName &&
			tokens[k + 1] &&
			(tokens[k + 1].value === '.' || tokens[k + 1].value === ':') &&
			tokens[k + 2] &&
			tokens[k + 2].kind === 'name'
		) {
			const prev = tokens[k - 1];
			const next = tokens[k + 3];
			const definesField =
				(prev && prev.value === 'function') ||
				(next && next.value === '=' && tokens[k + 4]?.value !== '=');
			const atStatementStart =
				!prev || prev.line !== t.line || prev.value === 'function' || prev.value === 'local';
			if (definesField && atStatementStart) exports.add(tokens[k + 2].value);
		}
	}
	return { exports: [...exports], imports };
}

// ---------------------------------------------------------------------------
// Per-file facts
// ---------------------------------------------------------------------------

/** Characters of one window hash (48 bits of SHA-1: no collision across the tree). */
const HASH_CHARS = 8;

/**
 * Hashes the clone windows that start a line: one string of fixed-width
 * hashes and the token index each starts at, compact enough to cache.
 */
function cloneWindows(tokens) {
	let hashes = '';
	const starts = [];
	const size = LIMITS.CLONE_TOKENS;
	for (let k = 0; k + size <= tokens.length; k++) {
		if (k > 0 && tokens[k - 1].line === tokens[k].line) continue;
		hashes += crypto
			.createHash('sha1')
			.update(
				tokens
					.slice(k, k + size)
					.map((t) => t.value)
					.join('\u0001')
			)
			.digest('base64')
			.slice(0, HASH_CHARS);
		starts.push(k);
	}
	return { hashes, starts };
}

/**
 * Measures one file.
 * @param {string} rel Repository-relative path.
 * @param {string} text Its text.
 * @returns {null|{lang: string, lines: number, functions: object[], exports: string[],
 *   imports: string[], windows: {hashes: string, starts: number[]}}}
 */
function measureFile(rel, text) {
	const ext = path.extname(rel).toLowerCase();
	let lang;
	let functions;
	let tokens;
	let ei;
	if (JS_EXTENSIONS.has(ext)) {
		lang = 'js';
		const ast = parseJs(rel, text);
		functions = jsFunctions(ast);
		tokens = jsTokens(ast);
		ei = jsExportsAndImports(ast);
	} else if (LUA_EXTENSIONS.has(ext)) {
		lang = 'lua';
		tokens = luaTokens(text);
		functions = luaFunctions(tokens);
		ei = luaExportsAndImports(tokens);
	} else return null;
	const lines = text.split('\n').length - (text.endsWith('\n') ? 1 : 0);
	return {
		lang,
		lines,
		functions,
		exports: ei.exports,
		imports: ei.imports,
		windows: cloneWindows(tokens)
	};
}

/** The counts a file earns on its own. */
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

// ---------------------------------------------------------------------------
// Cross-file facts
// ---------------------------------------------------------------------------

/** Resolves a relative JS import to a measured file. */
function resolveJs(from, spec, known) {
	const base = path.posix.normalize(path.posix.join(path.posix.dirname(from), spec));
	const candidates = [
		base,
		...['.js', '.cjs', '.mjs', '.ts'].map((e) => base + e),
		`${base}/index.js`
	];
	if (/\.js$/.test(base)) candidates.push(base.replace(/\.js$/, '.ts'));
	return candidates.find((c) => known.has(c)) || null;
}

/** Resolves a Lua module name to a measured file under the same tree root. */
function resolveLua(from, spec, luaIndex) {
	const suffix = `${spec.replace(/\./g, '/')}`;
	const matches = [
		...(luaIndex.get(`${suffix}.lua`) || []),
		...(luaIndex.get(`${suffix}/init.lua`) || [])
	];
	if (!matches.length) return null;
	const root = from.split('/').slice(0, 3).join('/');
	const near = matches.filter((m) => m.startsWith(root));
	const pool = near.length ? near : matches;
	return pool.length === 1 ? pool[0] : pool.sort((a, b) => a.length - b.length)[0];
}

/** Files on a dependency cycle (strongly connected components larger than one). */
function cycleMembers(graph) {
	let index = 0;
	const stack = [];
	const onStack = new Set();
	const idx = new Map();
	const low = new Map();
	const members = new Set();
	const strong = (v) => {
		// Iterative Tarjan: the require graph is deep enough to overflow recursion.
		const work = [[v, 0]];
		idx.set(v, index);
		low.set(v, index);
		index++;
		stack.push(v);
		onStack.add(v);
		while (work.length) {
			const frame = work[work.length - 1];
			const [node, i] = frame;
			const edges = graph.get(node) || [];
			if (i < edges.length) {
				frame[1]++;
				const w = edges[i];
				if (!idx.has(w)) {
					idx.set(w, index);
					low.set(w, index);
					index++;
					stack.push(w);
					onStack.add(w);
					work.push([w, 0]);
				} else if (onStack.has(w)) low.set(node, Math.min(low.get(node), idx.get(w)));
			} else {
				work.pop();
				if (work.length) {
					const parent = work[work.length - 1][0];
					low.set(parent, Math.min(low.get(parent), low.get(node)));
				}
				if (low.get(node) === idx.get(node)) {
					const component = [];
					let w;
					do {
						w = stack.pop();
						onStack.delete(w);
						component.push(w);
					} while (w !== node);
					if (component.length > 1) for (const m of component) members.add(m);
				}
			}
		}
	};
	for (const v of graph.keys()) if (!idx.has(v)) strong(v);
	return members;
}

/**
 * Joins the facts of every measured file into per-file counts.
 * @param {Map<string, object>} facts File -> measureFile() result.
 * @param {Map<string, Iterable<string>>} wordsByFile File -> identifiers it spells
 *   (every scanned source, including HTML and Svelte, which can use an export).
 * @returns {Record<string, Record<string, number>>}
 */
function crossFile(facts, wordsByFile) {
	const out = {};
	const add = (file, kind, n) => {
		if (!n) return;
		out[file] = out[file] || {};
		out[file][kind] = (out[file][kind] || 0) + n;
	};
	for (const [file, f] of facts)
		for (const [k, n] of Object.entries(localCounts(f))) add(file, k, n);

	// Clones: a window whose hash occurs at another place.
	const occurrences = new Map();
	for (const [file, f] of facts)
		f.windows.starts.forEach((start, k) => {
			const hash = f.windows.hashes.slice(k * HASH_CHARS, (k + 1) * HASH_CHARS);
			const list = occurrences.get(hash);
			if (list) list.push([file, start]);
			else occurrences.set(hash, [[file, start]]);
		});
	const covered = new Map();
	for (const list of occurrences.values()) {
		if (list.length < 2) continue;
		const distinct = list.filter(([file, start], i) =>
			list.some(
				([f2, s2], j) => j !== i && (f2 !== file || Math.abs(s2 - start) >= LIMITS.CLONE_TOKENS)
			)
		);
		for (const [file, start] of distinct) {
			const marks = covered.get(file) || [];
			marks.push(start);
			covered.set(file, marks);
		}
	}
	for (const [file, starts] of covered) {
		starts.sort((a, b) => a - b);
		let runs = 0;
		let end = -1;
		for (const s of starts) {
			if (s > end) runs++;
			end = Math.max(end, s + LIMITS.CLONE_TOKENS);
		}
		add(file, 'duplicate_block', runs);
	}

	// Cycles.
	const known = new Set(facts.keys());
	const luaIndex = new Map();
	for (const file of known) {
		if (!file.endsWith('.lua')) continue;
		const parts = file.split('/');
		for (let k = 0; k < parts.length; k++) {
			const key = parts.slice(k).join('/');
			const list = luaIndex.get(key) || [];
			list.push(file);
			luaIndex.set(key, list);
		}
	}
	const graph = new Map();
	for (const [file, f] of facts) {
		const edges = [];
		for (const spec of f.imports) {
			const target =
				f.lang === 'js' ? resolveJs(file, spec, known) : resolveLua(file, spec, luaIndex);
			if (target && target !== file) edges.push(target);
		}
		graph.set(file, edges);
	}
	for (const file of cycleMembers(graph)) add(file, 'import_cycle', 1);

	// Dead exports: an exported name no other file spells.
	const spelledBy = new Map();
	for (const [file, words] of wordsByFile)
		for (const w of words) {
			const n = spelledBy.get(w);
			if (n === undefined) spelledBy.set(w, file);
			else if (n !== file) spelledBy.set(w, null);
		}
	for (const [file, f] of facts) {
		let dead = 0;
		for (const name of new Set(f.exports)) {
			const by = spelledBy.get(name);
			if (by === undefined || by === file) dead++;
		}
		add(file, 'dead_export', dead);
	}
	return out;
}

/** The identifiers a text spells, for the dead-export join. */
function wordsOf(text) {
	return new Set(text.match(/[A-Za-z_$][\w$]*/g) || []);
}

module.exports = {
	KINDS,
	LIMITS,
	JS_EXTENSIONS,
	LUA_EXTENSIONS,
	measureFile,
	localCounts,
	crossFile,
	cycleMembers,
	luaTokens,
	luaFunctions,
	wordsOf
};
