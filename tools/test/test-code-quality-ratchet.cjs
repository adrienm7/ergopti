// tools/test/test-code-quality-ratchet.cjs

/**
 * ==============================================================================
 * MODULE: Code Quality Ratchet
 * DESCRIPTION:
 * Holds every JavaScript, TypeScript and Lua file of the repository to the
 * structural rules of skill quality-bar: short files and functions, low
 * complexity, no duplicated block, no import cycle and no export that no other
 * file names. {tools.lib}/quality/code.cjs defines each kind and its threshold;
 * the per-file counts sit in {tools.lint}/baselines/code-quality-baseline.json and may
 * only go down, and a new file starts at zero.
 *
 * FEATURES & RATIONALE:
 * 1. Whole-tree facts: clones, cycles and dead exports join every file, so
 *    the measurement always reads the whole tree, even in a change-scoped run;
 *    the scope only narrows which files' counts are compared.
 * 2. Content cache: a file's facts are keyed by the hash of its text and of
 *    the scanner, under node_modules/.cache, so a repeated run re-parses only
 *    the files that changed. A stale entry cannot survive: a new scanner or a
 *    new text is a new key.
 * 3. Exempt: generated outputs, vendored code, the archived old/ tree,
 *    minified bundles and the Claude skill mirror.
 *
 * USAGE: node {tools.test}/test-code-quality-ratchet.cjs [--shrink|--report|--self-test]
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { mountFiles } = require('../build/mounts/build-module-mounts.cjs');
const { allOutputs } = require('../build/generators/generators.cjs');
const { scannedFiles, readText, compare, runCli } = require('../lib/quality/literal-ratchet.cjs');
const cq = require('../lib/quality/code.cjs');
const { TREES_REL } = require('../lib/paths.cjs');
const { importGraph, cycleMembers } = require('../lib/quality/cross-file.cjs');

const BASELINE_REL = repoPaths.rel('tools.lint', 'baselines/code-quality-baseline.json');
const CACHE_FILE = path.join(
	repoPaths.REPO_ROOT,
	'node_modules',
	'.cache',
	'ergopti-code-quality.json'
);
const SELF_REL = path.posix.join(repoPaths.rel('tools.test'), path.basename(__filename));
// Every module of the scanner, and the parser's version, key the cache.
const SCANNER_DIR = path.join(__dirname, '..', 'lib', 'quality');
const SCANNER_KEY = fs
	.readdirSync(SCANNER_DIR)
	.sort()
	.reduce(
		(hash, name) => hash.update(name).update(fs.readFileSync(path.join(SCANNER_DIR, name))),
		crypto.createHash('sha1').update(require('@babel/parser/package.json').version)
	)
	.digest('hex');

const EXEMPT = {
	exemptGlobs: [
		'**/vendor/**',
		'**/_generated/**',
		'**/node_modules/**',
		'**/old/**',
		'**/*.min.js',
		'.claude/**'
	],
	exemptFiles: [BASELINE_REL, ...allOutputs()]
};

function loadCache() {
	try {
		const cache = JSON.parse(fs.readFileSync(CACHE_FILE, 'utf8'));
		return cache.scanner === SCANNER_KEY ? cache.files : {};
	} catch (error) {
		if (error.code === 'ENOENT' || error instanceof SyntaxError) return {};
		throw error;
	}
}

function saveCache(files) {
	fs.mkdirSync(path.dirname(CACHE_FILE), { recursive: true });
	fs.writeFileSync(CACHE_FILE, JSON.stringify({ scanner: SCANNER_KEY, files }));
}

/**
 * Measures the whole tree once.
 * @returns {Record<string, Record<string, number>>} Per-file counts.
 */
