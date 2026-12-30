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
 * 3. Code left out of the measure is named with its reason too: a score never
 *    grows because a file silently left it.
 * 4. An equivalent's file may hold a « * » for a folder whose name a rename changes,
 *    as the excluded files do: it must name exactly one file.
 * 5. The files live together in the modules folder beside this one rather than at each
 *    module root: a driver folder is shipped to users as it stands.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT, expand } = require('../lib/repo-paths.cjs');

const CONFIG_SUFFIX = '.mutation.json';
const LANES = ['linux', 'macos', 'windows', 'node', 'go', 'python', 'shell', 'swift'];
const MIN_REASON = 20;
// What makes a pattern more than one path.
const WILDCARD = /[*?[\]{}()!+@\\]/;

/** Refuses an object holding another key than the ones listed. */
function onlyKeys(value, keys, where) {
	for (const key of Object.keys(value))
		if (!keys.includes(key)) throw new Error(`${where}: unknown key "${key}"`);
}

/** Compiles some globs into one predicate; a plain path is compared, a hundred times quicker. */
function anyOf(globs) {
	const plain = new Set(globs.filter((glob) => !WILDCARD.test(glob)));
	const wild = globs.filter((glob) => !plain.has(glob));
	return (file) => plain.has(file) || wild.some((glob) => path.posix.matchesGlob(file, glob));
}

/** Compiles repository globs (`!` excludes) into one predicate. */
function matcher(globs, where) {
	if (!Array.isArray(globs) || globs.length === 0) throw new Error(`${where}: a list is required`);
	const paths = globs.map((glob) => (glob[0] === '!' ? `!${expand(glob.slice(1))}` : expand(glob)));
	const included = anyOf(paths.filter((glob) => glob[0] !== '!'));
	const excluded = anyOf(paths.filter((glob) => glob[0] === '!').map((glob) => glob.slice(1)));
	return (file) => included(file) && !excluded(file);
}

/** Refuses a reason too short to be one. */
function explained({ reason }, at) {
	if (typeof reason !== 'string') throw new Error(`${at}: "reason" is required`);
	if (reason.length < MIN_REASON) throw new Error(`${at}: the reason explains nothing`);
}

/**
 * The one file an equivalent names; a « * » in it that leads to none or to several is refused.
 * @param {string} file The path, with its `{id}` templates.
 * @param {string} at Where it is written, for the refusal.
 * @returns {string} The repository-relative path.
 */
function oneFile(file, at) {
	const place = expand(file);
	if (!place.includes('*')) return place;
	const found = fs.globSync(place, { cwd: REPO_ROOT });
	if (found.length !== 1) throw new Error(`${at}: "file" names ${found.length} files, not one`);
	return found[0].split(path.sep).join(path.posix.sep);
}

/**
 * Reads one configuration.
 * @param {string} file Its path.
 * @returns {{file: string, targets: object[], excluded: ((file: string) => boolean)[], equivalents: object[]}}
 */
function readConfig(file) {
	const where = path.relative(REPO_ROOT, path.resolve(file));
	const raw = JSON.parse(fs.readFileSync(file, 'utf8'));
	onlyKeys(raw, ['schema', 'targets', 'excluded', 'equivalents'], where);
	if (raw.schema !== 1) throw new Error(`${where}: unsupported schema ${raw.schema}`);
	const excluded = (raw.excluded || []).map((entry, index) => {
		const at = `${where} excluded ${index + 1}`;
		onlyKeys(entry, ['files', 'reason'], at);
		explained(entry, at);
		return matcher(entry.files, at);
	});
	const targets = raw.targets.map((target, index) => {
		const at = `${where} target ${index + 1}`;
		onlyKeys(target, ['lane', 'mutate', 'tests'], at);
		if (!LANES.includes(target.lane)) throw new Error(`${at}: unknown lane "${target.lane}"`);
		// The other lanes own one test folder; Python tests stand all over the repository.
		if (['python', 'shell'].includes(target.lane) && !target.tests)
			throw new Error(`${at}: "tests" is required`);
		const chosen = matcher(target.mutate, `${at} mutate`);
		return {
			lane: target.lane,
			mutate: (path) => chosen(path) && !excluded.some((left) => left(path)),
			tests: target.tests ? matcher(target.tests, `${at} tests`) : () => true
		};
	});
	const equivalents = (raw.equivalents || []).map((entry, index) => {
		const at = `${where} equivalent ${index + 1}`;
		onlyKeys(entry, ['file', 'source', 'original', 'replacement', 'occurrence', 'reason'], at);
		for (const key of ['file', 'source', 'original', 'replacement'])
			if (typeof entry[key] !== 'string') throw new Error(`${at}: "${key}" is required`);
		const { occurrence = 1 } = entry;
		if (!Number.isSafeInteger(occurrence) || occurrence < 1)
			throw new Error(`${at}: "occurrence" counts from 1`);
		explained(entry, at);
		return { ...entry, file: oneFile(entry.file, at) };
	});
	return { file: where, targets, excluded, equivalents };
}

module.exports = { CONFIG_SUFFIX, readConfig };
