// tools/test/analyzer-comparer/movement-helpers.cjs

/**
 * ==============================================================================
 * MODULE: Helpers of the Comparer's One Layout Tests
 * DESCRIPTION:
 * The layouts and corpora made for the edges, a page mounted on them that keeps
 * what it last analysed, and the readers of its tables and bar figures.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, read, strings, SAMPLE } = require('../lib/comparer-mount.cjs');

const E = () => read('LAYOUT_ANALYSIS');
const EN = strings('en');
const NBSP = '\u00a0';
const ZWSP = '\u200b';
const SHY = '\u00ad';

/** A string of the page, its placeholders filled. */
const say = (key, values = {}) =>
	EN[`layout_analysis.${key}`].replace(/\{(\w+)\}/g, (_, name) => values[name]);
const metric = (id) => say(`metric.${id}`);
const num = (value, digits) =>
	value.toLocaleString('en', { minimumFractionDigits: digits, maximumFractionDigits: digits });
const plus = (value, digits) => (value > 0 ? '+' : '') + num(value, digits);
const points = (text) => `${text}${NBSP}points`;

/** A cell as one line: its tag, scope and class, then its text. */
const cell = (node) =>
	`${node.localName}${node.scope ? `[${node.scope}]` : ''}` +
	`${node.className ? `.${node.className}` : ''} ${node.textContent}`;
const cells = (rows) => rows.map((row) => row.children.map(cell));
const col = (text) => `th[col] ${text}`;
const row = (text) => `th[row] ${text}`;
const td = (text) => `td ${text}`;
const figure = (text) => `td.la-num ${text}`;

/** A table's sections and rows, each cell as one line. */
function grid(table) {
	const [head, body, ...rest] = table.children;
	assert.deepEqual([head.localName, body.localName, rest.length], ['thead', 'tbody', 0]);
	return { head: cells(head.children), body: cells(body.children) };
}

const round = (value) => Number(value.toFixed(6));

/** A bar figure's rows: label, written value, bar width in % and target mark. */
const bars = (table) =>
	table.children.map((line) => {
		const mark = line.querySelector('.la-target');
		return [
			line.children[0].textContent,
			line.children[2].textContent,
			round(parseFloat(line.querySelector('.la-bar').style.width))
		].concat(mark ? [round(parseFloat(mark.style.left))] : []);
	});

/** The bars of [label, value] entries on a scale, in % unless written otherwise. */
const drawn = (entries, scale, write = (v) => `${num(v, 1)}%`) =>
	entries.map(([label, value]) => [
		label,
		write(value),
		scale > 0 ? round(Math.min(100, (100 * value) / scale)) : 0
	]);

// Pairs one finger types on QWERTY, which a key typing both at once saves.
const CHORDS = 'br my ow zy lo de un rf ft ce ol ki';

/** The text of every corner: chords, two ways of a character, invisible characters. */
const TEXT =
	SAMPLE +
	`${CHORDS} `.repeat(3) +
	'Pack my box with five dozen liquor jugs; how vexingly quick daft zebras jump. ' +
	`é é bé né ${NBSP}${NBSP}x b${NBSP} v${NBSP} n${NBSP} v${NBSP} ${`x ${NBSP}`.repeat(3)}${ZWSP}${ZWSP}a${ZWSP}é c${ZWSP}x${ZWSP} á${SHY}`;

/** The layouts made for the edges, over QWERTY's keys. */
function madeLayouts(qwerty) {
	const mine = structuredClone(qwerty.rows);
	const digits = 'Digit1 Digit2 Digit3 Digit4 Digit5 Digit6 Digit7 Digit8 Digit9 Digit0';
	`${digits} Minus Equal`.split(' ').forEach((code, i) => {
		mine[code] = [CHORDS.split(' ')[i], null, null, null];
	});
	mine.BracketRight = [` ${NBSP}`, null, null, null];
	mine.KeyB[2] = 'é';
	mine.KeyV[2] = NBSP;
	mine.KeyC[2] = ZWSP;
	mine.KeyN[2] = { dead: 'acute' };
	const lacking = structuredClone(qwerty.rows);
	delete lacking.KeyZ;
	delete lacking.Space;
	return [
		{
			id: 'personal',
			name: 'Mine',
			licence: 'MIT',
			rows: mine,
			dead: { acute: { ' ': '´', e: 'é', a: 'á', x: NBSP, c: ZWSP } }
		},
		{ id: 'lacking', name: 'Lacking', origin: 'library', source: 'neo_layout', rows: lacking },
		{
			id: 'twin',
			name: 'Twin',
			origin: 'library',
			source: 'plain',
			licence: 'WTFPL',
			authors: ['Ada', 'Bo'],
			url: 'https://twin.test/',
			rows: qwerty.rows
		}
	];
}

