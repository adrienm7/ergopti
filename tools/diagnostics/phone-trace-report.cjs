#!/usr/bin/env node
// tools/diagnostics/phone-trace-report.cjs

/**
 * ==============================================================================
 * MODULE: Report on the Logs of a Phone Keyboard
 * DESCRIPTION:
 * Tells, from a file that « Envoyer les logs » made: how long each step took and
 * its slowest cases, how many mistakes, which key was hit for which, how far
 * from its key each finger falls, which corrections were kept or refused, and
 * which words no dictionary knows.
 *
 * FEATURES & RATIONALE:
 * 1. Such a file holds what somebody typed: the report goes to the terminal
 *    alone, and « --no-words » leaves every word out of it. « --html » writes a
 *    page to read in a browser, never inside this public repository.
 *
 * USAGE: node phone-trace-report.cjs FILE [--languages=fr,en] [--top=15] [--no-words]
 *        [--json | --html=PAGE.html]
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { parseArgs } = require('node:util');
const repoPaths = require('../lib/repo-paths.cjs');
const { pageOf } = require('../lib/phone-trace-page.cjs');
const { centerOf, readLines, replay, signOf, signsOf } = require('../lib/phone-trace.cjs');

const DEFAULT_LANGUAGES = 'fr,en';
const DEFAULT_TOP = 15;
/** The shares of the percentiles, the median first. */
const SHARES = [0.5, 0.95, 0.99];
const US = 1000;
/** With fewer touches than this, the place where a finger falls says nothing of a key. */
const OFFSET_LEAST = 5;
const DAY_LENGTH = '2026-12-31'.length;

/** The median, the high percentiles and the worst of a list, each the nearest value. */
function spread(values) {
	const sorted = values.toSorted((a, b) => a - b);
	const at = (share) => sorted[Math.max(0, Math.ceil(share * sorted.length) - 1)];
	const [p50, p95, p99] = SHARES.map(at);
	return { count: sorted.length, p50, p95, p99, worst: sorted.at(-1) };
}

/** Groups rows by what `key` says of each, in the order they come; a row without one is left out. */
function groupBy(rows, key) {
	const groups = new Map();
	for (const row of rows) {
		const name = key(row);
		if (name === undefined) continue;
		if (!groups.has(name)) groups.set(name, []);
		groups.get(name).push(row);
	}
	return groups;
}

/** How often each name comes, the most frequent first. */
function tally(names) {
	return [...groupBy(names, (name) => name)]
		.map(([name, all]) => ({ name, count: all.length }))
		.toSorted((a, b) => b.count - a.count || (a.name < b.name ? -1 : 1));
}

/** The times that a touch gives, in milliseconds. */
const TIMES = {
	late: ({ late }) => late,
	text: ({ us }) => us && us[0] / US,
	words: ({ us }) => us && us[1] / US,
	held: ({ up }) => up
};

function timesOf(touches) {
	const days = groupBy(touches, ({ at }) => at.slice(0, DAY_LENGTH));
	return [...days].flatMap(([day, all]) =>
		Object.entries(TIMES).flatMap(([name, read]) => {
			const values = all.map(read).filter((value) => value !== undefined);
			return values.length > 0 ? [{ day, name, ...spread(values) }] : [];
		})
	);
}

/** The keys that took the longest from the finger to the text. */
function slowestOf(touches, top) {
	return touches
		.filter(({ us }) => us)
		.map(({ at, key, late, us }) => ({ at, key, late, text: us[0] / US, words: us[1] / US }))
		.toSorted((a, b) => b.late + b.text + b.words - (a.late + a.text + a.words))
		.slice(0, top);
}

/** Which key was hit for which letter, and how often each letter was missed. */
function confusionOf(touches) {
	const hits = touches.filter((touch) => touch.did === 'key' && signOf(touch));
	const meant = groupBy(hits, (touch) => touch.meant ?? signOf(touch));
	return {
		pairs: tally(hits.filter((touch) => touch.meant).map((t) => `${t.meant} → ${signOf(t)}`)),
		keys: [...meant]
			.map(([letter, all]) => {
				const missed = all.filter((touch) => touch.meant).length;
				return { letter, count: all.length, missed, rate: missed / all.length };
			})
			.toSorted((a, b) => b.rate - a.rate || b.count - a.count)
	};
}

