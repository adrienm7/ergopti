// tools/test/test-cross-language-duplicates.cjs

/**
 * ==============================================================================
 * MODULE: Cross-Language Duplicates Ratchet
 * DESCRIPTION:
 * Finds one rule written in the folders of two systems or more, whatever the
 * language: the same set of strings (three or more, any order), the same named
 * number constant (MAX_WORD = 30 in Lua and maxWord = 30 in Swift), the same
 * regular expression, the same text. Each such copy is a place where the
 * systems can drift. A copy already there is listed in a baseline that only
 * shrinks; a new one fails: write it once, in the shared module or the shared
 * core (skill shared-first), with a shared case file every system replays.
 *
 * ROOT CAUSE GUARDED:
 * The phones and the computers carried their own copies of the same lists,
 * limits and texts (the shared-core plan): the « = » sums alone had four,
 * and two of them already disagreed.
 *
 * USAGE: npm run test:cross-language-duplicates [-- --init | --shrink | --self-test]
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const {
	SET_MIN,
	findings,
	normalName,
	systemOf
} = require('../lib/quality/system-folder-code.cjs');

/** A package folder for the planted cases, from the manifest. */
const FIXTURE = `${repoPaths.rel('packages')}/features/x`;
const BASELINE_REL = repoPaths.rel(
	'tools.lint',
	'baselines/cross-language-duplicate-baseline.json'
);
const BASELINE = path.join(repoPaths.REPO_ROOT, BASELINE_REL);
/** A constant name shorter than this (N, X, MAX) names nothing in particular. */
const NAME_MIN = 4;
const SAMPLE = 80;

/** The keys of one file's rules, each with a sample a person can search for. */
function keysOf(rel, text) {
	const found = findings(rel, text);
	const keys = [];
	for (const list of found.lists) {
		const set = [...new Set(list)].sort();
		if (set.length >= SET_MIN) keys.push(['set', JSON.stringify(set)]);
	}
	for (const { name, value } of found.constants)
		if (normalName(name).length >= NAME_MIN)
			keys.push(['constant', `${normalName(name)}=${Number(value)}`]);
	for (const pattern of found.regexes) keys.push(['regex', pattern]);
	for (const words of found.texts) keys.push(['text', words]);
	return keys;
}

/**
 * The rules that two systems or more both hold.
 * @param {Array<[string, string]>} files Path and content of every candidate file.
 * @returns {Record<string, {sample: string, systems: string[]}>}
 */
function duplicates(files) {
	const seen = new Map();
	for (const [rel, text] of files) {
		const system = systemOf(rel);
		if (!system) continue;
		for (const [kind, value] of keysOf(rel, text)) {
			const id = `${kind}:${crypto.createHash('sha256').update(value).digest('hex').slice(0, 16)}`;
			if (!seen.has(id)) seen.set(id, { sample: value.slice(0, SAMPLE), systems: new Set() });
			seen.get(id).systems.add(system);
		}
	}
	const result = {};
	for (const [id, { sample, systems }] of [...seen].sort(([left], [right]) =>
		left.localeCompare(right)
	))
		if (systems.size > 1) result[id] = { sample, systems: [...systems].sort() };
	return result;
}

function selfTest() {
	const files = [
		[
			`${FIXTURE}/src/android/A.java`,
			'static final int MAX_WORDS = 30;\nString s = "Supprimer le mot suivant";'
		],
		[`${FIXTURE}/src/ios/A.swift`, 'static let maxWords = 30\nlet s = "Supprimer le mot suivant"'],
		[`${FIXTURE}/src/windows/a.ahk`, 'LIST := ["c", "b", "a"]'],
		[`${FIXTURE}/src/linux/a.lua`, 'local LIST = { "a", "b", "c" }'],
		[`${FIXTURE}/src/common/a.lua`, 'local ONLY_SHARED = { "a", "b", "c" }']
	];
	const found = Object.values(duplicates(files)).map(
		({ sample, systems }) => `${sample} ${systems.join('+')}`
	);
	assert.deepEqual(
		new Set(found),
		new Set([
			'["a","b","c"] linux+windows',
			'Supprimer le mot suivant android+ios',
			'maxwords=30 android+ios'
		])
	);
}

function main(argv) {
	selfTest();
	if (argv.includes('--self-test'))
		return console.log('cross-language duplicates: self-test passed');
	const files = gitPaths(repoPaths.REPO_ROOT, ['ls-files', '-z'])
		.filter((rel) => systemOf(rel))
		.map((rel) => [rel, fs.readFileSync(path.join(repoPaths.REPO_ROOT, rel), 'utf8')]);
	const current = duplicates(files);
	const write = (keys) =>
		fs.writeFileSync(
			BASELINE,
			`${JSON.stringify(
				{
					_comment:
						'Rules written in the folders of two systems or more (same string set, constant, regex or text), by key. It may only shrink: write the rule once in the shared module or core, then npm run test:cross-language-duplicates -- --shrink. A new key fails.',
					keys
				},
				null,
				'\t'
			)}\n`
		); // host-bound: --init and --shrink rewrite the committed baseline, on request
	if (argv.includes('--init')) {
		if (fs.existsSync(BASELINE)) throw new Error(`${BASELINE_REL} exists; use --shrink`);
		write(current);
		return console.log(`cross-language duplicates: wrote ${Object.keys(current).length} key(s)`);
	}
	const baseline = JSON.parse(fs.readFileSync(BASELINE, 'utf8')).keys;
	const added = Object.keys(current).filter((id) => !(id in baseline));
	const gone = Object.keys(baseline).filter((id) => !(id in current));
	if (argv.includes('--shrink'))
		write(Object.fromEntries(Object.entries(baseline).filter(([id]) => id in current)));
	if (added.length > 0) {
		console.error(
			`cross-language duplicates: ${added.length} new rule(s) written in several systems; write each once, in the shared module or core (skill shared-first):`
		);
		for (const id of added)
			console.error(`  ${current[id].systems.join(' + ')}: ${current[id].sample}`);
		process.exit(1);
	}
	if (gone.length > 0 && !argv.includes('--shrink')) {
		console.error(
			`cross-language duplicates: ${gone.length} copy(ies) gone; commit the lower baseline: npm run test:cross-language-duplicates -- --shrink`
		);
		process.exit(1);
	}
	console.log(
		`cross-language duplicates: ok (${Object.keys(current).length} left in the baseline)`
	);
}

main(process.argv.slice(2));
