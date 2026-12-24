// tools/test/mutation/tools/dev/analyser-python-tools.test.js

/**
 * ==============================================================================
 * MODULE: cmini, a200 and Cyanophage Comparison Tests
 * DESCRIPTION:
 * The Python runners and their JSON read back, a200's completion of a layout,
 * and the optimiser's own code run in a context from fake source files.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { analyserWorld, digest, defaultLayouts, libraryLayout } from '../lib/analyser-world.js';

const PROGRAM = /verify-analyser-scores\.cjs$/;

// ---------------------------------------------------------------- the board

// Codes of the fake ANSI board with their fingers; the three rows are those of
// the genkey model, then keys outside the rows and the modifiers.
const BOARD = {
	codes: [
		'KeyQ',
		'KeyW',
		'KeyE',
		'KeyA',
		'KeyS',
		'KeyD',
		'KeyZ',
		'KeyX',
		'KeyC',
		'Digit1',
		'Digit2',
		'Space',
		'ShiftLeft',
		'ShiftRight',
		'AltRight',
		'Extra'
	],
	finger: [0, 1, 2, 0, 1, 2, 0, 1, 2, 0, 1, 4, 0, 1, 2, 3]
};

/** Runs a python comparison; `answer(argv)` gives the runner's object. */
async function python(id, argv, answer, extra = {}) {
	const world = analyserWorld({
		argv: [`--analyser=${id}`, '--python=/py', ...argv],
		board: BOARD,
		spawnSync: (exe, args) => ({ status: 0, stdout: JSON.stringify(answer(args.slice(2))) }),
		...extra
	});
	await world.run();
	return world;
}

// ---------------------------------------------------------------- cmini

const CMINI_PARTS = {
	alternate: 'alternate',
	roll_in: 'roll-in',
	roll_out: 'roll-out',
	onehand_in: 'oneh-in',
	onehand_out: 'oneh-out',
	redirect: 'redirect',
	redirect_bad: 'bad-redirect',
	sfs_red: 'dsfb-red',
	sfs_alt: 'dsfb-alt',
	sft: 'sfT',
	sfr: 'sfR',
	unknown: 'unknown',
	sfb: 'sfb'
};
const cminiStats = Object.fromEntries(Object.values(CMINI_PARTS).map((n, i) => [n, i / 100]));
const cminiParts = () =>
	Object.fromEntries([...Object.keys(CMINI_PARTS).map((n, i) => [n, i * 2]), ['left_hand', 50]]);
const key = (row, col, finger) => ({ row, col, finger });
const CMINI_RESULT = {
	good: {
		stats: cminiStats,
		use: { LH: 0.25 },
		keys: { a: key(0, 0, 'LP'), '.': key(1, 1, 'LR') }
	},
	finger: { stats: cminiStats, use: { LH: 0 }, keys: { a: key(0, 0, 'LP'), b: key(0, 1, 'LM') } },
	column: { stats: cminiStats, use: { LH: 0 }, keys: { a: key(0, 9, 'LP') } },
	row: { stats: cminiStats, use: { LH: 0 }, keys: { a: key(7, 0, 'LP') } }
};

