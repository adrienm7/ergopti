// tools/test/test-ahk-ai-runtime-boundary.cjs

/**
 * ==============================================================================
 * MODULE: Windows AI Runtime Boundary Ratchet
 * DESCRIPTION:
 * The AI runtime (ai/graph.ahk and every file it is the first to include) is
 * about a seventh of the Windows driver's parse. Leaving it out of the parse
 * while the AI is off ({ergoptia.docs}/design/windows-ai-parse-split.md) needs every
 * reference the rest of the driver makes into it to be known and answered.
 * ai/graph_off.ahk answers them with the AI off; this gate requires every
 * one to name a symbol the off port defines, with the runtime's parameters.
 *
 * FEATURES & RATIONALE:
 * 1. Load order decides ownership: a file the rest of the driver includes
 *    before the graph (config_keys.ahk, the token encryption, the action gate)
 *    belongs to the rest even when an AI file includes it again.
 * 2. A reference counts when it is code: comments and string literals are
 *    blanked first. A reference within two lines after an `IsSet(Name)` test
 *    of the same name is guarded (the driver's pattern for an optional owner)
 *    and does not count; a `global` declaration does not count either.
 * 3. Ratchet: the ledger lists the references the off port does not answer
 *    and only shrinks; it is empty since the port landed. --update-baseline
 *    rewrites it when entries went away and refuses to record a new one.
 * 4. The off port defines each symbol with the runtime's parameter list (a
 *    global as a global), and nothing else but its private _AiGraphOff helpers,
 *    so the two graphs cannot drift.
 * 5. The walk always reads the full graph: the directory include of the
 *    variant folder (_generated/ai_off) is the boot's selection, not code.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..', '..');
const WINDOWS = path.join(ROOT, 'apps', 'ergoptia', 'src', 'windows');
const ENTRY = path.join(WINDOWS, 'Ergoptia.ahk');
const GRAPH = path.join(WINDOWS, 'ai', 'graph.ahk');
const PORT = path.join(WINDOWS, 'ai', 'graph_off.ahk');
const VARIANT_DIR = path.join(WINDOWS, '_generated', 'ai_off');
const PORT_PRIVATE = /^_?AiGraphOff/;
const LEDGER = path.join(__dirname, 'ahk-ai-runtime-boundary-ledger.json');
const GUARD_WINDOW = 2;
const NOT_NAMES = new Set([
	'if',
	'while',
	'for',
	'switch',
	'return',
	'catch',
	'loop',
	'until',
	'else'
]);

/**
 * Resolves one #Include argument the way AutoHotkey v2 does for this tree:
 * %A_LineFile% and %A_ScriptDir% expand, a relative path is read from the
 * current include directory (the including file's own, or the one a directory
 * #Include selected), and an unknown variable leaves the include unresolved.
 * @returns {string|null}
 */
function resolveInclude(spec, file, includeDir) {
	const expanded = spec
		.replace(/^"|"$/g, '')
		.replace(/%A_LineFile%/gi, file)
		.replace(/%A_ScriptDir%/gi, WINDOWS);
	if (expanded.includes('%')) return null;
	const target = expanded.replace(/\\/g, '/');
	return path.isAbsolute(target) ? path.normalize(target) : path.resolve(includeDir, target);
}

/**
 * Walks the include graph from the entry in load order.
 * @returns {{order: string[], runtime: Set<string>}} Every file, and those first
 * reached through the AI graph.
 */
