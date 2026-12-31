// tools/mutation/ahk-runner.cjs

/**
 * ==============================================================================
 * MODULE: Trimmed AutoHotkey Test Runner
 * DESCRIPTION:
 * Writes a copy of run_all.ahk that includes only the test files a mutant needs.
 * Compiling the 1,900 others is two thirds of the time a mutant costs.
 *
 * FEATURES & RATIONALE:
 * 1. A dropped test file hands over the production files it includes, at its
 *    own place: some are reached through a test file only, be it one run_all.ahk
 *    names or one a module keeps (support/module_tests.ahk).
 * 2. Kept with the wanted files: those defining a name they or the production
 *    code use, and those setting shared state while the script loads. All test
 *    files share one namespace, and a missing helper is no load error.
 * 3. The rules are read from the sources, so they can miss a dependency. The
 *    lane therefore counts only the tests this runner passes without a mutant.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { readIncludes } = require('./ahk-includes.cjs');
const {
	isDefinition,
	isMember,
	isTest,
	namesInTest,
	readKillStates
} = require('./ahk-kill-state.cjs');
const { opensLine } = require('./ahk-syntax.cjs');
const { fixtureStates } = require('./fixtures.cjs');
const { memo } = require('./memo.cjs');
const { tokenize } = require('./tokens.cjs');

const RUNNER = 'run_all.ahk';
// Test files run_all.ahk does not list yet are included before this comment.
const END_OF_TESTS = '; Watchdog: kill the process if RunTests()';
// Where a test finds the child scripts and the data it names.
const FIXTURES = ['fixtures', 'support'];
const FRAMEWORK = /^(?:test|assert\w*)$/;

// The list of the tests the modules keep, and the function that names them.
const MODULE_TESTS = 'support/module_tests.ahk';
const NAMES_MODULE_TESTS = 'IsModuleTest(*) => true';

/** What a file defines and does at column 0, and every name it uses. */
function readNames(source) {
	const tokens = tokenize(source, 'ahk');
	const defines = new Set();
	const uses = new Set();
	const calls = new Set();
	const effects = new Set();
	tokens.forEach((token, index) => {
		// A key named Class is followed by a sign, which every other file writes too.
		if (token.type !== 'name') return;
		const name = token.text.toLowerCase();
		const next = tokens[index + 1]?.text;
		if (!isMember(tokens, index)) {
			uses.add(name);
			if (next === '(') calls.add(name);
		}
		const previous = tokens[index - 1];
		const starts = opensLine(source, token.start);
		const named = previous?.line === token.line && /^(?:class|global)$/i.test(previous.text);
		if (named) defines.add(name);
		else if (starts && next === ':=') effects.add(name);
		else if (starts && next === '(') {
			if (isDefinition(tokens, index + 1)) defines.add(name);
			else if (!FRAMEWORK.test(name)) effects.add(name);
		}
	});
	return { defines, uses, calls, effects };
}

/** Reads every file the runner includes, once. */
function readTree(tests, extra) {
	const files = new Map();
	const visit = (file) => {
		if (files.has(file)) return;
		const source = fs.readFileSync(path.join(tests, file), 'utf8');
		const includes = readIncludes(source, file, tests)
			.map((directive) => directive.file)
			.filter(Boolean);
		files.set(file, { includes, ...readNames(source) });
		includes.forEach(visit);
	};
	[RUNNER, ...extra].forEach(visit);
	return files;
}

/** The texts of what a test may name without including it, by lower-case file name. */
function readFixtures(tests) {
	const found = new Map();
	for (const folder of FIXTURES.map((name) => path.join(tests, name)).filter(fs.existsSync))
		for (const entry of fs.readdirSync(folder, { recursive: true, withFileTypes: true }))
			if (entry.isFile()) {
				const name = entry.name.toLowerCase();
				const text = fs.readFileSync(path.join(entry.parentPath, entry.name), 'utf8');
				found.set(name, [...(found.get(name) || []), text]);
			}
	return found;
}

/** The test files every runner keeps: they set or define what production code uses. */
function alwaysKept(files, production, owner) {
	const kept = new Set();
	for (const [file, { calls, effects }] of files) {
		if (isTest(file)) {
			if ([...effects].some((name) => production.has(name))) kept.add(file);
		} else
			for (const name of calls)
				if (!production.has(name) && owner.has(name)) kept.add(owner.get(name));
	}
	return kept;
}

