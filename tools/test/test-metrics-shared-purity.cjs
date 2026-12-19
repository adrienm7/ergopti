// tools/test/test-metrics-shared-purity.cjs

/**
 * ==============================================================================
 * MODULE: Shared Metrics Purity Gate
 * DESCRIPTION:
 * The shared metrics engine becomes the common code of @ergopti/metrics
 * (restructure plan section 9.9: the common code stays pure, no OS call). Each
 * driver owns its file system and clock and hands them to the engine, so no
 * shared metrics Lua file opens a file, reads the clock or the environment,
 * or resolves a driver path itself. The files that still do are listed here,
 * and the list only shrinks: a listed file that became pure must leave it.
 * The self-tests plant each forbidden call, then the real tree must pass.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { sharedRel } = require('../lib/paths.cjs');

const ENGINE_REL = sharedRel('metrics', 'engine');

/** The OS calls a shared engine file may not make, each with its reason. */
const FORBIDDEN = Object.freeze([
	{ pattern: /\bio\.(open|lines|popen|read|write)\b/, what: 'a file or process I/O call' },
	{
		pattern: /\bos\.(date|time|clock|getenv|execute|remove|rename|tmpname|exit)\b/,
		what: 'an os call'
	},
	{
		// core.fs.engine.native_path stays allowed: pure path text, no file system.
		pattern: /require\(\s*["']core\.fs\.(engine\.paths|adapters\.[\w.]+)["']\s*\)/,
		what: 'a driver path or file-system module'
	}
]);

/** Files that still make an OS call, until the driver hands it in. Only shrinks. */
const STILL_IMPURE = Object.freeze(['local_time.lua', 'maintenance.lua', 'view/studio_ngrams.lua']);

/**
 * Lists the forbidden calls of one Lua source, comments left out.
 * @param {string} text The Lua source.
 * @returns {string[]} One entry per forbidden call kind found.
 */
function forbiddenCalls(text) {
	const code = text
		.split('\n')
		.map((line) => line.replace(/--.*$/, ''))
		.join('\n');
	return FORBIDDEN.filter(({ pattern }) => pattern.test(code)).map(({ what }) => what);
}

/**
 * Lists the Lua files of a folder, recursively, as POSIX paths relative to it.
 * @param {string} root The folder.
 * @returns {string[]} The files, sorted.
 */
function luaFiles(root) {
	const out = [];
	const walk = (dir) => {
		for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
			const full = path.join(dir, entry.name);
			if (entry.isDirectory()) walk(full);
			else if (entry.name.endsWith('.lua'))
				out.push(path.relative(root, full).split(path.sep).join('/'));
		}
	};
	walk(root);
	return out.sort();
}

// Self-tests: each forbidden call is found, a comment is not.
assert.deepEqual(forbiddenCalls('local f = io.open(p, "r")'), ['a file or process I/O call']);
assert.deepEqual(forbiddenCalls('return os.date("%Y")'), ['an os call']);
assert.deepEqual(forbiddenCalls('local P = require("core.fs.engine.paths")'), [
	'a driver path or file-system module'
]);
assert.deepEqual(forbiddenCalls('local F = require("core.fs.adapters.file_system")'), [
	'a driver path or file-system module'
]);
assert.deepEqual(forbiddenCalls('-- the driver calls io.open and os.time for us'), []);
assert.deepEqual(forbiddenCalls('local d = require("core.fs.engine.native_path").dirname(p)'), []);
assert.deepEqual(forbiddenCalls('local t = ports.read(path)'), []);

// The real tree: only the listed files make OS calls, and each listed one still does.
const root = path.join(repoPaths.REPO_ROOT, ENGINE_REL);
const problems = [];
const impure = new Set();
for (const rel of luaFiles(root)) {
	const calls = forbiddenCalls(fs.readFileSync(path.join(root, rel), 'utf8'));
	if (calls.length === 0) continue;
	impure.add(rel);
	if (!STILL_IMPURE.includes(rel))
		problems.push(`${ENGINE_REL}/${rel}: ${calls.join(', ')}; take it from the driver instead`);
}
for (const rel of STILL_IMPURE)
	if (!impure.has(rel))
		problems.push(`${ENGINE_REL}/${rel} is pure now: remove it from STILL_IMPURE`);
assert.deepEqual(problems, [], `shared metrics purity:\n  ${problems.join('\n  ')}`);
console.log(`metrics shared purity: ok (${STILL_IMPURE.length} file(s) left to make pure)`);
