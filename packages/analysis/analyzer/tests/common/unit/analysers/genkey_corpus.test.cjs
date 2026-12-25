// packages/analysis/analyzer/tests/common/unit/analysers/genkey_corpus.test.cjs

/**
 * ==============================================================================
 * MODULE: genkey's Corpus
 * DESCRIPTION:
 * What genkey counts in a corpus by its documented rules: its characters
 * folded to lower case and to their base punctuation, and its skipgrams, pairs
 * up to nine characters apart weighted 1/2^(gap - 1), read from the text itself
 * or carried forward by the trigrams' chain.
 *
 * WHAT IS CHECKED:
 * 1. textTables' skipgrams equal a plain count of the pairs of each run.
 * 2. The chain equals the text's own skipgrams when no pair branches, and the
 *    sum over every path of the chain when they do.
 * 3. A dropped character ends a run in every table.
 * 4. A text's own skipgrams replace the chain.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { closeWithin, randomText } = require('../lib/analysis_scores_oracles.cjs');

const check = createChecks('analysers: genkey_corpus');
const { engine, scores } = loadAnalysis();
// A second instance whose skipgrams stop at a gap of 3, so that every path of
// the chain can be walked.
const SHORT_GAP = 3;
const short = loadAnalysis({
	change(data) {
		data.analysers.genkey.model.skipgram_max_gap = SHORT_GAP;
	}
});

const close = closeWithin(1e-11);

// ====================================
// ======= 1/ A plain counter =========
// ====================================

const MAX_GAP = 9;
const KEPT = "abcdefghijklmnopqrstuvwxyz,./;-'";
const FOLDED = { '?': '/', ':': ';', _: '-', '"': "'" };

/** The runs of characters genkey keeps in a text. */
function runsOf(text) {
	const folded = Array.from(text, (char) => FOLDED[char] || char.toLowerCase());
	return folded
		.map((char) => (KEPT.includes(char) ? char : '\n'))
		.join('')
		.split('\n')
		.filter((run) => run !== '');
}

/** Every pair of a run with 1 to maxGap characters between, weighted. */
function skipgramsOf(text, maxGap = MAX_GAP) {
	const out = {};
	for (const run of runsOf(text))
		for (let i = 0; i < run.length; i++)
			for (let j = i + 2; j < run.length && j - i - 1 <= maxGap; j++) {
				const pair = run[i] + run[j];
				out[pair] = (out[pair] || 0) + 1 / 2 ** (j - i - 2);
			}
	return out;
}

// ==========================================
// ======= 2/ The skipgrams of a text =======
// ==========================================

check('a text gives the pairs up to nine characters apart, each gap half the last', () => {
	// Twelve characters: a and l are ten apart, too far; a and k nine.
	const skip = scores.textTables('abcdefghijkl').genkey.skipgrams;
	assert.equal(skip.ac, 1);
	assert.equal(skip.ad, 0.5);
	assert.equal(skip.ak, 1 / 256);
	assert.equal('al' in skip, false);
	assert.deepEqual(skip, skipgramsOf('abcdefghijkl'));
});

check('any text gives what the plain counter gives', () => {
	for (const text of [
		'',
		'a',
		'ab',
		'Ab?c "D:e_f" g',
		'one\r\ntwo\tthree é four',
		randomText('abcDE;:?/_-"\' \n1é', 900, 5),
		randomText('abcdefgh,.', 400, 11)
	])
		assert.deepEqual(scores.textTables(text).genkey.skipgrams, skipgramsOf(text));
});

// ==========================================
// ======= 3/ A layout that sees pairs =======
// ==========================================

// Each finger's keys, QWERTY's but for « l » and « j », which change places:
// the right index then types n, u and l, the letters of « null ».
const GRID = ['qwertyuiop-', "asdfghlkj;'", 'zxcvbnm,./'];
const CODES = [
	'KeyQ KeyW KeyE KeyR KeyT KeyY KeyU KeyI KeyO KeyP BracketLeft'.split(' '),
	'KeyA KeyS KeyD KeyF KeyG KeyH KeyJ KeyK KeyL Semicolon Quote'.split(' '),
	'KeyZ KeyX KeyC KeyV KeyB KeyN KeyM Comma Period Slash'.split(' ')
];
const COLUMN_FINGERS = ['lp', 'lr', 'lm', 'li', 'li', 'ri', 'ri', 'rm', 'rr', 'rp', 'rp'];
const SPEED = { lp: 1.5, lr: 3.6, lm: 4.8, li: 5.5, ri: 5.5, rm: 4.8, rr: 3.6, rp: 1.5 };
const ROWS = {};
const KEY = {};
GRID.forEach((line, y) =>
	Array.from(line).forEach((char, x) => {
		ROWS[CODES[y][x]] = [char, null, null, null];
		KEY[char] = { x, y, finger: COLUMN_FINGERS[x] };
	})
);
const LAYOUT = { id: 'genkey_corpus', rows: ROWS };

/**
 * genkey's finger speeds and SFB of a corpus counted by hand:
 * 800 · Σ (SFB + 0.5 · skipgrams) · (1.4 dx² + dy² + 0.02) / speed / letters.
 */
