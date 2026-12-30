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
 * 2. A median and the slowest, never a mean: one opening on a busy Mac would hide
 *    the others.
 * ==============================================================================
 */

'use strict';

/** What is behind the keys, as Opening.swift names it. */
const GROUNDS = ['color', 'picture'];

const OPENING = /opening (first|again) over (\w+): (\d+) ms/;
const PACE = /pace of (\w+): ([\d.]+) ms, at most ([\d.]+) ms, (\d+) times/;
const MEMORY = /memory (.+): (\d+) KB, at most (\d+) KB/;
/** The moment that says what an open keyboard keeps, as KeyboardViewController.swift names it. */
const AT_REST = 'two seconds later';
const KILOBYTES = 1024;

const middle = (numbers) =>
	numbers.toSorted((one, other) => one - other)[Math.floor(numbers.length / 2)];
const megabytes = (kilobytes) => Number((kilobytes / KILOBYTES).toFixed(1));

/**
 * Reads the figures of a log.
 * @param {string} log What the keyboard wrote, in order.
 * @returns {Record<string, object>} For each ground: the openings, the times of a key and of a drawing in
 *   milliseconds, and the memory at rest and at most in megabytes.
 * @throws When the log lacks one of them.
 */
function figuresOf(log) {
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
	return Object.fromEntries(
		GROUNDS.map((name) => {
			const all = seen[name];
			const missing = Object.keys(all).filter((kind) => all[kind].length === 0);
			if (missing.length > 0)
				throw new Error(`no figure over a ${name} for: ${missing.join(', ')}`);
			const opened = (times) => ({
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
					first: opened(all.first),
					again: opened(all.again),
					key: paced(all.key),
					drawing: paced(all.drawing),
					memory: { rest: megabytes(middle(all.rest)), most: megabytes(Math.max(...all.most)) }
				}
			];
		})
	);
}

/**
 * Writes the figures as a table that a run summary shows.
 * @param {Record<string, object>} figures What figuresOf() gave.
 * @returns {string} Markdown.
 */
function tableOf(figures) {
	const said = ({ median, slowest, times }) => `${median} ms, at most ${slowest} ms (${times})`;
	const rows = [
		['First opening, from the start of the process', ({ first }) => said(first)],
		['Later openings', ({ again }) => said(again)],
		['Key to letter and offers', ({ key }) => said(key)],
		['Drawing', ({ drawing }) => said(drawing)],
		['Memory, open and at rest', ({ memory }) => `${memory.rest} MB`],
		['Memory, at most', ({ memory }) => `${memory.most} MB`]
	];
	return [
		'## iOS keyboard, release build on a simulator',
		'',
		`| Median | ${GROUNDS.map((ground) => `Over a ${ground}`).join(' | ')} |`,
		`| --- |${GROUNDS.map(() => ' --- |').join('')}`,
		...rows.map(
			([name, of]) => `| ${name} | ${GROUNDS.map((ground) => of(figures[ground])).join(' | ')} |`
		),
		'',
		'A simulator runs on the Mac: these compare two versions, and say nothing of a phone.',
		''
	].join('\n');
}

module.exports = { figuresOf, tableOf };