function measureTree() {
	const cache = loadCache();
	const fresh = {};
	const facts = new Map();
	const words = new Map();
	for (const rel of scannedFiles(EXEMPT, null)) {
		const text = readText(rel);
		if (text === null) continue;
		const key = crypto.createHash('sha1').update(rel).update('\0').update(text).digest('base64');
		let entry = cache[key];
		if (!entry) {
			const measured = cq.measureFile(rel, text);
			entry = { words: [...cq.wordsOf(text)].join(' '), facts: measured };
		}
		fresh[key] = entry;
		words.set(rel, entry.words ? entry.words.split(' ') : []);
		if (entry.facts) facts.set(rel, entry.facts);
	}
	saveCache(fresh);
	// A package file is required by the name its mount gives it.
	const places = new Map(mountFiles().map(({ source, mount }) => [source, mount]));
	const counts = cq.crossFile(facts, words, places);
	assertNoHiddenCycle(facts, places, counts);
	return counts;
}

/**
 * Refuses a measure in which a mount hides an import cycle. The tree is read a
 * second time as it runs, with every Lua package file at its mount path, where
 * a name needs no translation: both readings must find the same files.
 * @param {Map<string, object>} facts The measured files.
 * @param {Map<string, string>} places Each mounted file's mount path.
 * @param {Record<string, Record<string, number>>} counts The measure to check.
 */
function assertNoHiddenCycle(facts, places, counts) {
	const running = new Map();
	for (const [file, fact] of facts)
		if (file.endsWith('.lua')) running.set(places.get(file) ?? file, { file, fact });
	const graph = importGraph(new Map([...running].map(([at, { fact }]) => [at, fact])));
	const hidden = [...cycleMembers(graph)]
		.map((at) => running.get(at).file)
		.filter((file) => !counts[file]?.import_cycle);
	assert.deepEqual(hidden, [], 'a module mount hides these import cycles');
}

/** A cycle through a package file: only its mount path carries the required name. */
function mountSelfTest() {
	const across = new Map([
		['app/x/core/a.lua', cq.measureFile('a.lua', 'local m = require("metrics.b")\nreturn {}\n')],
		['pkg/src/b.lua', cq.measureFile('b.lua', 'local a = require("core.a")\nreturn {}\n')]
	]);
	const places = new Map([['pkg/src/b.lua', 'app/x/metrics/b.lua']]);
	assert.deepEqual(cq.crossFile(across, new Map()), {}, 'unseen without the mount path');
	assert.throws(
		() => assertNoHiddenCycle(across, places, cq.crossFile(across, new Map())),
		/a module mount hides these import cycles/
	);
	assert.deepEqual(cq.crossFile(across, new Map(), places), {
		'app/x/core/a.lua': { import_cycle: 1 },
		'pkg/src/b.lua': { import_cycle: 1 }
	});
}