function expectedParts(letters, bigrams, skipgrams) {
	const speed = Object.fromEntries(Object.keys(SPEED).map((finger) => [finger, 0]));
	const total = Object.values(letters).reduce((sum, n) => sum + n, 0);
	let sfb = 0;
	const add = (table, weight, each) => {
		for (const [pair, n] of Object.entries(table)) {
			const a = KEY[pair[0]];
			const b = KEY[pair[1]];
			if (a.finger !== b.finger) continue;
			const distance = 1.4 * (a.x - b.x) ** 2 + (a.y - b.y) ** 2 + 0.02;
			speed[a.finger] += weight * n * distance;
			if (each && a !== b) sfb += n;
		}
	};
	add(bigrams, 1, true);
	add(skipgrams, 0.5, false);
	const parts = { sfb_pct: (100 * sfb) / total };
	for (const [finger, load] of Object.entries(speed))
		parts[`finger_speed_${finger}`] = (800 * load) / SPEED[finger] / total;
	return parts;
}

/** Characters, pairs and triples of a text's runs. */
function countsOf(text) {
	const counts = { 1: {}, 2: {}, 3: {} };
	for (const run of runsOf(text))
		for (const size of [1, 2, 3])
			for (let i = 0; i + size <= run.length; i++) {
				const gram = run.slice(i, i + size);
				counts[size][gram] = (counts[size][gram] || 0) + 1;
			}
	return counts;
}

/** Compares the parts a corpus decides. */
function checkParts(got, expected, what) {
	for (const [part, value] of Object.entries(expected)) close(got[part], value, `${what} ${part}`);
}

// ==============================
// ======= 4/ The chain =========
// ==============================

check('the chain is exact while each pair has one continuation', () => {
	// Every letter once: « u » and « m », « r » and « v » … are read at gaps up
	// to 9, and « r » and « b », ten apart, not at all.
	for (const text of ['ujmqazwsxed', 'rqawszedpikbv', 'frtgyh\nedc']) {
		const counts = countsOf(text);
		const { parts } = scores.score('genkey', LAYOUT, engine.ngramsFromText(text));
		checkParts(parts, expectedParts(counts[1], counts[2], skipgramsOf(text)), text);
	}
});

/**
 * The skipgrams of a second-order chain, by walking every path: a path that
 * starts with a counted trigram goes on with the share of the trigrams its
 * last pair has among that pair's bigrams.
 */
function chainSkipgrams(counts, maxGap) {
	const out = {};
	const letters = Object.keys(counts[1]);
	const walk = (path, weight) => {
		const gap = path.length - 2;
		const pair = path[0] + path[path.length - 1];
		out[pair] = (out[pair] || 0) + weight / 2 ** (gap - 1);
		if (gap === maxGap) return;
		const last = path.slice(-2);
		for (const next of letters) {
			const n = counts[3][last + next];
			if (n) walk(path + next, (weight * n) / counts[2][last]);
		}
	};
	for (const [trigram, n] of Object.entries(counts[3])) walk(trigram, n);
	return out;
}

check('a branching table goes on with the share of each continuation', () => {
	// Dropped characters everywhere, and the letters of « null » and of
	// « undefined » among the kept ones, on fingers they share.
	const text = randomText('nulemidUN# \n', 500, 3);
	const counts = countsOf(text);
	const { parts } = short.scores.score('genkey', LAYOUT, short.engine.ngramsFromText(text));
	checkParts(
		parts,
		expectedParts(counts[1], counts[2], chainSkipgrams(counts, SHORT_GAP)),
		'chain'
	);
});

check('a run ends where its last pair has no continuation', () => {
	// « rqf » then nothing: of the two « qf », one goes on with « v », so
	// « r » meets « v » at a gap of 2 half the time it would.
	const tables = {
		chars: { r: 1, q: 2, f: 2, v: 1 },
		bigrams: { rq: 1, qf: 2, fv: 1 },
		trigrams: { rqf: 1, qfv: 1 }
	};
	// Left index: « fv » a pair one row apart, « rf » at gap 1 one row apart,
	// « rv » at gap 2 (weight 1/2) with a share 1/2, two rows apart.
	const load = 1 * 1.02 + 0.5 * (1 * 1.02 + 0.5 * 0.5 * 4.02);
	const { parts } = scores.score('genkey', LAYOUT, tables);
	close(parts.finger_speed_li, (800 * load) / 5.5 / 6, 'left index');
});

// ==============================================
// ======= 5/ The text's own skipgrams ==========
// ==============================================

check("a text's own skipgrams replace the chain", () => {
	const text = randomText('nulemidUN#', 300, 9);
	const counts = countsOf(text);
	const tables = { ...engine.ngramsFromText(text), analysers: scores.textTables(text) };
	const { parts } = scores.score('genkey', LAYOUT, tables);
	checkParts(parts, expectedParts(counts[1], counts[2], skipgramsOf(text)), 'text');
});

check("tables with another analyser's counts only keep the chain", () => {
	const text = 'ujmqazwsxed';
	const counts = countsOf(text);
	const { oxeylyzer } = scores.textTables(text);
	const tables = { ...engine.ngramsFromText(text), analysers: { oxeylyzer } };
	const { parts } = scores.score('genkey', LAYOUT, tables);
	checkParts(parts, expectedParts(counts[1], counts[2], skipgramsOf(text)), text);
});