test('cmini runs on each text and compares the layouts fingered as ours', async () => {
	const world = await python('cmini', ['--cmini-data=/m'], () => CMINI_RESULT, {
		parts: cminiParts
	});
	assert.deepEqual(world.err, []);
	assert.deepEqual(world.out, [
		'cmini: 5 points, largest gap in points: alternate 0.0e+0, roll_in 1.0e+0, roll_out 2.0e+0, onehand_in 3.0e+0, onehand_out 4.0e+0, redirect 5.0e+0, redirect_bad 6.0e+0, sfs_red 7.0e+0, sfs_alt 8.0e+0, sft 9.0e+0, sfr 1.0e+1, unknown 1.1e+1, sfb 1.2e+1, left_hand 2.5e+1 (not our fingering: finger, column, row)'
	]);
	const runs = world.of('run');
	assert.equal(runs.length, 5);
	assert.equal(runs[0][0], '/py');
	assert.deepEqual(runs[0][1].slice(2), [
		'/m',
		'/repo/corpus.languages/english/original/carroll_alice_in_wonderland.txt',
		'qwerty,dvorak,colemak,colemak-dh,workman,sturdy,graphite,semimak,isrt,mtgap,halmak,norman,qgmlwy'
	]);
	assert.equal(runs[0][1][0], '-c');
	assert.equal(digest(runs[0][1][1]), '27104ebb0fd1cfbcd08a9572');
	assert.deepEqual(runs[0][2], { encoding: 'utf8', maxBuffer: 1 << 30 });
	assert.deepEqual(world.of('score')[0][1].rows, {
		KeyQ: ['a', 'A', null, null],
		KeyS: ['.', null, null, null]
	});
	assert.equal(digest(world.journal), '6cff49187037004d8b56ef16');
});

test('cmini with every layout fingered as ours names none', async () => {
	const world = await python('cmini', ['--cmini-data=/m'], () => ({ good: CMINI_RESULT.good }), {
		parts: cminiParts
	});
	assert.ok(!world.out[0].includes('not our fingering'));
});

test('a failing python run shows the end of its errors', async () => {
	const world = await python('cmini', ['--cmini-data=/m'], () => ({}), {
		spawnSync: () => ({ status: 1, stderr: `a${'e'.repeat(600)}` })
	});
	assert.deepEqual(world.err, [`verify-analyser-scores: python: exit 1\n${'e'.repeat(600)}`]);
});

// ---------------------------------------------------------------- a200

const A200_NAMES = [
	'Qwerty',
	'Arensito',
	'Capewell',
	'Mtgap',
	'Engram',
	'Beakl-15',
	'Rolll',
	'Pine',
	'Heart',
	'Ctgap'
];
const A200_STATS = [
	'alternate',
	'roll-in',
	'roll-out',
	'oneh-in',
	'oneh-out',
	'redirect',
	'sfb',
	'dsfb-red',
	'dsfb-alt',
	'sfT',
	'sfR',
	'unknown',
	'LP',
	'RI',
	'top',
	'home'
];
const OURS = [
	'alternate',
	'roll_in',
	'roll_out',
	'oneh_in',
	'oneh_out',
	'redirect',
	'sfb',
	'dsfb_red',
	'dsfb_alt',
	'sft',
	'sfr',
	'unknown',
	'finger_lp',
	'finger_ri',
	'row_top',
	'row_home'
];

// QWERTY completes each layout. « q » finds its key taken and goes to Digit1's
// free Shift, « s » to the empty base of KeyW; « z » and « Z » find no key.
const QWERTY = {
	KeyQ: ['q', 'Q'],
	KeyW: ['w', 'é'],
	KeyE: ['m', 7],
	KeyS: ['s'],
	KeyZ: ['z', 'Z'],
	Digit1: ['1'],
	Digit2: [undefined, '@'],
	Extra: ['x'],
	Space: [' ']
};
const a200Layouts = () =>
	defaultLayouts().map((l) => (l.id === 'qwerty' ? { ...l, rows: QWERTY } : l));
const at = (row, col, finger, shift) => ({ row, col, finger, shift });
const A200_FILE = {
	k: at(0, 0, 'LP'),
	K: at(0, 0, 'LP', true),
	Q: at(1, 1, 'LR'),
	w: at(1, 0, 'LP'),
	j: at(2, 0, 'LP')
};

const A200_ROWS = {
	KeyQ: ['k', 'K', null, null],
	KeyS: ['Q', null, null, null],
	KeyA: ['w', null, null, null],
	KeyZ: ['j', null, null, null],
	KeyW: ['s', 'é', null, null],
	KeyE: ['m', null, null, null],
	Digit1: ['1', 'q', null, null],
	Digit2: [null, '@', null, null],
	Extra: ['x', null, null, null],
	Space: [' ', null, null, null]
};