function includeGraph() {
	const seen = new Set();
	const order = [];
	const runtime = new Set();
	let graphDepth = 0;
	(function load(file) {
		const key = file.toLowerCase();
		if (seen.has(key)) return;
		seen.add(key);
		order.push(file);
		const isGraph = key === GRAPH.toLowerCase();
		if (isGraph) graphDepth++;
		if (graphDepth > 0) runtime.add(file);
		let includeDir = path.dirname(file);
		const source = fs.readFileSync(file, 'utf8');
		for (const match of source.matchAll(
			/^[ \t]*#Include(?:Again)?[ \t]+(\*i[ \t]+)?([^;\r\n]+?)[ \t]*(?:;.*)?$/gim
		)) {
			const target = resolveInclude(match[2], file, includeDir);
			if (target && path.normalize(target).toLowerCase() === VARIANT_DIR.toLowerCase()) continue;
			if (!target || !fs.existsSync(target)) {
				if (!match[1])
					throw new Error(`${path.relative(WINDOWS, file)} includes a missing file: ${match[2]}`);
				continue;
			}
			if (fs.statSync(target).isDirectory()) {
				includeDir = target;
				continue;
			}
			load(target);
		}
		if (isGraph) graphDepth--;
	})(ENTRY);
	if (!runtime.size) throw new Error('The entry no longer includes ai/graph.ahk.');
	return { order, runtime };
}

/** Blanks comments and string literals, keeping line numbers. */
function codeOnly(source) {
	return source
		.replace(/^[ \t]*\/\*[\s\S]*?(?:^[ \t]*\*\/|\*\/[ \t]*$)/gm, (block) =>
			block.replace(/[^\n]/g, '')
		)
		.replace(/^[ \t]*;.*$/gm, '')
		.replace(/[ \t];.*$/gm, '')
		.replace(/"(?:[^"`\n]|`.)*"/g, '""')
		.replace(/'(?:[^'`\n]|`.)*'/g, "''");
}

/**
 * Functions, classes and declared globals the files define, each with its
 * signature: the parameter list without blanks, "class" or "global".
 * @returns {Map<string, string>}
 */
