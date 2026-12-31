// tools/test/lib/wine-batch-results.cjs

/**
 * ==============================================================================
 * MODULE: Results of a Wine Batch
 * DESCRIPTION:
 * Reads what one AutoHotkey process of the Windows suite did: the result of each
 * test, the files it did not finish, and the tests of a file that never started
 * because another one ended the process.
 * ==============================================================================
 */

'use strict';

const ledger = require('./ahk-wine-ledger.cjs');
const { NOT_EXECUTED_MARKER } = require('../validate-ahk-suite-manifest.cjs');
const { windowsTestName } = require('../../lib/drivers/driver-tests.cjs');

const E2E_RUNNER = 'e2e/run_e2e.ahk';
// The slowest passing test, a real encrypted file exchange, took 160 s on a loaded
// host; a test silent for longer than this waits for something that never comes.
const STALL_MS = 200000;
// How much of a crashed process's last output a report quotes.
const OUTPUT_TAIL = 400;
const isFailed = ({ status }) => status === 'fail';

/**
 * The plan a runner wrote, once it is whole. It is written in one go before the first
 * test, each line ended, but a look at a run under way, or at one that was stopped, can
 * fall in the middle of a line.
 * @param {string} text What the plan's file holds.
 * @returns {string} The text, or nothing while its last line has no end.
 */
const wholePlan = (text) => (text.endsWith('\n') ? text : '');

/**
 * Joins a run's plan (file and name of each ordinal) and its TAP results.
 * @param {string} plan --dump-plan text.
 * @param {string} tap TAP text.
 * @returns {{file: string, test: string, status: string, detail: string, ms: number|null}[]}
 *   status is pass, fail, skip, or unfinished for a test without a result.
 */
function joinResults(plan, tap) {
	const tests = plan
		.replace(/^\uFEFF/, '')
		.split(/\r?\n/)
		.filter(Boolean)
		.map((line) => {
			const [, file, ...name] = line.split('\t');
			return {
				file: windowsTestName(file),
				test: name.join('\t'),
				status: 'unfinished',
				detail: '',
				ms: null
			};
		});
	for (const line of tap.split(/\r?\n/)) {
		const result = /^(ok|not ok) (\d+) - (.*)$/.exec(line);
		const entry = result && tests[Number(result[2]) - 1];
		// A failure message may quote the results of another run: the name tells them apart.
		if (entry && result[3].startsWith(entry.test)) {
			entry.detail = result[3].slice(entry.test.length).trim();
			if (result[1] === 'not ok') entry.status = 'fail';
			else entry.status = result[3].includes(NOT_EXECUTED_MARKER) ? 'skip' : 'pass';
			continue;
		}
		const duration = /^# duration_ms (\d+) ([\d.]+)$/.exec(line);
		if (duration && tests[Number(duration[1]) - 1])
			tests[Number(duration[1]) - 1].ms = Number(duration[2]);
	}
	return tests;
}

/**
 * What a process did wrong after its last test: each test has its result, and the
 * exit status says a failure none of them reports, or nothing because it hung.
 * @param {object[]} tests Its results, all settled.
 * @param {{status: number|null, stopped: string|null}} result How it ended.
 * @param {string} reason Its end, in words.
 * @returns {object[]} One red for the file of the last test, or nothing.
 */
function endOfProcess(tests, { status, stopped }, reason) {
	const isExplained =
		stopped === 'budget' ||
		(stopped === null && (status === 0 || (status === 1 && tests.some(isFailed))));
	if (isExplained) return [];
	const { file } = tests.at(-1);
	return [{ file, test: ledger.END_OF_PROCESS, status: 'abort', detail: reason, ms: null }];
}

/**
 * Separates what a batch settled from what it left open.
 * @param {string[]} batch Its files.
 * @param {{tests: object[], status: number|null, stopped: string|null, output: string}} result
 * @returns {{complete: object[], lost: string[], culprit: string|null, reason: string}}
 *   The results of the files that finished, with what went wrong after the last
 *   of them, the files that did not finish, and the one whose test ended the
 *   process.
 */
function sortBatch(batch, result) {
	const reason = result.stopped
		? `no progress for ${STALL_MS / 1000} s`
		: `AutoHotkey exited ${result.status} before the end: ${result.output.trim().slice(-OUTPUT_TAIL)}`;
	const key = (file) => file.toLowerCase();
	const open = result.tests
		.filter((test) => test.status === 'unfinished')
		.map((test) => key(test.file));
	// A process that wrote no plan ran nothing. The runner also exits 1 without a
	// plan entry when no listed file registers a test, and says so in its TAP.
	const lost =
		result.tests.length === 0
			? result.empty
				? []
				: batch
			: batch.filter((file) => open.includes(key(file)));
	const lostKeys = new Set(lost.map(key));
	const complete = result.tests.filter((test) => !lostKeys.has(key(test.file)));
	const isSettled = lost.length === 0 && complete.length > 0;
	return {
		complete: isSettled ? [...complete, ...endOfProcess(complete, result, reason)] : complete,
		lost,
		culprit: lost.find((file) => key(file) === open[0]) || lost[0] || null,
		reason
	};
}

/**
 * Separates the results of a file that did not finish even alone from the tests
 * it never reached: which ones those are depends on the order, so they run again
 * without the test that ended the process.
 * @param {string} file Test file.
 * @param {object[]} tests What its run recorded.
 * @param {string} reason Why the run ended.
 * @returns {{results: object[], unreached: object[]}} The first test without a
 *   result is the culprit, and the only one the abort is told of.
 */
function abortedFile(file, tests, reason) {
	if (tests.length === 0)
		return {
			results: [{ file, test: ledger.WHOLE_FILE, status: 'abort', detail: reason, ms: null }],
			unreached: []
		};
	const [culprit, ...unreached] = tests.filter((test) => test.status === 'unfinished');
	const settled = [
		...tests.filter((test) => test.status !== 'unfinished'),
		{ ...culprit, status: 'abort', detail: reason }
	];
	if (file !== E2E_RUNNER) return { results: settled, unreached };
	// The end-to-end runner takes no --list, so its later tests cannot run apart.
	const detail = `never started: « ${culprit.test} » ended the process`;
	return {
		results: [...settled, ...unreached.map((test) => ({ ...test, status: 'abort', detail }))],
		unreached: []
	};
}

module.exports = { E2E_RUNNER, STALL_MS, abortedFile, joinResults, sortBatch, wholePlan };
