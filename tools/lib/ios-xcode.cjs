// tools/lib/ios-xcode.cjs

/**
 * ==============================================================================
 * MODULE: What Xcode Says When It Fails
 * DESCRIPTION:
 * Reads what xcodebuild wrote: why it failed, and whether any test had begun.
 *
 * ROOT CAUSES:
 * 1. On a loaded Mac the runner of the tests can end before the first one: it waited
 *    too long for the accessibility of iOS, or iOS killed it while it started (run
 *    52884016559). No test has said anything then, and it may be started once more.
 * 2. The reason of that end is on the error output alone, which the job never showed.
 * ==============================================================================
 */

'use strict';

/** What Xcode says when its runner ended before the first test. */
const NOT_BEGUN = ['failed to initialize for UI testing', 'operation never finished bootstrapping'];
const TEST = 'Test Case ';
/** How many steps named as failed are told: they come after the errors that made them fail. */
const MOST = 60;

/** Whether a run ended before any test began. A test that began has its verdict, and is never run again. */
const hasNotBegun = (log) => NOT_BEGUN.some((said) => log.includes(said)) && !log.includes(TEST);

/**
 * Says why a command of Xcode failed.
 * @param {{stdout?: string, stderr?: string}} ended What it wrote.
 * @param {number} [most] How many lines are given besides the errors.
 * @returns {string} Every error, then what failed because of them; the last lines when it names neither.
 */
function faultsOf({ stdout = '', stderr = '' }, most = MOST) {
	const lines = [...new Set(`${stdout}\n${stderr}`.split('\n').filter((line) => line.trim()))];
	const isError = (line) => line.includes('error:') || line.includes('encountered an error');
	const errors = lines.filter(isError);
	const failures = lines.filter((line) => !isError(line) && line.includes('failed'));
	const told = [...errors, ...failures.slice(0, most)];
	return (told.length > 0 ? told : lines.slice(-most)).join('\n');
}

module.exports = Object.freeze({ faultsOf, hasNotBegun });