function definitions(files) {
	const symbols = new Map();
	for (const file of files) {
		const source = codeOnly(fs.readFileSync(file, 'utf8'));
		for (const match of source.matchAll(
			/^(?:class[ \t]+([A-Za-z_]\w*)|([A-Za-z_]\w*)(\((?:[^()]|\([^()]*\))*\))[ \t]*(?:\{|=>|\n[ \t]*\{))/gm
		)) {
			const name = match[1] || match[2];
			if (!NOT_NAMES.has(name.toLowerCase()))
				symbols.set(name, match[1] ? 'class' : match[3].replace(/\s+/g, ''));
		}
		for (const match of source.matchAll(/^global[ \t]+([A-Za-z_]\w*)/gm))
			symbols.set(match[1], 'global');
	}
	return symbols;
}

/** Names the runtime defines. */
function runtimeSymbols(runtime) {
	return new Set(definitions(runtime).keys());
}

/**
 * Where the off port and the runtime disagree: a symbol the port defines with
 * other parameters, or one the runtime does not define at all.
 * @returns {string[]}
 */
function portDrift(runtime) {
	const full = definitions(runtime);
	const port = definitions([PORT]);
	const drift = [];
	for (const [name, signature] of port) {
		if (PORT_PRIVATE.test(name)) continue;
		if (!full.has(name)) drift.push(`${name} is not a symbol of the runtime`);
		else if (full.get(name) !== signature)
			drift.push(`${name}${signature} differs from the runtime's ${name}${full.get(name)}`);
	}
	return drift;
}

/**
 * Unguarded references from the rest of the driver, as "symbol" -> sorted
 * files; with `answered`, only those whose symbol the off port does not define.
 */
function boundary(answered = new Set()) {
	const { order, runtime } = includeGraph();
	const symbols = runtimeSymbols(runtime);
	for (const name of answered) symbols.delete(name);
	const found = new Map();
	for (const file of order) {
		if (runtime.has(file)) continue;
		const lines = codeOnly(fs.readFileSync(file, 'utf8')).split('\n');
		lines.forEach((line, index) => {
			if (/^[ \t]*global\b/.test(line)) return;
			for (const match of line.matchAll(/(?<![.\w])([A-Za-z_]\w*)\b/g)) {
				const name = match[1];
				if (!symbols.has(name)) continue;
				const window = lines.slice(Math.max(0, index - GUARD_WINDOW), index + 1).join('\n');
				if (window.includes(`IsSet(${name})`)) continue;
				if (!found.has(name)) found.set(name, new Set());
				found.get(name).add(path.relative(WINDOWS, file).split(path.sep).join('/'));
			}
		});
	}
	return Object.fromEntries(
		[...found]
			.sort(([a], [b]) => a.localeCompare(b))
			.map(([name, files]) => [name, [...files].sort()])
	);
}

/** Pairs present in `a` and absent from `b`. */
function missingFrom(a, b) {
	const out = [];
	for (const [name, files] of Object.entries(a))
		for (const file of files) if (!(b[name] || []).includes(file)) out.push(`${name} <- ${file}`);
	return out;
}

/**
 * The scanner's own regressions: a one-line doc comment once blanked the code
 * after it up to the next block comment, and a default argument with
 * parentheses once hid a definition, so both under-counted the boundary.
 */
function selfCheck() {
	const kept = codeOnly('/** One line. */\nCaller() {\n\tTarget()\n}\n/**\n * Block.\n */\n');
	if (!kept.includes('Target()'))
		throw new Error('codeOnly blanked the code after a one-line doc comment.');
	const probe = path.join(WINDOWS, 'ai', 'graph.ahk');
	const original = fs.readFileSync;
	fs.readFileSync = (file, ...rest) =>
		file === probe
			? 'Defaults(Opts := Map(), Flag := true) {\n}\nWrapped(A,\n\tB) {\n}\nCall(1)\n'
			: original(file, ...rest);
	try {
		const symbols = runtimeSymbols([probe]);
		for (const name of ['Defaults', 'Wrapped'])
			if (!symbols.has(name)) throw new Error(`runtimeSymbols missed the definition of ${name}.`);
		if (symbols.has('Call'))
			throw new Error('runtimeSymbols read a top-level call as a definition.');
		// The off port's drift check compares these signatures.
		if (definitions([probe]).get('Wrapped') !== '(A,B)')
			throw new Error('definitions lost the parameter list of a wrapped signature.');
	} finally {
		fs.readFileSync = original;
	}
}

function main() {
	selfCheck();
	const drift = portDrift(includeGraph().runtime);
	if (drift.length) {
		console.error(`The AI-off port drifted from the runtime:\n  ${drift.join('\n  ')}`);
		process.exit(1);
	}
	const all = boundary();
	const current = boundary(new Set(definitions([PORT]).keys()));
	const ledger = JSON.parse(fs.readFileSync(LEDGER, 'utf8'));
	const added = missingFrom(current, ledger.references);
	const removed = missingFrom(ledger.references, current);
	const pairs = Object.values(current).reduce((sum, files) => sum + files.length, 0);
	if (process.argv.includes('--update-baseline')) {
		if (added.length) {
			console.error(
				`Refused: the boundary grew by ${added.length} reference(s):\n  ${added.join('\n  ')}`
			);
			process.exit(1);
		}
		ledger.references = current;
		fs.writeFileSync(LEDGER, JSON.stringify(ledger, null, '\t') + '\n');
		console.log(
			`Ledger rewritten: ${Object.keys(current).length} symbol(s), ${pairs} reference(s).`
		);
		return;
	}
	if (added.length || removed.length) {
		if (added.length)
			console.error(
				`New reference(s) from the driver into the AI runtime that ai/graph_off.ahk does not answer (define it in the port, guard it with IsSet, or move the symbol out of ai/graph.ahk):\n  ${added.join('\n  ')}`
			);
		if (removed.length)
			console.error(
				`Reference(s) gone from the AI runtime boundary; shrink the ledger with --update-baseline:\n  ${removed.join('\n  ')}`
			);
		process.exit(1);
	}
	console.log(
		`AI runtime boundary: ${Object.keys(all).length} symbol(s), ${Object.values(all).reduce((sum, files) => sum + files.length, 0)} unguarded reference(s), ${pairs} not answered by the off port.`
	);
}

main();