async function a200(file = A200_FILE, extra = {}) {
	const texts = [];
	const world = await python(
		'a200',
		['--a200-data=/a'],
		([, text]) => {
			texts.push(text);
			return {
				data: { '1-grams': { a: 1 }, '3-grams': { abc: 2 } },
				layouts: Object.fromEntries(A200_NAMES.map((n) => [n, file])),
				results: Object.fromEntries(
					A200_NAMES.map((n) => [n, Object.fromEntries(A200_STATS.map((s) => [s, 0.01]))])
				)
			};
		},
		{
			layouts: a200Layouts,
			parts: () => Object.fromEntries(OURS.map((n, i) => [n, i])),
			files: {
				'/repo/corpus.languages/english/original/carroll_alice_in_wonderland.txt': 'kQqx1!szZmé@\n'
			},
			...extra
		}
	);
	return { world, texts };
}

test('a200 completes each layout with QWERTY and drops what it cannot place', async () => {
	const { world, texts } = await a200();
	assert.deepEqual(world.err, []);
	assert.deepEqual(world.out, [
		'a200: 50 points on its own data (without é m q s z Z), largest gap in points: alternate 1.0e+0, roll_in 0.0e+0, roll_out 1.0e+0, oneh_in 2.0e+0, oneh_out 3.0e+0, redirect 4.0e+0, sfb 5.0e+0, dsfb_red 6.0e+0, dsfb_alt 7.0e+0, sft 8.0e+0, sfr 9.0e+0, unknown 1.0e+1, finger_lp 1.1e+1, finger_ri 1.2e+1, row_top 1.3e+1, row_home 1.4e+1'
	]);
	assert.match(texts[0], PROGRAM);
	assert.deepEqual(
		texts.slice(1),
		['alice', 'sherlock', 'wikien', 'pyrich', 'germinal'].map((id) => `/tmp/t1/${id}.txt`)
	);
	assert.deepEqual(world.of('score')[0][1], {
		id: 'Qwerty',
		name: 'Qwerty',
		rows: A200_ROWS,
		fingering: 'standard'
	});
	assert.equal(digest(world.journal), 'e4e8fedaad1bf0d6d8cc564f');
});

test('a200 refuses a layout not fingered as ours', async () => {
	for (const file of [{ a: at(0, 0, 'LR') }, { a: at(0, 8, 'LP') }, { a: at(5, 0, 'LP') }]) {
		const { world } = await a200(file);
		assert.deepEqual(world.err, ['verify-analyser-scores: a200 Qwerty: not our fingering']);
		assert.deepEqual(world.of('mkdtemp'), []);
	}
});

// ---------------------------------------------------------------- cyanophage