/** The half of the board where a key stands: the thumb that usually hits it. */
const halfOf = (key, board) =>
	centerOf(key, board.frame)[0] <
	board.frame[2] +
		(board.keys.reduce((most, [, , x, , w]) => Math.max(most, x + w), 0) * board.frame[4]) / 2
		? 'left'
		: 'right';

/** The letters and the slips in each kind of field, the most used first. */
function fieldsOf(touches) {
	const hits = touches.filter((touch) => touch.did === 'key' && signOf(touch));
	return [...groupBy(hits, ({ field }) => field)]
		.map(([name, all]) => {
			const slips = all.filter(({ meant }) => meant).length;
			return { name, count: all.length, slips, rate: slips / all.length };
		})
		.toSorted((a, b) => b.count - a.count);
}

function placeOf(rows) {
	const mean = (read) => rows.reduce((sum, row) => sum + read(row), 0) / rows.length;
	const [x, y] = [mean((row) => row.x), mean((row) => row.y)];
	const deviation = (read, middle) => Math.sqrt(mean((row) => (read(row) - middle) ** 2));
	return {
		count: rows.length,
		x,
		y,
		spreadX: deviation((row) => row.x, x),
		spreadY: deviation((row) => row.y, y)
	};
}

/** How far from the middle of its key each finger falls, in hundredths of a key, by board and half, then by key. */
function offsetsOf(touches) {
	const rows = touches
		.filter((touch) => touch.did === 'key' && touch.path?.length > 0)
		.flatMap((touch) => {
			const letter = touch.meant ?? signOf(touch);
			const key = signsOf(touch.on).get(letter);
			if (!key) return [];
			const [x, y] = centerOf(key, touch.on.frame);
			const [, , , , unit, row] = touch.on.frame;
			const [, left, top] = touch.path[0];
			return [
				{
					board: touch.on.id,
					half: halfOf(key, touch.on),
					letter,
					x: (100 * (left - x)) / unit,
					y: (100 * (top - y)) / row
				}
			];
		});
	const list = (key, least) =>
		[...groupBy(rows, key)]
			.filter(([, all]) => all.length >= least)
			.map(([, all]) => ({ ...all[0], ...placeOf(all) }));
	return {
		hands: list((row) => `${row.board} ${row.half}`, 1).map(({ letter: _, ...row }) => row),
		keys: list((row) => `${row.board} ${row.letter}`, OFFSET_LEAST)
	};
}

function correctionsOf(lines) {
	const name = ({ typed, good }) => `${typed} → ${good}`;
	const refused = lines.filter(({ k }) => k === 'refuse').map(name);
	const waiting = [...refused];
	const kept = lines
		.filter(({ k }) => k === 'mend')
		.map(name)
		.filter((one) => {
			const at = waiting.indexOf(one);
			if (at >= 0) waiting.splice(at, 1);
			return at < 0;
		});
	return { kept: tally(kept), refused: tally(refused) };
}

