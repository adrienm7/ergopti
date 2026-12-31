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
 *    No time from the touch tells them apart: in run 52839646389 one ready after 3.4 s came
 *    and one ready after 1.7 s was lost. iOS had begun the first of a process 3.5 to 14.6 s
 *    after the touch, before anything of ours runs. What fits every run read so far is a
 *    limit of about 6 s in the application (« Keyboard queue task timeout detected »), which
 *    one that is busy meanwhile also misses with a keyboard that was ready in time.
 * 2. A keyboard that was hidden comes back to a field that never stopped being edited:
 *    no field asks again. In run 52839650263 iOS said that one came and none was on the
 *    screen, and the count said that nothing was lost.
 * 3. A screen that turns has iOS say that the keyboard left and came, while ours never
 *    goes: run 52869361115 counted four of them as lost. Ours says when it is hidden.
 * ==============================================================================
 */

'use strict';

const LINE = /^(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d+) \S+ +\w+\[(\d+)[^\]]*\] \[[^\]]*\] (.*)$/;
/** What each step says in the log: KeyboardWatch.swift for the app, KeyboardViewController.swift for the keyboard. */
const STEPS = Object.freeze({
	touched: /^a field waits for a keyboard$/,
	left: /^the keyboard left$/,
	came: /^a keyboard came, /,
	asked: /^memory at start: /,
	ready: /^opening (?:first|again) over /,
	called: /^memory called: /,
	shown: /^shown on /,
	hidden: /^memory hidden: /
});
/** Those the application says, which has a process of its own. */
const OF_THE_APP = new Set(['touched', 'came']);
/** What tells that ours is no more on the screen: it is hidden, or another field asks for a keyboard. */
const AWAY = new Set(['hidden', 'touched']);
/** What the keyboard reads once it is drawn, which made it later when it came before. */
const LATER = /^(?:\d+ emojis of \d+ read|read after the drawing) in /;
const SECOND = 1000;

/** The steps of a log, in order: which one, when, and the process that said it. */
function stepsOf(log) {
	return log.split('\n').flatMap((line) => {
		const [, at, pid, said] = LINE.exec(line) ?? [];
		const step = said && Object.keys(STEPS).find((name) => STEPS[name].test(said));
		return step ? [{ at, pid, step }] : [];
	});
}

/** The same without the hiding of ours, each with whether ours was on the screen then, as it says itself. */
function ourSteps(log) {
	let isOurs = false;
	return stepsOf(log)
		.map((said) => {
			isOurs = said.step === 'shown' || (isOurs && !AWAY.has(said.step));
			return { ...said, isOurs };
		})
		.filter(({ step }) => step !== 'hidden');
}

/** Whether a step begins an opening: a keyboard kept by iOS is shown again without being made, and only the field does. */
function isFirst(step, last) {
	if (step === 'touched') return true;
	if (step === 'came') return false;
	return !last || (step === 'asked' && (last.asked ?? last.shown) !== undefined);
}

/**
 * Reads the openings of a log.
 * @param {string} log Lines of « log show --style compact », in order.
 * @returns {Array<{at: string, pid?: string, touched?: number, came?: number, asked?: number, ready?: number, called?: number, shown?: number, stayed?: boolean}>} Each
 *   opening: when it began as the log writes it, the process of our keyboard, the time of each step it reached, and
 *   whether ours was on the screen all along.
 */
function openingsOf(log) {
	const openings = [];
	/** Whether the last keyboard was hidden: whatever comes next is another opening. */
	let isHidden = false;
	for (const { at, pid, step, isOurs } of ourSteps(log)) {
		if (step === 'left') {
			isHidden = true;
			continue;
		}
		const last = openings.at(-1);
		const begins = isHidden || isFirst(step, last);
		// iOS also says how high the keyboard is each time it changes, and before ours has its own height.
		if (step === 'came' && !begins) continue;
		const opening = begins ? { at } : last;
		if (begins) openings.push(opening);
		// Only a keyboard that begins an opening gets here.
		if (step === 'came') opening.stayed = isOurs;
		isHidden = false;
		opening[step] ??= Date.parse(`${at.replace(' ', 'T')}Z`);
		if (!OF_THE_APP.has(step)) opening.pid = pid;
	}
	return openings;
}

/** What became of an opening, by the last step it reached. */
const ENDS = [
	['shown', 'it came'],
	['called', 'called by iOS, never shown: it stopped in what it does before it appears'],
	['ready', 'never shown: iOS kept its own keyboard'],
	['asked', 'never ready: it ended, or still works'],
	['came', 'hidden before, not shown again though iOS said that a keyboard came']
];

/** When an opening began, in milliseconds. */
const beganAt = ({ touched, came, asked, called, shown }) =>
	touched ?? came ?? asked ?? called ?? shown;

/**
 * Says what became of an opening.
 * @param {object} opening One of openingsOf().
 * @returns {string} One line, in seconds from the touch, or from the start of our keyboard when no field was seen.
 */
function verdictOf(opening) {
	const from = beganAt(opening);
	const after = (step) => `${step} after ${((opening[step] - from) / SECOND).toFixed(1)} s`;
	const reached = ['asked', 'ready', 'shown'].filter((step) => opening[step] !== undefined);
	if (opening.stayed && opening.shown === undefined)
		return `opening at ${opening.at}, ours was there all along: the screen turned`;
	const [, end] = ENDS.find(([step]) => opening[step] !== undefined) ?? [
		null,
		'iOS never asked for ours'
	];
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
const lostOf = (openings) => openings.filter(({ shown, stayed }) => shown === undefined && !stayed);

module.exports = Object.freeze({ STEPS, beganAt, earlyOf, lostOf, openingsOf, verdictOf });
