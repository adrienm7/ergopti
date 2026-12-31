// tools/lib/ios-figures.cjs

/**
 * ==============================================================================
 * MODULE: iOS Keyboard Figures
 * DESCRIPTION:
 * Reads what the keyboard wrote in its log while it was opened and typed with
 * (Opening.swift, Pace.swift, Memory.swift), and gives one line of figures for
 * each thing behind the keys: a color, and a picture.
 *
 * FEATURES & RATIONALE:
 * 1. A figure that is missing is an error: a log that changed its words would
 *    otherwise pass for a keyboard that is fast.
 * 2. The openings and the memory come from openings without the UI tests: those load
 *    the accessibility of iOS into the keyboard, and it held 25 to 45 MB more.
 * 3. A median and the slowest, never a mean: one opening on a busy Mac would hide
 *    the others.
 * ==============================================================================
 */

'use strict';

/** What is behind the keys, as Opening.swift names it. */
const GROUNDS = ['color', 'picture'];

const OPENING = /opening (first|again) over (\w+): (\d+) ms/;
const PACE = /pace of (\w+): ([\d.]+) ms, at most ([\d.]+) ms, (\d+) times/;
const MEMORY = /memory (.+): (\d+) KB, at most (\d+) KB/;
/** The time the keyboard takes to build itself, said as it comes (KeyboardViewController.swift). */
const BUILT = /built in (\d+) ms/g;
/** The moment that says what an open keyboard keeps, as KeyboardViewController.swift names it. */
const AT_REST = 'two seconds later';
const KILOBYTES = 1024;

const middle = (numbers) =>
	numbers.toSorted((one, other) => one - other)[Math.floor(numbers.length / 2)];
const megabytes = (kilobytes) => Number((kilobytes / KILOBYTES).toFixed(1));

/**
 * Reads what a log says over each ground.
 * @param {string} log What the keyboard wrote, in order.
 * @returns {Record<string, Record<string, Array>>} For each ground, every number of each kind.
 */
function readLog(log) {
	const seen = Object.fromEntries(
		GROUNDS.map((ground) => [
			ground,
			{ first: [], again: [], key: [], drawing: [], rest: [], most: [] }
		])
	);
	// A keyboard says its memory before it is drawn: those lines wait for the opening that names the ground.
	let ground = null;
	let waiting = [];
	const remember = ([, moment, now, most]) => {
		if (moment === AT_REST) seen[ground].rest.push(Number(now));
		seen[ground].most.push(Number(most));
	};
	for (const line of log.split('\n')) {
		const opening = OPENING.exec(line);
		const pace = PACE.exec(line);
		const memory = MEMORY.exec(line);
		if (opening) {
			ground = opening[2];
			if (!seen[ground]) throw new Error(`the log names an unknown ground: ${ground}`);
			seen[ground][opening[1]].push(Number(opening[3]));
			waiting.forEach(remember);
			waiting = [];
		} else if (memory?.[1] === 'at start') {
			ground = null;
			waiting = [memory];
		} else if (memory && ground) remember(memory);
		else if (memory) waiting.push(memory);
		else if (pace && ground && seen[ground][pace[1]])
			seen[ground][pace[1]].push(pace.slice(2).map(Number));
	}
	return seen;
}

/**
 * Gives how long the keyboard took to build itself, at each opening.
 * @param {string} log What the keyboard wrote.
 * @returns {{median: number, slowest: number, times: number}} In milliseconds.
 * @throws When the log says none.
 */
function builtIn(log) {
	const times = [...log.matchAll(BUILT)].map(([, time]) => Number(time));
	if (times.length === 0) throw new Error('the log says no « built in »');
	return { median: middle(times), slowest: Math.max(...times), times: times.length };
}

/**
 * Gives the figures of two logs.
 * @param {string} opened The log of a keyboard that was only opened, without the UI tests.
 * @param {string|null} typed The log of a keyboard that a UI test typed with, null when that test failed: what it said
 *   before is then no measure of the typing.
 * @param {string} mac The Mac that gave them, « Intel » or « Apple silicon »: they do not compare with another's.
 * @returns {{mac: string, grounds: Record<string, object>}} That Mac, then for each ground: the openings, the times of
 *   a key and of a drawing in milliseconds (null when nothing was typed), and the memory at rest, after the last
 *   opening and at most in megabytes.
 * @throws When the logs lack one of them.
 */
function figuresOf(opened, typed, mac) {
	if (!mac) throw new Error('the figures name no Mac');
	const [alone, tested] = [readLog(opened), typed === null ? null : readLog(typed)];
	const grounds = Object.fromEntries(
		GROUNDS.map((name) => {
			const { key, drawing, ...openings } = alone[name];
			const all = tested
				? { ...openings, key: tested[name].key, drawing: tested[name].drawing }
				: openings;
			const missing = Object.keys(all).filter((kind) => all[kind].length === 0);
			if (missing.length > 0)
				throw new Error(`no figure over a ${name} for: ${missing.join(', ')}`);
			const inAll = (times) => ({
				median: middle(times),
				slowest: Math.max(...times),
				times: times.length
			});
			const paced = (parts) => ({
				median: middle(parts.map(([median]) => median)),
				slowest: Math.max(...parts.map(([, slowest]) => slowest)),
				times: parts.reduce((sum, [, , times]) => sum + times, 0)
			});
			return [
				name,
				{
					first: inAll(all.first),
					again: inAll(all.again),
					key: tested && paced(all.key),
					drawing: tested && paced(all.drawing),
					memory: {
						rest: megabytes(middle(all.rest)),
						last: megabytes(all.rest.at(-1)),
						most: megabytes(Math.max(...all.most))
					}
				}
			];
		})
	);
	return { mac, grounds };
}

/**
 * Writes the figures as a table that a run summary shows.
 * @param {Record<string, object>} figures What figuresOf() gave.
 * @returns {string} Markdown.
 */
function tableOf({ mac, grounds }) {
	const said = (figure) =>
		figure ? `${figure.median} ms, at most ${figure.slowest} ms (${figure.times})` : 'not measured';
	const rows = [
		['First opening, from the start of the process', ({ first }) => said(first)],
		['Later openings', ({ again }) => said(again)],
		['Key to letter and offers', ({ key }) => said(key)],
		['Drawing', ({ drawing }) => said(drawing)],
		['Memory, open and at rest', ({ memory }) => `${memory.rest} MB`],
		['Memory, at rest after the last opening', ({ memory }) => `${memory.last} MB`],
		['Memory, at most', ({ memory }) => `${memory.most} MB`]
	];
	return [
		`## iOS keyboard, release build on a simulator, ${mac} Mac`,
		'',
		`| Median | ${GROUNDS.map((ground) => `Over a ${ground}`).join(' | ')} |`,
		`| --- |${GROUNDS.map(() => ' --- |').join('')}`,
		...rows.map(
			([name, of]) => `| ${name} | ${GROUNDS.map((ground) => of(grounds[ground])).join(' | ')} |`
		),
		'',
		'These compare two versions on the same kind of Mac, and say nothing of a phone.',
		''
	].join('\n');
}

module.exports = { builtIn, figuresOf, tableOf };
