// tools/lib/ios-openings.cjs

/**
 * ==============================================================================
 * MODULE: Openings Of The iOS Keyboard
 * DESCRIPTION:
 * Reads in the log of the app and of its keyboard what became of each opening:
 * when a field asked for a keyboard, when ours was started, ready and shown.
 *
 * ROOT CAUSES:
 * 1. « Our keyboard did not appear » has several causes that look the same on the
 *    screen, where iOS shows its own: it never asked for ours, ours ended, or ours
 *    was ready too late. In run 52765549495 it was the last one, 16 times: none ready
 *    within 2.8 s of the touch was lost, and most of those ready after 3.1 s were.
 * ==============================================================================
 */

'use strict';

const LINE = /^(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d+) \S+ +\w+\[(\d+)[^\]]*\] \[[^\]]*\] (.*)$/;
/** What each step says in the log: KeyboardWatch.swift for the app, KeyboardViewController.swift for the keyboard. */
const STEPS = Object.freeze({
	touched: /^a field waits for a keyboard$/,
	asked: /^memory at start: /,
	ready: /^opening (?:first|again) over /,
	shown: /^shown on /
});
/** What the keyboard reads once it is drawn, which made it later when it came before. */
const LATER = /^(?:\d+ emojis of \d+ read|read after the drawing) in /;
const SECOND = 1000;

/**
 * Reads the openings of a log.
 * @param {string} log Lines of « log show --style compact », in order.
 * @returns {Array<{at: string, pid?: string, touched?: number, asked?: number, ready?: number, shown?: number}>} Each
 *   opening: when it began as the log writes it, the process of our keyboard, and the time of each step it reached.
 */
function openingsOf(log) {
	const openings = [];
	for (const line of log.split('\n')) {
		const [, at, pid, said] = LINE.exec(line) ?? [];
		const step = said && Object.keys(STEPS).find((name) => STEPS[name].test(said));
		if (!step) continue;
		const last = openings.at(-1);
		// A keyboard kept by iOS is shown again without being made: only the field then begins an opening.
		const begins =
			step === 'touched' || !last || (step === 'asked' && (last.asked ?? last.shown) !== undefined);
		const opening = begins ? { at } : last;
		if (begins) openings.push(opening);
		opening[step] ??= Date.parse(`${at.replace(' ', 'T')}Z`);
		if (step !== 'touched') opening.pid = pid;
	}
	return openings;
}

/**
 * Says what became of an opening.
 * @param {object} opening One of openingsOf().
 * @returns {string} One line, in seconds from the touch, or from the start of our keyboard when no field was seen.
 */
function verdictOf(opening) {
	const from = opening.touched ?? opening.asked ?? opening.shown;
	const after = (step) => `${step} after ${((opening[step] - from) / SECOND).toFixed(1)} s`;
	const reached = ['asked', 'ready', 'shown'].filter((step) => opening[step] !== undefined);
	const end =
		opening.shown !== undefined
			? 'it came'
			: opening.ready !== undefined
				? 'never shown: iOS had given up waiting'
				: opening.asked !== undefined
					? 'never ready: it ended, or still works'
					: 'iOS never asked for ours';
	return [`opening at ${opening.at}`, ...reached.map(after), end].join(', ');
}

/**
 * Finds what was read before the keys were drawn though they do without it.
 * @param {string} log As openingsOf() takes it.
 * @returns {string[]} Those lines, without the date.
 */
function earlyOf(log) {
	const early = [];
	/** What each process of the keyboard read since it began an opening, until it is drawn. */
	const reading = new Map();
	for (const line of log.split('\n')) {
		const [, , pid, said] = LINE.exec(line) ?? [];
		if (!said) continue;
		if (STEPS.asked.test(said)) reading.set(pid, []);
		else if (LATER.test(said)) reading.get(pid)?.push(said);
		else if (STEPS.ready.test(said)) {
			early.push(...(reading.get(pid) ?? []));
			reading.delete(pid);
		}
	}
	return early;
}

/** The openings our keyboard was not shown for. */
const lostOf = (openings) => openings.filter(({ shown }) => shown === undefined);

module.exports = Object.freeze({ STEPS, earlyOf, lostOf, openingsOf, verdictOf });