/**
 * Reads the suite of one checkout.
 * @param {string} tests Its windows/tests folder.
 * @param {string[]} [extra] Test files run_all.ahk may not include yet.
 * @returns {{write: (selected: string[]) => string, dependencies: (file: string) => string[], killStates: () => ReturnType<typeof readKillStates>, fixtures: () => (file: string) => string, registering: Set<string>}}
 *   write() gives the text of a runner holding the selected files, paths below
 *   tests/; dependencies() lists what a test file runs with, itself included:
 *   the test files kept beside it and the suite's own framework and support;
 *   killStates() reads what a kill by a test file depends on;
 *   fixtures() tells the state of the fixtures a test file names, itself or in a test file
 *   it brings, empty without any: those of the files every runner keeps are left out;
 *   registering holds the listed test files that register tests, whatever their name.
 */
function openRunner(tests, extra = []) {
	const files = readTree(tests, extra);
	const production = new Set();
	const owner = new Map();
	for (const [file, { defines }] of files)
		if (!isTest(file) && file !== RUNNER) for (const name of defines) production.add(name);
	for (const [file, { defines }] of files)
		if (isTest(file)) for (const name of defines) if (!owner.has(name)) owner.set(name, file);
	const always = alwaysKept(files, production, owner);
	const source = fs.readFileSync(path.join(tests, RUNNER), 'utf8');
	const listed = new Set(readTree(tests, []).keys());

	const closure = (selected) => {
		const wanted = new Set();
		const visit = (file) => {
			if (wanted.has(file)) return;
			wanted.add(file);
			const { uses, defines, includes } = files.get(file);
			includes.filter(isTest).forEach(visit);
			for (const name of uses)
				if (!production.has(name) && !defines.has(name) && owner.has(name)) visit(owner.get(name));
		};
		[...always, ...selected].forEach(visit);
		return wanted;
	};
	const write = (selected) => {
		const wanted = closure(selected);
		const handOver = (file, seen) => {
			if (seen.has(file)) return [];
			seen.add(file);
			if (!isTest(file) || wanted.has(file)) return [file];
			return files.get(file).includes.flatMap((other) => handOver(other, seen));
		};
		const lines = (list) => list.map((file) => `#Include ${file}`).join('\n');
		const replaced = (file) => {
			if (file === MODULE_TESTS) {
				const seen = new Set();
				const kept = files.get(file).includes.flatMap((test) => handOver(test, seen));
				return `${lines(kept)}\n${NAMES_MODULE_TESTS}`;
			}
			return isTest(file) ? lines(handOver(file, new Set())) : null;
		};
		// From the last one up, so that the earlier offsets still hold.
		const text = readIncludes(source, RUNNER, tests).reduceRight((made, { start, end, file }) => {
			const written = replaced(file);
			return written === null ? made : made.slice(0, start) + written + made.slice(end);
		}, source);
		const parts = text.split(END_OF_TESTS);
		if (parts.length !== 2) throw new Error(`${RUNNER}: the end of its tests is not marked`);
		const unlisted = selected.filter((file) => !listed.has(file));
		return `${parts[0]}${lines(unlisted)}\n\n${END_OF_TESTS}${parts[1]}`;
	};
	const support = [...files.keys()].filter(
		(file) => !isTest(file) && !file.startsWith('../') && file !== MODULE_TESTS
	);
	const dependencies = (file) => [...new Set([...closure([file]), ...support])].sort();
	const registering = new Set(
		[...listed].filter((file) => isTest(file) && files.get(file).calls.has('test'))
	);
	const states = () => {
		const text = (file) => fs.readFileSync(path.join(tests, file), 'utf8');
		const texts = new Map([...files.keys()].map((file) => [file, text(file)]));
		return readKillStates(texts, RUNNER, [...always], readFixtures(tests));
	};
	const fixtures = () => {
		const statesOf = fixtureStates(readFixtures(tests), namesInTest);
		const named = memo((file) => statesOf(fs.readFileSync(path.join(tests, file), 'utf8')));
		const common = closure([]);
		return (file) => {
			const own = [...closure([file])].filter((other) => other === file || !common.has(other));
			return [...new Set(own.filter(isTest).map(named).filter(Boolean))].sort().join();
		};
	};
	return { dependencies, fixtures, killStates: states, registering, write };
}

module.exports = { isTest, openRunner };
