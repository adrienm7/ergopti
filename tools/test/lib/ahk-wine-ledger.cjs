// tools/test/lib/ahk-wine-ledger.cjs

/**
 * ==============================================================================
 * MODULE: Wine Ledger
 * DESCRIPTION:
 * Judges a run of the Windows suite under Wine against ahk-wine-ledger.json,
 * the tracked list of the tests Wine cannot pass, each with its cause.
 *
 * FEATURES & RATIONALE:
 * 1. A red outside the ledger is a red like any other.
 * 2. A listed test that passes is stale and fails the run, so an entry leaves
 *    the ledger as soon as Wine or the test improves. Causes marked unstable
 *    are the exception: their outcome depends on timing under Wine, so a pass
 *    proves nothing about the next run.
 * 3. Another Wine than the ledger's may pass more, so stale entries count only
 *    under the version the ledger was established with.
 * 4. The ledger says nothing about Windows: every listed test still runs, and
 *    must pass, in the Windows CI.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

// What test_framework.ahk says of a test that leaves process state behind.
const RESIDUE = 'Test LEFT process state behind';
const LEDGER_NAME = 'ahk-wine-ledger.json';
const LEDGER_FILE = path.join(__dirname, '..', LEDGER_NAME);
const RED = new Set(['fail', 'abort']);
// Names the result of a file whose process ended before listing its tests.
const WHOLE_FILE = '(whole file)';
// Names what a process did wrong once each of its tests had a result.
const END_OF_PROCESS = '(end of the process)';
const OF_A_PROCESS = [WHOLE_FILE, END_OF_PROCESS];

/**
 * Reads the ledger, which groups its files by folder.
 * @returns {{wine: string, causes: Record<string, object>, tests: Record<string, Record<string, string>>}}
 *   tests maps a file below windows/tests/ to its listed tests and their cause.
 */
function read() {
	const { tests: folders, ...ledger } = JSON.parse(fs.readFileSync(LEDGER_FILE, 'utf8'));
	const tests = {};
	for (const [folder, files] of Object.entries(folders))
		for (const [file, listed] of Object.entries(files)) tests[`${folder}/${file}`] = listed;
	return { ...ledger, tests };
}

/** A cause excuses what Wine cannot do, never what the test leaves to the next one. */
const excuses = (cause, { detail }) => Boolean(cause) && !(detail || '').includes(RESIDUE);

/**
 * Compares results with the ledger.
 * @param {{file: string, test: string, status: string}[]} tests Run results.
 * @param {object} ledger Ledger content.
 * @param {string} version The running Wine, as `wine --version` prints it.
 * @returns {{unlisted: object[], listed: object[], stale: object[]}}
 */
function judge(tests, ledger, version) {
	const causeOf = (test) => ledger.tests[test.file]?.[test.test];
	const unlisted = [];
	const listed = [];
	const stale = [];
	for (const test of tests) {
		const cause = causeOf(test);
		if (RED.has(test.status)) {
			if (excuses(cause, test)) listed.push({ ...test, cause });
			else unlisted.push(test);
		} else if (cause && test.status === 'pass' && !ledger.causes[cause].unstable)
			stale.push({ ...test, cause });
	}
	// A listed test its file no longer registers was renamed or removed.
	const ran = new Map();
	for (const test of tests) {
		if (!ran.has(test.file)) ran.set(test.file, new Set());
		ran.get(test.file).add(test.test);
	}
	for (const [file, seen] of ran) {
		// A file that crashed before listing its tests says nothing about them.
		if (seen.has(WHOLE_FILE)) continue;
		for (const [test, cause] of Object.entries(ledger.tests[file] || {}))
			if (!seen.has(test)) stale.push({ file, test, status: 'missing', detail: '', cause });
	}
	return { unlisted, listed, stale: version.startsWith(ledger.wine) ? stale : [] };
}

/** The identity of one result in a verdict. */
function identity(test) {
	return `${test.file} - ${test.test}`;
}