const TERMS = [
	'sfb',
	'psfb',
	'rsfb',
	'scissors',
	'prscissors',
	'wide_scissors',
	'lsb',
	'sfs',
	'effort',
	'vowels',
	'balance'
];
const optimiser = ({ terms = TERMS, grid = true, sum = true, extra = '' } = {}) => `
${terms.map((t, i) => `var ${t}_data = {"weight": ${i + 1}}`).join('\n')}
${grid ? 'var rcdata = [\n{"row":0,"col":0,"char":""},\n{"row":0,"col":1,"char":""},\n{"row":0,"col":2,"char":""},\n{"row":1,"col":0,"char":""},\n{"row":9,"col":9,"char":"z"}\n]' : ''}
function getCharacters() {
	input_length = 0;
	letter_freq = {}; bigram_freq = {}; trigram_freq = {};
	for (var w in words) {
		var n = words[w];
		for (var i = 0; i < w.length; i++) {
			if (n) { letter_freq[w[i]] = (letter_freq[w[i]] || 0) + n; input_length += n; }
			if (i + 1 < w.length) { bigram_freq[w[i] + w[i + 1]] = n; }
		}
	}
}
function calculateScore(term, value) { return term.weight * value; }
${sum ? 'sfb_data.score = calculateScore(sfb_data, result.sfb); score = sfb_data.score + lsb_data.weight * result.lat_str;\nresults.push(score);' : ''}
${extra}
`;
const WORKER = `
function calculateMetrics(letters, bigrams, trigrams, config) {
	var chars = config.map(function (k) { return k.char; }).join('|');
	return { sfb: Object.keys(bigrams).length, psfb: 1, rsfb: 2, scissors: 3, prscissors: 4,
		wide_scissors: 5, lat_str: chars.length, sfs: 6, effort: 70, vowels: 8, hand_balance: 9 };
}
`;
const CY_PARTS = () =>
	Object.fromEntries(
		[
			'sfb',
			'psfb',
			'rsfb',
			'scissors',
			'prscissors',
			'wide_scissors',
			'lsb',
			'sfs',
			'effort',
			'vowels',
			'hand_balance'
		].map((n, i) => [n, i])
	);
const TEXT_FILES = Object.fromEntries(
	[
		'carroll_alice_in_wonderland',
		'doyle_adventures_of_sherlock_holmes',
		'wikipedia_en_20_articles'
	].map((n) => [`/repo/corpus.languages/english/original/${n}.txt`, 'Aq  qa\nAQ b é a\n'])
);

async function cyanophage({ source = optimiser(), words, argv = [] } = {}) {
	const world = analyserWorld({
		argv: ['--analyser=cyanophage', '--cyanophage=/cy', ...argv],
		files: {
			...TEXT_FILES,
			'/cy/optimiser.js': source,
			'/cy/worker.js': WORKER,
			...(words ? { '/cy/words-english.json': words } : {})
		},
		score: () => 100,
		parts: CY_PARTS
	});
	await world.run();
	return world;
}

