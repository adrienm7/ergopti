// tools/dev/ahk/ahk-reload-desktop.cjs

/**
 * ==============================================================================
 * MODULE: The Desktop Of A Reload That Never Ended
 * DESCRIPTION:
 * What the Wine desktop holds when a reload misses its deadline: every window, and
 * the calls each thread of our programs is in. The driver's log stops where the
 * driver stops, so it never says what the driver waits for.
 *
 * FEATURES & RATIONALE:
 * 1. Wine's own debugger, which is wherever Wine is: a runner of the CI has no gdb and
 *    refuses one, and a list of windows is read in the CI log, a picture is not.
 * 2. It never hides the failure it explains: a debugger that fails says so in a line.
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');

const DEBUGGER = 'winedbg';
const DEBUGGER_TIMEOUT_MS = 60_000;
// A driver, its successor and the typist hold about ten threads each.
const DEBUGGER_BUFFER_BYTES = 32 * 1024 * 1024;
const THREAD = /^Backtracing for thread /;
const WINE_PROGRAM = /in process [0-9a-f]+ \(C:\\windows\\/i;

/**
 * Asks Wine's debugger one question.
 * @param {string} command
 * @returns {string} Its answer, or the line that says why there is none.
 */
function ask(command) {
	const run = spawnSync(DEBUGGER, ['--command', command], {
		encoding: 'utf8',
		timeout: DEBUGGER_TIMEOUT_MS,
		maxBuffer: DEBUGGER_BUFFER_BYTES
	});
	if (run.error) return `${DEBUGGER} could not answer « ${command} »: ${run.error.message}`;
	if (run.status !== 0) return `${DEBUGGER} ended with ${run.status} on « ${command} ».`;
	return run.stdout.replace(/\r/g, '').trim();
}

/**
 * Keeps the threads of our programs: Wine's own services fill hundreds of lines.
 * @param {string} answer What the debugger says of every thread.
 * @returns {string}
 */
function ourThreads(answer) {
	const threads = answer.split(/^(?=Backtracing for thread )/m).filter((part) => THREAD.test(part));
	if (threads.length === 0) return answer;
	const ours = threads.filter((thread) => !WINE_PROGRAM.test(thread.split('\n', 1)[0]));
	return ours.length > 0 ? ours.join('').trim() : 'No program of ours is running.';
}

/**
 * Describes the desktop the reload was left on.
 * @returns {string}
 */
function describeDesktop() {
	return [
		'The windows of the desktop:',
		ask('info wnd'),
		'What each thread of our programs is in:',
		ourThreads(ask('bt all'))
	].join('\n');
}

module.exports = { describeDesktop };