/**
 * Whether a second run says that a suspect of the first one is none: it ran the
 * test and did not find it so again. A run that did not load, that its budget cut
 * short or that never reached the test proves nothing.
 * @param {object|null} again Report of the second run.
 * @param {'unlisted'|'stale'} kind What the test is suspected of.
 * @param {{file: string, test: string}} test The suspect.
 * @returns {boolean}
 */
function isCleared(again, kind, test) {
	if (again === null || again.notRun.includes(test.file)) return false;
	if (again[kind].some((other) => identity(other) === identity(test))) return false;
	const settled = again.tests.filter(({ file, status }) => file === test.file && status !== 'skip');
	// Another process has no test of that name: the tests of the file answer for it.
	return settled.some((other) => OF_A_PROCESS.includes(test.test) || other.test === test.test);
}

/**
 * Splits a red report into what the change introduced and what it did not:
 * each red is re-run, then looked up on the base of the change. A stale ledger
 * entry blocks once a second run passes too, since only this checkout holds
 * the ledger to correct.
 * @param {object} report Report of run-ahk-wine-suite.cjs.
 * @param {object} runs How to run test files again; no file means the load check.
 * @param {(files: string[]) => object|null} runs.retry On the change.
 * @param {(files: string[]) => object|null} runs.baseline On the base; null when
 *   it cannot say, which leaves every red blocking.
 * @returns {{environment: object[], passedAlone: string[], preExisting: string[], blocking: string[]}}
 */
function classifyRed(report, { retry, baseline }) {
	const verdict = { environment: [], passedAlone: [], preExisting: [], blocking: [] };
	if (report.loadFailures.length > 0) {
		const base = baseline([]);
		for (const { file } of report.loadFailures)
			(base?.loadFailures.some((failure) => failure.file === file)
				? verdict.preExisting
				: verdict.blocking
			).push(`${file} does not load or start`);
		return verdict;
	}
	const filesOf = (tests) => [...new Set(tests.map((test) => test.file))];
	const suspects = [...report.unlisted, ...report.stale];
	const again = retry(filesOf(suspects));
	const red = report.unlisted.filter((test) => !isCleared(again, 'unlisted', test));
	const stale = report.stale.filter((test) => !isCleared(again, 'stale', test));
	verdict.passedAlone = suspects
		.filter((test) => !red.includes(test) && !stale.includes(test))
		.map(identity);
	verdict.blocking = stale.map((test) => `${identity(test)} (passes, remove it from the ledger)`);
	if (red.length === 0) return verdict;
	const base = baseline(filesOf(red));
	const redOnBase = new Set((base?.unlisted || []).map(identity));
	for (const test of red.map(identity))
		(redOnBase.has(test) ? verdict.preExisting : verdict.blocking).push(test);
	return verdict;
}

/**
 * Prints a run's verdict.
 * @returns {number} Exit status.
 */
function print(tests, notRun, { unlisted, listed, stale }, seconds) {
	const passed = tests.filter((test) => test.status === 'pass').length;
	const skipped = tests.filter((test) => test.status === 'skip').length;
	for (const test of unlisted)
		console.error(`  not ok ${test.file} - ${test.test}\n      ${test.detail}`);
	for (const test of stale)
		console.error(
			`  ${test.status === 'missing' ? 'is gone' : 'passes'} but is listed (${test.cause}): ${test.file} - ${test.test}`
		);
	if (stale.length > 0)
		console.error(`  Remove these entries from ${LEDGER_NAME}: it only shrinks.`);
	if (notRun.length > 0)
		console.log(
			`  The time budget left ${notRun.length} file(s) to the Windows CI: ${notRun.join(', ')}`
		);
	console.log(
		`  Under Wine: ${passed} passed, ${unlisted.length} failed, ${listed.length} listed as impossible under Wine, ${stale.length} stale entries, ${skipped} not executed, in ${seconds.toFixed(0)} s.`
	);
	return unlisted.length + stale.length > 0 ? 1 : 0;
}

module.exports = { RESIDUE, WHOLE_FILE, END_OF_PROCESS, read, judge, classifyRed, print };