test('the optimiser scores each text with its own code, with and without its slip', async () => {
	const world = await cyanophage({
		words: JSON.stringify({ aqa: 2, qq: 1, a: 3 }),
		argv: ['--verbose']
	});
	assert.deepEqual(world.err, []);
	assert.deepEqual(world.out, [
		'  alice       qwerty 51.0000/100.0000  azerty 51.0000/100.0000  dvorak 51.0000/100.0000  colemak 51.0000/100.0000  colemak_dh 51.0000/100.0000  workman 51.0000/100.0000  canary 51.0000/100.0000  graphite 51.0000/100.0000  ergopti 51.0000/100.0000  bepo 51.0000/100.0000',
		'  sherlock    qwerty 51.0000/100.0000  azerty 51.0000/100.0000  dvorak 51.0000/100.0000  colemak 51.0000/100.0000  colemak_dh 51.0000/100.0000  workman 51.0000/100.0000  canary 51.0000/100.0000  graphite 51.0000/100.0000  ergopti 51.0000/100.0000  bepo 51.0000/100.0000',
		'  wikien      qwerty 51.0000/100.0000  azerty 51.0000/100.0000  dvorak 51.0000/100.0000  colemak 51.0000/100.0000  colemak_dh 51.0000/100.0000  workman 51.0000/100.0000  canary 51.0000/100.0000  graphite 51.0000/100.0000  ergopti 51.0000/100.0000  bepo 51.0000/100.0000',
		'  pyrich      qwerty 90.0000/100.0000  azerty 90.0000/100.0000  dvorak 90.0000/100.0000  colemak 90.0000/100.0000  colemak_dh 90.0000/100.0000  workman 90.0000/100.0000  canary 90.0000/100.0000  graphite 90.0000/100.0000  ergopti 90.0000/100.0000  bepo 90.0000/100.0000',
		'  germinal    qwerty 100.0000/100.0000  azerty 100.0000/100.0000  dvorak 100.0000/100.0000  colemak 100.0000/100.0000  colemak_dh 100.0000/100.0000  workman 100.0000/100.0000  canary 100.0000/100.0000  graphite 100.0000/100.0000  ergopti 100.0000/100.0000  bepo 100.0000/100.0000',
		'  its-english qwerty 52.0000/100.0000  azerty 52.0000/100.0000  dvorak 52.0000/100.0000  colemak 52.0000/100.0000  colemak_dh 52.0000/100.0000  workman 52.0000/100.0000  canary 52.0000/100.0000  graphite 52.0000/100.0000  ergopti 52.0000/100.0000  bepo 52.0000/100.0000',
		'Cyanophage optimiser: 60 points, Score mean |gap| 65.275683 %, max 96.078431 %',
		"Cyanophage optimiser, per metric (ours − theirs, in the tool's unit):",
		'  score                    60 points, mean |gap| 34.166666667, max 49.000000000',
		'  sfb                      60 points, mean |gap| 43.311821307, max 83.673469388',
		'  psfb                     60 points, mean |gap| 6.679660329, max 10.111111111',
		'  rsfb                     60 points, mean |gap| 13.359320659, max 20.222222222',
		'  scissors                 60 points, mean |gap| 20.038980988, max 30.333333333',
		'  prscissors               60 points, mean |gap| 26.718641318, max 40.444444444',
		'  wide_scissors            60 points, mean |gap| 33.398301647, max 50.555555556',
		'  lsb                      60 points, mean |gap| 47.757622306, max 71.777777778',
		'  sfs                      60 points, mean |gap| 39.077961977, max 59.666666667',
		'  effort                   60 points, mean |gap| 2.624237769, max 6.870967742',
		'  vowels                   60 points, mean |gap| 1.000000000, max 1.000000000',
		'  hand_balance             60 points, mean |gap| 1.000000000, max 1.000000000',
		"Cyanophage optimiser without its bigrams of a missing character, per metric (ours − theirs, in the tool's unit):",
		'  score                    60 points, mean |gap| 50.833333333, max 51.000000000'
	]);
	const own = world.of('score').at(-1)[2];
	assert.deepEqual(own, {
		prepared: {
			chars: { a: 7, q: 4 },
			bigrams: { aq: 2, qa: 2, qq: 1 },
			trigrams: { aqa: 2 }
		}
	});
	assert.equal(digest(world.journal), 'f64923731dfb5f2b8df9f6bf');
});

test('without an English word list only our texts are scored', async () => {
	const world = await cyanophage();
	assert.equal(world.of('score').length, 50);
	assert.match(world.out[0], /^Cyanophage optimiser: 50 points, Score /);
});

test('a downloaded source of another shape is refused', async () => {
	const cases = [
		[{ terms: TERMS.slice(1) }, 'cyanophage: 10 terms, expected 11'],
		[{ grid: false }, 'cyanophage: no rcdata grid'],
		[{ sum: false }, 'cyanophage: no score sum'],
		[{ sum: false, extra: 'sfb_data.score = calculateScore(1);' }, 'cyanophage: no score sum'],
		[{ sum: false, extra: 'results.push(1);' }, 'cyanophage: no score sum']
	];
	for (const [how, message] of cases) {
		const world = await cyanophage({ source: optimiser(how) });
		assert.deepEqual(world.err, [`verify-analyser-scores: ${message}`]);
	}
	const renamed = await cyanophage({
		source: optimiser().replace('function getCharacters', 'function other')
	});
	assert.deepEqual(renamed.err, ['verify-analyser-scores: cyanophage: no function getCharacters']);
	const open = await cyanophage({
		source: `${optimiser().replace(/function calculateScore.*\n/, '')}\nfunction calculateScore(a) { {`
	});
	assert.deepEqual(open.err, [
		'verify-analyser-scores: cyanophage: function calculateScore is not closed'
	]);
});