/** The words that none of the dictionaries knows. */
function unknownOf(words, dictionaries) {
	const isKnown = (word) => dictionaries.some((one) => one.has(word));
	// « l’eau » is known by its parts, as the keyboards read it.
	const parts = (word) =>
		word
			.replaceAll('’', "'")
			.split(/(?<=')|-/u)
			.map((part) => part.replace(/'$/, ''));
	return tally(
		words
			.map(({ text }) => text.toLowerCase())
			.filter(
				(word) => !isKnown(word) && !parts(word).every((part) => part.length < 2 || isKnown(part))
			)
	);
}

/**
 * Everything a file of logs tells.
 * @param {object[]} lines What readLines gave.
 * @param {{dictionaries?: {has: Function}[], top?: number}} [options]
 * @returns {object} The report, as data.
 */
function reportOf(lines, { dictionaries = [], top = DEFAULT_TOP } = {}) {
	const { touches, words, counts } = replay(lines);
	const of = (kind) => lines.filter(({ k }) => k === kind);
	const slips = touches.filter(({ meant }) => meant).length;
	const per = (count) => (counts.letters > 0 ? (100 * count) / counts.letters : 0);
	const frames = of('frames');
	const drawn = frames.reduce((sum, { n }) => sum + n, 0);
	return {
		header: lines[0],
		log: tally(of('log').map(({ line }) => line.match(/\[(WARNING|ERROR)\] .*/)?.[0] ?? '')).filter(
			({ name }) => name
		),
		opening: [...groupBy(of('phase'), ({ name }) => name)].map(([name, all]) => ({
			name,
			...spread(all.map(({ us }) => us / US))
		})),
		times: timesOf(touches),
		slowest: slowestOf(touches, top),
		frames: {
			count: drawn,
			slow: frames.reduce((sum, { slow }) => sum + slow, 0),
			worst: Math.max(0, ...frames.map(({ worst }) => worst / US))
		},
		memory: Object.fromEntries(
			['java', 'native'].map((name) => [
				name,
				Math.max(0, ...of('memory').map((line) => line[name] ?? 0))
			])
		),
		touches: tally(touches.map(({ did }) => did)),
		counts: { ...counts, words: words.length, slips },
		per100: { erased: per(counts.erased), slips: per(slips), mended: per(counts.mended) },
		fields: fieldsOf(touches),
		confusion: confusionOf(touches),
		offsets: offsetsOf(touches),
		corrections: correctionsOf(lines),
		unknown: unknownOf(words, dictionaries)
	};
}

const number = (value) =>
	Number.isInteger(value) ? String(value) : value.toFixed(value < 10 ? 2 : 1);

/** A part of the report: rows of cells under the names of their columns. */
const table = (title, columns, rows) => ({
	title,
	columns,
	rows: rows.map((row) => row.map((one) => (typeof one === 'number' ? number(one) : one)))
});

/** A table as text, each column as wide as its widest cell. */
function textOf({ title, columns, rows, lines }) {
	if (lines) return [title, ...lines].join('\n');
	if (rows.length === 0) return `${title}: none`;
	const cells = [columns, ...rows];
	const widths = columns.map((_, i) => Math.max(...cells.map((row) => row[i].length)));
	const shown = cells.map(
		(row) =>
			`  ${row
				.map((one, i) => one.padEnd(widths[i]))
				.join('  ')
				.trimEnd()}`
	);
	return [title, ...shown].join('\n');
}

const counted = (rows) => rows.map(({ name, count }) => [name, count]);
const spreads = ({ count, p50, p95, p99, worst }) => [count, p50, p95, p99, worst];
const SPREAD = ['count', 'median', '95 %', '99 %', 'worst'];

/** How fast the keyboard was, and what went wrong. */
const speedOf = ({ log, opening, times, slowest, frames, memory, touches }, top) => [
	table('Warnings and errors', ['line', 'count'], counted(log.slice(0, top))),
	table(
		'Opening, in ms',
		['step', ...SPREAD],
		opening.map((row) => [row.name, ...spreads(row)])
	),
	table(
		'Times by day, in ms',
		['day', 'step', ...SPREAD],
		times.map((row) => [row.day, row.name, ...spreads(row)])
	),
	table(
		'Slowest keys, in ms',
		['when', 'key', 'late', 'text', 'words'],
		slowest.map((row) => [row.at, row.key, row.late, row.text, row.words])
	),
	{
		title: 'Drawing',
		lines: [
			`Frames: ${frames.count} drawn, ${frames.slow} late, worst ${number(frames.worst)} ms`,
			`Memory at most: ${memory.java} kB Java, ${memory.native} kB native`
		]
	},
	table('Touches', ['what they did', 'count'], counted(touches))
];

/** How much was typed, and how many mistakes. */
function typingOf({ counts, per100, corrections, fields }) {
	const kept = corrections.kept.reduce((sum, { count }) => sum + count, 0);
	return [
		{
			title: 'Typing',
			lines: [
				`${counts.letters} characters, ${counts.words} words, ${counts.bar} from the bar, ${counts.slides} slides`,
				`For 100 characters: ${number(per100.erased)} erased, ${number(per100.slips)} fingers beside their key, ` +
					`${number(per100.mended)} corrections`,
				`Corrections: ${kept} kept, ${counts.refused} refused`
			]
		},
		table(
			'Fingers beside their key, by kind of field and what Enter does there',
			['field', 'letters', 'beside', '%'],
			fields.map(({ name, count, slips, rate }) => [name, count, slips, 100 * rate])
		)
	];
}

/** Which keys were missed, and where the fingers fall. */
function fingersOf({ confusion, offsets }, top) {
	const place = (row) => [row.count, row.x, row.y, row.spreadX, row.spreadY];
	const PLACE = ['count', 'right', 'down', 'spread x', 'spread y'];
	const missed = confusion.keys.filter((key) => key.missed > 0).slice(0, top);
	return [
		table(
			'Keys hit for another (meant → hit)',
			['keys', 'count'],
			counted(confusion.pairs.slice(0, top))
		),
		table(
			'Letters missed the most',
			['letter', 'count', 'missed', '%'],
			missed.map((key) => [key.letter, key.count, key.missed, 100 * key.rate])
		),
		table(
			'Where fingers fall, by hand, in % of a key from its middle',
			['board', 'half', ...PLACE],
			offsets.hands.map((row) => [row.board, row.half, ...place(row)])
		),
		table(
			'Where fingers fall, by key, in % of a key from its middle',
			['board', 'letter', ...PLACE],
			offsets.keys.map((row) => [row.board, row.letter, ...place(row)])
		)
	];
}

const wordsOf = ({ corrections, unknown }, top) => [
	table('Corrections kept', ['correction', 'count'], counted(corrections.kept.slice(0, top))),
	table('Corrections refused', ['correction', 'count'], counted(corrections.refused.slice(0, top))),
	table('Words no dictionary knows', ['word', 'count'], counted(unknown.slice(0, top)))
];

/**
 * The parts of the report, for a reader.
 * @param {object} report What reportOf gave.
 * @param {{top?: number, hasWords?: boolean}} [options] How many lines a list has, and whether words are shown.
 * @returns {object[]} Each with its title, and its lines or its table.
 */
function partsOf(report, { top = DEFAULT_TOP, hasWords = true } = {}) {
	const { system, release, device, version, made, settings } = report.header;
	return [
		{
			title: `${system} ${release}, ${device}, version ${version}, ${made}`,
			lines: [`Settings changed: ${JSON.stringify(settings)}`]
		},
		...speedOf(report, top),
		...typingOf(report),
		...fingersOf(report, top),
		...(hasWords
			? wordsOf(report, top)
			: [{ title: `Words no dictionary knows: ${report.unknown.length}`, lines: [] }])
	];
}

/** The report as a text, with the options of partsOf. */
const format = (report, options) => partsOf(report, options).map(textOf).join('\n\n');

/** Writes the page, which holds what somebody typed: never where a commit could take it. */
function writePage(file, parts) {
	const inside = path.relative(repoPaths.REPO_ROOT, path.resolve(file));
	if (!inside.startsWith('..') && !path.isAbsolute(inside))
		throw new Error('the page holds private texts: write it outside this repository');
	fs.writeFileSync(file, pageOf(parts), { mode: 0o600 });
}

function main() {
	const { values, positionals } = parseArgs({
		allowPositionals: true,
		options: {
			languages: { type: 'string', default: DEFAULT_LANGUAGES },
			top: { type: 'string', default: String(DEFAULT_TOP) },
			json: { type: 'boolean', default: false },
			html: { type: 'string' },
			'no-words': { type: 'boolean', default: false }
		}
	});
	const top = Number(values.top);
	if (positionals.length !== 1 || !Number.isInteger(top) || top < 1)
		throw new Error('give one file of logs, and a whole number of lines to --top');
	const { openDictionary } = require(
		path.join(repoPaths.abs('packages'), 'features/dictionary/src/node/index.js')
	);
	const dictionaries = values.languages.split(',').map((code) => openDictionary(code));
	const report = reportOf(readLines(fs.readFileSync(positionals[0])), { dictionaries, top });
	const hasWords = !values['no-words'];
	if (values.json && !hasWords) throw new Error('--json holds the words: leave --no-words out');
	if (values.json && values.html !== undefined) throw new Error('choose --json or --html');
	if (values.html !== undefined) return writePage(values.html, partsOf(report, { top, hasWords }));
	console.log(values.json ? JSON.stringify(report, null, '\t') : format(report, { top, hasWords }));
}

module.exports = Object.freeze({ format, reportOf, spread });

if (require.main === module) main();