function selfTest() {
	const fn = (body) => `function f(a) {\n${body}\n}\n`;
	// A long, complex function and a long file are each seen.
	const branches = Array.from({ length: 16 }, (_, i) => `\tif (a === ${i}) return ${i};`).join(
		'\n'
	);
	const longBody = Array.from({ length: 85 }, (_, i) => `\tconst v${i} = ${i};`).join('\n');
	const js = (text) => cq.localCounts(cq.measureFile('x.js', text));
	assert.deepEqual(js(fn(branches)), { complex_function: 1 });
	assert.deepEqual(js(fn(longBody)), { long_function: 1 });
	assert.deepEqual(js('x = 1;\n'.repeat(601)), { long_file: 2 });
	// A browser module's wrapper is the file's scope: its length is the file's,
	// its inner functions and its own branches are still measured.
	for (const wrap of [
		(body) => `var X = (function () {\n${body}\n})();`,
		(body) => `(function () {\n${body}\n}());`,
		(body) => `(() => {\n${body}\n})();`,
		(body) => `!function () {\n${body}\n}();`,
		(body) => `window.X = (function () {\n${body}\n}).call(this);`,
		(body) => `export const X = (function () {\n${body}\n})();`
	]) {
		assert.deepEqual(js(wrap(longBody)), {}, wrap('…'));
		assert.deepEqual(js(wrap(fn(longBody))), { long_function: 1 }, wrap('long inner function'));
		assert.deepEqual(js(wrap(branches)), { complex_function: 1 }, wrap('its own branches'));
	}
	// Not a module's scope: an async main, a nested invocation, a function kept for later.
	for (const procedure of [
		`(async () => {\n${longBody}\n})();`,
		`function f() {\n\treturn (function () {\n${longBody}\n\t})();\n}`,
		`var X = function () {\n${longBody}\n};`,
		`run(function () {\n${longBody}\n});`
	])
		assert.ok(js(procedure).long_function >= 1, procedure.slice(0, 40));
	// Lua blocks: keywords inside strings and comments open nothing.
	const lua =
		'local M = {}\nfunction M.f(a)\n\tlocal s = "end if do"\n\t-- end\n\tif a and a.end then return 1 end\nend\nreturn M\n';
	const luaFns = cq.measureFile('x.lua', lua).functions;
	assert.equal(luaFns.length, 1);
	assert.equal(luaFns[0].lines, 5);
	assert.equal(luaFns[0].complexity, 3);
	// Cross-file: a cycle, a clone and an export nobody names.
	const clone = Array.from({ length: 30 }, (_, i) => `total += item${i} * ${i};`).join('\n');
	const files = {
		'a.js': `const b = require('./b.js');\n${clone}\nmodule.exports = { usedName, unusedName };`,
		'b.js': `const a = require('./a.js');\na.usedName();\n${clone}\n`,
		'c.lua': 'local d = require("d")\nreturn {}\n',
		'd.lua': 'local c = require("c")\nreturn {}\n'
	};
	const facts = new Map(Object.entries(files).map(([f, t]) => [f, cq.measureFile(f, t)]));
	const words = new Map(Object.entries(files).map(([f, t]) => [f, cq.wordsOf(t)]));
	// Each driver resolves a shared module name in its own tree first.
	const factsOf = (code) => cq.measureFile('m.lua', code);
	const trees = new Map([
		[`${TREES_REL}/linux/core/a.lua`, factsOf('local b = require("core.b")\nreturn {}\n')],
		[`${TREES_REL}/linux/core/b.lua`, factsOf('local a = require("core.a")\nreturn {}\n')],
		[`${TREES_REL}/macos/core/a.lua`, factsOf('local b = require("core.b")\nreturn {}\n')],
		[`${TREES_REL}/macos/core/b.lua`, factsOf('return {}\n')]
	]);
	assert.deepEqual(cq.crossFile(trees, new Map()), {
		[`${TREES_REL}/linux/core/a.lua`]: { import_cycle: 1 },
		[`${TREES_REL}/linux/core/b.lua`]: { import_cycle: 1 }
	});
	const counts = cq.crossFile(facts, words);
	assert.deepEqual(counts['a.js'], { duplicate_block: 1, import_cycle: 1, dead_export: 1 });
	assert.deepEqual(counts['b.js'], { duplicate_block: 1, import_cycle: 1 });
	assert.deepEqual(counts['c.lua'], { import_cycle: 1 });
	mountSelfTest();
	assert.equal(
		compare({ 'a.js': { dead_export: 2 } }, { 'a.js': { dead_export: 1 } }).rises.length,
		1
	);
}

if (require.main === module) {
	let tree = null;
	runCli({
		name: 'code quality',
		baselineRel: BASELINE_REL,
		comment:
			'Per file departures from the structural rules of skill quality-bar ({tools.lib}/quality/code.cjs defines each kind, limits.cjs its threshold). Counts may only go down and a new file starts at zero; after a cleanup run ' +
			`node ${SELF_REL} --shrink and commit this file with it.`,
		riseHint:
			'split the long file or function, lower its branching, share the duplicated block, break the cycle or drop the unused export',
		...EXEMPT,
		count: (rel) => {
			if (tree === null) tree = measureTree();
			return tree[rel] || {};
		},
		selfTest
	});
}
