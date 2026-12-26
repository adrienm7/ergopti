// tools/test/test-windows-receiving-census.cjs

/**
 * ==============================================================================
 * MODULE: The Census Of The Windows Receiving Scenarios Names Every Case
 * DESCRIPTION:
 * run-windows-receiving-scenarios.ps1 lists each case the run must report, in
 * order, so that none drops out in silence. A case renamed in its AutoHotkey file
 * alone passed on Windows and was refused there, at the end of a complete run
 * (2026-12-25). This compares the two sources on every host.
 *
 * FEATURES & RATIONALE:
 * 1. A name a loop builds is compared by its written parts: what a variable adds
 *    may be anything, and at least one listed case must have it.
 * 2. The order is that of the includes in run_all.ahk, then of each file.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT, rel } = require('#paths');
const { keptPath, windowsSuite } = require('../lib/drivers/driver-tests.cjs');

const SLUG = '(phys-w-receiving';
const TESTS = `${rel('ergoptia.windows')}/tests`;
const read = (file) => fs.readFileSync(path.join(REPO_ROOT, file), 'utf8').replace(/^\uFEFF/, '');

/** The names the runner expects: single-quoted, where '' is one quote. */
function censusOf(source) {
	const [, list] = /\$ExpectedNames = @\(([\s\S]*?)\n\)/.exec(source) ?? [];
	assert.ok(list, 'the runner holds its census');
	return [...list.matchAll(/^\s*'((?:[^']|'')*)',?\s*$/gm)].map(([, name]) =>
		name.replaceAll("''", "'")
	);
}

/** The names of a file's cases, each as a pattern whose variables match any text. */
function casesOf(source) {
	const escape = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
	return [...source.matchAll(/^[ \t]*Test\(((?:"[^"\n]*"|[^",])+),/gm)]
		.map(([, name]) => name)
		.filter((name) => name.includes(SLUG))
		.map((name) => {
			const parts = name.split(/"([^"\n]*)"/);
			const pattern = parts.map((part, at) => {
				if (at % 2 === 1) return escape(part);
				return /[\w[\]]/.test(part) ? '.+' : '';
			});
			return new RegExp(`^${pattern.join('')}$`);
		});
}

/**
 * Where the census and the cases differ.
 * @param {string[]} census Expected names, in order.
 * @param {RegExp[]} cases Patterns of the cases, in order.
 * @returns {string[]} Problems.
 */
function differences(census, cases) {
	const places = census.map((name) => cases.findIndex((pattern) => pattern.test(name)));
	const unknown = census.filter((_, at) => places[at] < 0);
	const known = places.filter((place) => place >= 0);
	return [
		...unknown.map((name) => `no case has the listed name: ${name}`),
		...cases
			.filter((_, at) => !places.includes(at))
			.map((pattern) => `the census leaves out: ${pattern.source}`),
		...(known.some((place, at) => at > 0 && place < known[at - 1])
			? ['the census is not in the order of the cases']
			: [])
	];
}

// The comparison sees a renamed, a missing and a moved case.
const sample = casesOf(
	'Test("a: one (phys-w-receiving-x)",\n\tFn)\n\tTest("a: when " . Row[2] . " ends (phys-w-receiving-x)", Fn)\nTest("other", Fn)'
);
assert.equal(sample.length, 2);
const whole = ['a: one (phys-w-receiving-x)', 'a: when it ends (phys-w-receiving-x)'];
assert.deepEqual(differences(whole, sample), []);
assert.equal(differences(['a: two (phys-w-receiving-x)', whole[1]], sample).length, 2, 'renamed');
assert.equal(differences(whole.slice(1), sample).length, 1, 'left out');
assert.equal(differences([...whole].reverse(), sample).length, 1, 'moved');

const included = [...windowsSuite().matchAll(/^#Include (unit\/\S+\.ahk)\s*$/gm)].map(([, file]) =>
	keptPath(`${TESTS}/${file}`)
);
const cases = included.flatMap((file) => casesOf(read(file)));
const census = censusOf(read(`${rel('tools.test')}/run-windows-receiving-scenarios.ps1`));
assert.ok(cases.length > 0 && census.length > 0, 'both sources hold cases');
assert.deepEqual(differences(census, cases), []);
console.log(`[OK] ${census.length} receiving cases are listed as ${cases.length} tests name them.`);
