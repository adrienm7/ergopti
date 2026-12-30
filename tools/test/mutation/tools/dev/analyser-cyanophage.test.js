// tools/test/mutation/tools/dev/analyser-cyanophage.test.js

/**
 * ==============================================================================
 * MODULE: Cyanophage Optimizer Comparison Tests
 * DESCRIPTION:
 * The comparison with the downloaded optimizer, run on a small script of its
 * shape: what is read from it, the words it scores, the gaps printed and every
 * refusal.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { analyserWorld, digest, defaultLayouts } from '../lib/analyser-world.js';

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

async function cyanophage({
	source = optimiser(),
	words,
	argv = [],
	worker = WORKER,
	...rest
} = {}) {
	const world = analyserWorld({
		argv: ['--analyser=cyanophage', '--cyanophage=/cy', ...argv],
		files: {
			...TEXT_FILES,
			'/cy/optimiser.js': source,
			'/cy/worker.js': worker,
			...(words ? { '/cy/words-english.json': words } : {})
		},
		score: () => 100,
		parts: CY_PARTS,
		...rest
	});
	await world.run();
	return world;
}

test('the optimizer scores each text with its own code, with and without its slip', async () => {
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
		'Cyanophage optimizer: 60 points, Score mean |gap| 65.275683 %, max 96.078431 %',
		"Cyanophage optimizer, per metric (ours − theirs, in the tool's unit):",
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
		"Cyanophage optimizer without its bigrams of a missing character, per metric (ours − theirs, in the tool's unit):",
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
	assert.match(world.out[0], /^Cyanophage optimizer: 50 points, Score /);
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

/** The optimizer with `body` run at the start of its corpus builder. */
const building = (body) =>
	optimiser()
		.replace('function getCharacters() {', `function getCharacters() {\n${body}`)
		// Its score function writes the table its page declares before each score.
		.replace('return term.weight * value;', 'lookup.seen = 1; return term.weight * value;');

test('the optimizer code finds the globals and console of its page', async () => {
	const body = `
	console.log('building');
	[self, letter_freq, bigram_freq, trigram_freq, input_length];
	[letter_position, words, char, bigram, trigram];
	sortLetterFreq();
	if (Object.keys(words).includes('')) throw new Error('an empty word');
	var counts = Object.values(words);
	if (counts.some(function (n, i) { return i && n > counts[i - 1]; })) throw new Error('unsorted');`;
	const world = await cyanophage({ source: building(body) });
	assert.deepEqual(world.err, []);
	assert.equal(world.of('score').length, 50);
});

test('the optimizer is read wherever its parts stand in its file', async () => {
	const decoys = [
		'  var indented_data = {"weight": 1}',
		'var trailing_data = {"weight": 1} // no constant',
		'  var rcdata = [\n1\n]'
	];
	const [sum, pushed] = [
		'sfb_data.score = calculateScore(sfb_data, result.sfb); score = sfb_data.score + lsb_data.weight * result.lat_str;',
		'results.push(score);'
	];
	const rest = optimiser({ sum: false });
	const at_ = rest.indexOf('function getCharacters');
	for (const source of [
		`${decoys.join('\n')}\n${optimiser()}`,
		`${rest.slice(at_)}\n${rest.slice(0, at_)}\n${sum}\n${pushed}`,
		`${sum}\n${pushed}\n${rest}`
	]) {
		const world = await cyanophage({ source });
		assert.deepEqual(world.err, []);
	}
});

test('only the single base character of a mapped cell is put on the optimizer grid', async () => {
	const worker = WORKER.replace(
		'lat_str: chars.length',
		'lat_str: chars.charCodeAt(0) + chars.length'
	);
	const run = async (rows) => {
		const layouts = () => defaultLayouts().map((layout) => ({ ...layout, rows }));
		const world = await cyanophage({ worker, layouts, argv: ['--verbose'] });
		assert.deepEqual(world.err, []);
		return world.out[0];
	};
	const plain = await run({ KeyQ: ['A'], KeyA: ['z'] });
	assert.notEqual(await run({ KeyQ: ['z'], KeyA: ['A'] }), plain, 'each cell takes its own key');
	const none = await run({});
	for (const value of [['long'], [7], [' ']])
		assert.equal(await run({ KeyQ: value }), none, JSON.stringify(value));
});

test('the optimizer scores its words from the most frequent one', async () => {
	const files = Object.fromEntries(Object.keys(TEXT_FILES).map((file) => [file, 'b aq aq\n']));
	const body = `
	var counts = Object.values(words);
	if (counts.some(function (n, i) { return i && n > counts[i - 1]; })) throw new Error('unsorted');`;
	const world = await cyanophage({
		source: building(body),
		files: { ...files, '/cy/optimiser.js': building(body), '/cy/worker.js': WORKER }
	});
	assert.deepEqual(world.err, []);
});

test('each cell of the grid takes the character of its own key', async () => {
	const worker = `function calculateMetrics(letters, bigrams, trigrams, config) {
		throw new Error('grid ' + config.map(function (k) { return k.char; }).join('|'));
	}`;
	const layouts = () =>
		defaultLayouts().map((layout) => ({ ...layout, rows: { KeyQ: ['A'], KeyA: ['y'] } }));
	// An indented list of the same name, before the real one, is not the grid.
	for (const source of [optimiser(), `  var rcdata = [\n1\n]\n${optimiser()}`]) {
		const world = await cyanophage({ source, worker, layouts });
		assert.deepEqual(world.err, ['verify-analyser-scores: grid A|||y|z']);
	}
});

test('a function of the optimizer is read from the brace that opens its body', async () => {
	const source = optimiser().replace(
		'function getCharacters() {',
		"function getCharacters(unused = '}') {"
	);
	assert.ok(source.includes("unused = '}'"));
	const world = await cyanophage({ source });
	assert.deepEqual(world.err, []);
});
