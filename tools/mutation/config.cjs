// tools/mutation/config.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Configurations
 * DESCRIPTION:
 * Reads a module's <name>.mutation.json: the code it mutates, the unit tests
 * that must kill the mutants, and the mutants proven equivalent.
 *
 * FEATURES & RATIONALE:
 * 1. The required score is 100 % and is written nowhere else: no module can
 *    lower it.
 * 2. An equivalent mutant is named one by one with the reason nothing can
 *    observe it; « occurrence » counts from 1 those that look alike. An entry
 *    without it holds only if all of them survive (equivalents.cjs). An entry
 *    matching no surviving mutant fails the final run, so the list never hides a
 *    test that came later.
 * 3. The files live together in the modules folder beside this one rather than at each
 *    module root: a driver folder is shipped to users as it stands.
 * 4. A path is a template: `{id}` is a folder of manifest/paths.json and
 *    `{app.file_stem}` a name of manifest/products.json.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const products = require('../lib/product/products.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const { REPO_ROOT } = repoPaths;

const CONFIG_SUFFIX = '.mutation.json';
const LANES = ['linux', 'macos', 'windows', 'node', 'go', 'python', 'shell', 'powershell', 'c'];
const MIN_REASON = 20;
// What makes a pattern more than one path.
const WILDCARD = /[*?[\]{}()!+@\\]/;
// What lets a pattern match a path that does not open as it is written: `\` read as `/`, an
// empty part, or a part made of dots, which braces can compose (`a/{..,b}/c` matches `c`).
const MOVES = /\\|\/\/|[/{},.]\.(?:[/{},.]|$)/;

/**
 * The path a template names. `{app.file_stem}` is a name of manifest/products.json, so
 * that a file named after the product is listed without spelling the product.
 */
const expand = (template) =>
	repoPaths.expand(template.replace(/\{app\.(\w+)\}/g, (_, field) => products.name('app', field)));

/** Refuses an object holding another key than the ones listed. */
function onlyKeys(value, keys, where) {
	for (const key of Object.keys(value))
		if (!keys.includes(key)) throw new Error(`${where}: unknown key "${key}"`);
}

/** Compiles some globs into one predicate; a plain path is compared, a hundred times quicker. */
function anyOf(globs) {
	// `a//b` and `a/./b` spell no path git lists: they stay patterns, which match `a/b`.
	const plain = new Set(globs.filter((glob) => !WILDCARD.test(glob) && !MOVES.test(glob)));
	// What a file starts with to match, read before the pattern: over the whole repository
	// the pattern is dear and nearly every file is of another folder.
	const wild = globs
		.filter((glob) => !plain.has(glob))
		.map((glob) => ({ glob, start: MOVES.test(glob) ? '' : glob.split(WILDCARD)[0] }));
	return (file) =>
		plain.has(file) ||
		wild.some(({ glob, start }) => file.startsWith(start) && path.posix.matchesGlob(file, glob));
}

/** Compiles repository globs (`!` excludes) into one predicate. */
function matcher(globs, where) {
	if (!Array.isArray(globs) || globs.length === 0) throw new Error(`${where}: a list is required`);
	const paths = globs.map((glob) => (glob[0] === '!' ? `!${expand(glob.slice(1))}` : expand(glob)));
	const included = anyOf(paths.filter((glob) => glob[0] !== '!'));
	const excluded = anyOf(paths.filter((glob) => glob[0] === '!').map((glob) => glob.slice(1)));
	return (file) => included(file) && !excluded(file);
}

/**
 * Reads one configuration.
 * @param {string} file Its path.
 * @returns {{file: string, targets: object[], equivalents: object[]}}
 */
function readConfig(file) {
	const where = path.relative(REPO_ROOT, path.resolve(file));
	const raw = JSON.parse(fs.readFileSync(file, 'utf8'));
	onlyKeys(raw, ['schema', 'targets', 'equivalents'], where);
	if (raw.schema !== 1) throw new Error(`${where}: unsupported schema ${raw.schema}`);
	const targets = raw.targets.map((target, index) => {
		const at = `${where} target ${index + 1}`;
		onlyKeys(target, ['lane', 'mutate', 'tests'], at);
		if (!LANES.includes(target.lane)) throw new Error(`${at}: unknown lane "${target.lane}"`);
		// The other lanes own one test folder; the tests of these stand all over the repository.
		if (['python', 'shell', 'powershell', 'c'].includes(target.lane) && !target.tests)
			throw new Error(`${at}: "tests" is required`);
		return {
			lane: target.lane,
			mutate: matcher(target.mutate, `${at} mutate`),
			tests: target.tests ? matcher(target.tests, `${at} tests`) : () => true
		};
	});
	const equivalents = (raw.equivalents || []).map((entry, index) => {
		const at = `${where} equivalent ${index + 1}`;
		onlyKeys(entry, ['file', 'source', 'original', 'replacement', 'occurrence', 'reason'], at);
		for (const key of ['file', 'source', 'original', 'replacement', 'reason'])
			if (typeof entry[key] !== 'string') throw new Error(`${at}: "${key}" is required`);
		const { occurrence = 1 } = entry;
		if (!Number.isSafeInteger(occurrence) || occurrence < 1)
			throw new Error(`${at}: "occurrence" counts from 1`);
		if (entry.reason.length < MIN_REASON) throw new Error(`${at}: the reason explains nothing`);
		return { ...entry, file: expand(entry.file) };
	});
	return { file: where, targets, equivalents };
}

module.exports = { CONFIG_SUFFIX, expand, readConfig };