/**
 * A corpus whose busiest 32 keys only alternate hands (no point), while three
 * rarer keys hold every same-finger pair: with each other and with a busy key.
 */
function rareCorpus() {
	const left = '2345qwertasdfgzx';
	const right = '7890yuiophjkl;,m';
	const bigrams = { vb: 1, dc: 1, cd: 1 };
	const chars = { v: 1, b: 1, c: 2, d: 2 };
	for (const [i, char] of Array.from(left).entries()) {
		bigrams[char + right[i]] = 10;
		chars[char] = (chars[char] || 0) + 10;
		chars[right[i]] = 10;
	}
	return { chars, bigrams, trigrams: {} };
}

/** The host of the page: layouts and corpora made once the engine is loaded. */
function madeHost(opened) {
	return {
		openLink: (url) => opened.push(url),
		get layouts() {
			return madeLayouts(
				E()
					.libraryLayouts()
					.find((l) => l.id === 'qwerty')
			);
		},
		get corpora() {
			const of = (text) => E().ngramsFromText(text);
			read('LAYOUT_ANALYSIS_DATA').library_sources.plain = { name: 'Plain', licence_id: 'MIT' };
			return [
				{ id: 'text', title: 'Text', tables: { ...of(TEXT), words: E().wordsFromText(TEXT) } },
				{ id: 'lone', title: 'Lone', tables: { ...of('q'), words: {} } },
				{ id: 'calm', title: 'Calm', tables: { ...of('qp'), words: { fj: 3, ed: 1 } } },
				{ id: 'rare', title: 'Rare', tables: rareCorpus() }
			];
		}
	};
}

/**
 * Mounts the page on the made layouts and corpora.
 * @param {string} tab - The view shown first.
 * @param {function(): object} [saved] - The conveniences saved, over the six layouts of every edge.
 * @returns {Promise<object>} The page, with last (its last analysis), engine()
 *   (the engine asked about a layout of it), shown() (the two layouts chosen)
 *   and opened (the links its host was given).
 */
async function openPage(tab, saved) {
	const opened = [];
	const s = await mount({
		host: madeHost(opened),
		// Asked once the engine is loaded, which a selection may be made with.
		get saved() {
			return {
				tab,
				corpus: 'text',
				selected: ['qwerty', 'azerty', 'aptv3', 'personal', 'lacking', 'twin'],
				...(saved ? saved() : {})
			};
		}
	});
	s.comparer.onResults((results, tables, { layouts, tablesOf }) => {
		s.last = { results, of: (id) => results.find((r) => r.layout.id === id), layouts, tablesOf };
	});
	return Object.assign(s, {
		opened,
		// By the weights the page saved: they choose the ways a character is typed.
		engine: (call, id) =>
			E()[call](s.last.layouts.get(id), s.last.tablesOf(s.last.of(id)), {
				keyboard: 'iso',
				weights: s.saved().weights
			}),
		shown: async (main, versus = '') => {
			await s.choose('la-frame-main', main);
			await s.choose('la-frame-comp', versus);
		}
	});
}

/**
 * Runs a test file's cases in order on its page; a page that warned fails.
 * @param {string} tab - The view shown first.
 * @param {Array<function(object): Promise<void>>} cases
 * @param {function(): object} [saved] - As openPage().
 */
function run(tab, cases, saved) {
	const all = async () => {
		const s = await openPage(tab, saved);
		for (const one of cases) await one(s);
		assert.deepEqual(s.warnings, []);
	};
	all().catch((error) => {
		console.error(error);
		process.exit(1);
	});
}

module.exports = {
	E,
	NBSP,
	ZWSP,
	SHY,
	TEXT,
	say,
	metric,
	num,
	plus,
	points,
	cell,
	cells,
	col,
	row,
	td,
	figure,
	grid,
	round,
	bars,
	drawn,
	run
};
