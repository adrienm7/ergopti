// packages/analysis/analyzer/tests/common/unit/measure/context_tokens.test.cjs

/**
 * ==============================================================================
 * MODULE: Token Tables Of Repeat And Magic Keys
 * DESCRIPTION:
 * The characters a repeat or magic key types become tokens of their own after
 * the text that makes the key type them (the documented « Repeat and magic
 * keys »). The tables are read from
 * outside as the key n-grams of a layout whose magic keys type characters no
 * other key has: each token then has one way, so a key n-gram is a token
 * n-gram, and the characters outside their context are typed by nothing.
 *
 * The model of this file rewards the home row alone, where every magic key
 * here is, so the plan always takes them.
 *
 * WHAT IS CHECKED:
 * 1. Texts typed key by key, where the characters before each n-gram decide
 *    every key: the key n-grams are those of the text.
 * 2. Random texts: what stands before a pair or a triple is read from the
 *    triples; the oracle writes out each surrounding with its probability.
 * 3. Tables cut to their most frequent n-grams, and the characters no pair
 *    or triple reaches.
 * 4. A repeat key beside the characters' own keys, with the paths reported.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const {
	assertNear,
	bump,
	createRandom,
	decodeGrams,
	layoutOf
} = require('../lib/analysis_measure_typist.cjs');

const check = createChecks('measure: context_tokens');
const { engine: E } = loadAnalysis({
	change(data) {
		for (const id of Object.keys(data.weights)) data.weights[id] = 0;
		data.weights.home_row = 1;
	}
});

const EMPTY = [null, null, null, null];
const NOTHING = 'nothing';

/**
 * A layout with keys of its own and magic keys.
 * @param {object} own - Code → character.
 * @param {object} magic - Code → {rules: {after: types}, fallback?}, one table each.
 * @returns {object} The input.
 */
function contextLayout(own, magic) {
	// Three keys no text here uses: they must stay out of every count.
	const { rows } = layoutOf({ KeyS: 'S', KeyT: 't', KeyR: 'r' });
	for (const [code, char] of Object.entries(own)) rows[code] = [char, null, null, null];
	const context = {};
	const tables = {};
	for (const [code, { rules, fallback }] of Object.entries(magic)) {
		rows[code] = EMPTY;
		const id = code.toLowerCase();
		context[code] = [{ magic: id }, null, null, null];
		tables[id] = {
			rules: Object.entries(rules).map(([after, types]) => ({ after, types })),
			fallback
		};
	}
	return { id: 'context', rows, context, magic: tables };
}

/**
 * The code of the key that types a character after a text: its own, else the
 * magic key whose longest rule gives it; NOTHING when none does.
 */
function keyAfter(own, magic, char, before) {
	const direct = Object.keys(own).find((code) => own[code] === char);
	if (direct) return direct;
	const typing = Object.keys(magic).find((code) => {
		const { rules, fallback } = magic[code];
		const matching = Object.keys(rules).filter((after) => before.endsWith(after));
		const longest = matching.sort((a, b) => b.length - a.length)[0];
		return (longest === undefined ? fallback : rules[longest]) === char;
	});
	return typing || NOTHING;
}

/** The key n-grams of keyNgrams by codes. */
function readKeys(layout, ngrams) {
	const n = E.keyNgrams(layout, ngrams);
	// Key indexes to codes.
	const decode = (map, size) =>
		Object.fromEntries(
			Object.entries(decodeGrams(map, size, n.KEY_BASE)).map(([keys, count]) => [
				keys
					.split(' ')
					.map((k) => n.board.codes[k])
					.join(' '),
				count
			])
		);
	const presses = {};
	n.presses.forEach((count, k) => {
		if (count > 0) presses[n.board.codes[k]] = count;
	});
	return {
		presses,
		pairs: decode(n.bigrams, 2),
		triples: decode(n.trigrams, 3),
		unsupported: n.unsupported,
		chars: n.chars
	};
}

/** Asserts that two maps of counts are alike, to floating point. */
function assertCounts(got, expected, what) {
	for (const key of new Set([...Object.keys(got), ...Object.keys(expected)]))
		assertNear(got[key] ?? 0, expected[key] ?? 0, `${what} ${key}`);
}

/** Counts keys that are all typed. */
const count = (counts, keys, n) => {
	if (!keys.includes(NOTHING)) bump(counts, keys, n);
};

/** The key n-grams of a text typed character by character, each after its line. */
function typeText(own, magic, text) {
	const out = { presses: {}, pairs: {}, triples: {}, unsupported: 0, chars: 0 };
	for (const line of text.split('\n')) {
		const chars = Array.from(line);
		const keys = chars.map((char, i) => keyAfter(own, magic, char, chars.slice(0, i).join('')));
		keys.forEach((key, i) => {
			count(out.presses, key, 1);
			if (key === NOTHING) out.unsupported++;
			else out.chars++;
			if (i >= 1) count(out.pairs, keys.slice(i - 1, i + 1).join(' '), 1);
			if (i >= 2) count(out.triples, keys.slice(i - 2, i + 1).join(' '), 1);
		});
	}
	return out;
}

/** Asserts that the engine's key n-grams are the expected ones. */
function assertKeys(layout, ngrams, expected, what) {
	const got = readKeys(layout, ngrams);
	for (const part of ['presses', 'pairs', 'triples'])
		assertCounts(got[part], expected[part], `${what}: ${part}`);
	assertCounts(
		{ unsupported: got.unsupported, chars: got.chars },
		{ unsupported: expected.unsupported, chars: expected.chars },
		what
	);
}

// ================================
// ======= 1/ Decided contexts ====
// ================================

check('texts whose characters decide every key', () => {
	const own = { KeyQ: 'a', KeyU: 'b', KeyM: 'c' };
	const oneBefore = { KeyF: { rules: { a: 'x' } } };
	const twoBefore = { KeyF: { rules: { ab: 'x', b: 'y' } } };
	const cases = [
		// One character before decides: every n-gram's keys are known.
		['one', oneBefore, 'axb\naxcax\nbax\nbx\nx\nxax'],
		// The longest context wins: after « ab » x, never y.
		['two', twoBefore, 'abx\ncby\nabxa\ncbyc'],
		['line start', { KeyF: { rules: { a: 'y' }, fallback: 'x' } }, 'xb\nxc\naxb\nxcx'],
		// Two magic keys, each its own character.
		['keys', { KeyF: { rules: { a: 'x' } }, KeyJ: { rules: { b: 'y' } } }, 'axbya\nbya\nax\nxy']
	];
	for (const [name, magic, text] of cases)
		assertKeys(contextLayout(own, magic), E.ngramsFromText(text), typeText(own, magic, text), name);
});

check('a line start is no context', () => {
	// The longer rules would apply after « S » or « ! », which stand nowhere:
	// at a line's start, « ax » and « x » have nothing before them.
	const own = { KeyQ: 'a', KeyU: 'b' };
	const magic = { KeyF: { rules: { a: 'x', Sa: 'y', '!': 'x', S: 'y' } } };
	for (const text of ['axb', 'xb', 'xb\naxb', 'yb\naxb'])
		assertKeys(contextLayout(own, magic), E.ngramsFromText(text), typeText(own, magic, text), text);
});

check('thirteen magic keys: each token keeps its own keys', () => {
	// By code, the keys number 0 to 12: x is typed by the keys 1 and 2 after a,
	// by the key 12 after b.
	const codes = ['Digit1', 'Digit2', 'Digit3', 'Digit4', 'Digit5', 'Digit6', 'Digit7'];
	codes.push('Digit8', 'Digit9', 'KeyD', 'KeyF', 'KeyG', 'KeyJ');
	const magic = {};
	codes.forEach((code, i) => {
		const rules = { 1: { a: 'x' }, 2: { a: 'x' }, 12: { b: 'x' } }[i] || { c: 'z' };
		magic[code] = { rules };
	});
	const layout = contextLayout({ KeyQ: 'a', KeyU: 'b' }, magic);
	const text = 'ax\nax\nbx';
	const { pairs } = readKeys(layout, E.ngramsFromText(text));
	assert.equal(pairs['KeyU KeyJ'], 1);
	assert.equal('KeyQ KeyJ' in pairs, false);
});

check('a character and a magic text of another plane', () => {
	const own = { KeyQ: '𝄞', KeyU: 'b' };
	const magic = { KeyF: { rules: { '𝄞': '😀' } } };
	const text = '𝄞😀b\nb😀\n𝄞😀';
	assertKeys(contextLayout(own, magic), E.ngramsFromText(text), typeText(own, magic, text), '😀');
});

// ===============================
// ======= 2/ Random texts =======
// ===============================

/**
 * The key n-grams the documented tables give. The last character of an n-gram
 * is after the ones before it. The first one of a pair or a triple is after a
 * character read from the triples that end on the pair, and that one after
 * another read the same way; what a triple's first two characters are is what
 * they are as a pair.
 */
function chainedKeys(own, magic, ngrams) {
	const { chars, bigrams, trigrams } = ngrams;
	const alphabet = Object.keys(chars);
	const key = (char, before) => keyAfter(own, magic, char, before);
	/** What stands before a string, each with its share of n; '' for nothing. */
	const before = (table, string, n) => {
		const found = alphabet.map((c) => [c, table[c + string] || 0]).filter(([, m]) => m > 0);
		const rest = n - found.reduce((sum, [, m]) => sum + m, 0);
		return [...found, ['', rest]].filter(([, m]) => m > 0).map(([c, m]) => [c, m / n]);
	};
	const out = { presses: {}, pairs: {}, triples: {}, unsupported: 0, chars: 0 };
	for (const [char, n] of Object.entries(chars))
		for (const [p, ps] of before(bigrams, char, n))
			for (const [q, qs] of p === '' ? [['', 1]] : before(trigrams, p + char, bigrams[p + char])) {
				const typed = key(char, q + p);
				count(out.presses, typed, n * ps * qs);
				out[typed === NOTHING ? 'unsupported' : 'chars'] += n * ps * qs;
			}
	/** The keys of a pair, each couple with its share. */
	const pairKeys = (pair) => {
		const [a, b] = Array.from(pair);
		return before(trigrams, pair, bigrams[pair]).flatMap(([x, xs]) => {
			const second = key(b, x + a);
			if (x === '') return [[key(a, ''), second, xs]];
			return before(trigrams, x + a, bigrams[x + a]).map(([y, ys]) => [
				key(a, y + x),
				second,
				xs * ys
			]);
		});
	};
	for (const [pair, n] of Object.entries(bigrams))
		for (const [ka, kb, share] of pairKeys(pair)) count(out.pairs, `${ka} ${kb}`, n * share);
	for (const [triple, n] of Object.entries(trigrams)) {
		const pair = triple.slice(0, 2);
		const third = key(triple[2], pair);
		for (const [ka, kb, share] of pairKeys(pair))
			count(out.triples, `${ka} ${kb} ${third}`, n * share);
	}
	return out;
}

const RANDOM_TEXTS = 12;
const RANDOM_LENGTH = 300;

check('random texts against each surrounding written out', () => {
	const own = { KeyQ: 'a', KeyU: 'b' };
	const magics = [
		{ KeyF: { rules: { a: 'x' } } },
		{ KeyF: { rules: { ab: 'x', b: 'y', xa: 'y' }, fallback: 'x' } },
		{ KeyF: { rules: { ax: 'y', bx: 'x' } }, KeyJ: { rules: { y: 'y', ay: 'x' }, fallback: 'c' } }
	];
	const random = createRandom(3);
	for (let i = 0; i < RANDOM_TEXTS; i++) {
		let text = '';
		for (let j = 0; j < RANDOM_LENGTH; j++) text += 'aabbxxyc\n'[random(9)];
		const magic = magics[i % magics.length];
		const ngrams = E.ngramsFromText(text);
		assertKeys(contextLayout(own, magic), ngrams, chainedKeys(own, magic, ngrams), `text ${i}`);
	}
});

// ============================
// ======= 3/ Cut tables ======
// ============================

const CUT_OWN = { KeyQ: 'a', KeyU: 'b' };
const CUT_MAGIC = { KeyF: { rules: { a: 'x', b: 'y' } } };
const cutLayout = () => contextLayout(CUT_OWN, CUT_MAGIC);

check('a pair rarer than the triples that end on it keeps its own count', () => {
	// A cut table may hold « axb » 6 times and « bxb » 2 times but « xb » 4
	// times only: 6 of 8 of the pairs follow a, so 3 are typed F then U.
	const ngrams = {
		chars: { a: 6, b: 6, x: 8 },
		bigrams: { ax: 6, bx: 2, xb: 4 },
		trigrams: { axb: 6, bxb: 2 }
	};
	const { pairs, triples } = readKeys(cutLayout(), ngrams);
	assertCounts(pairs, { 'KeyQ KeyF': 6, 'KeyF KeyU': 3 }, 'pairs');
	// The triples keep their own counts: x is after a in « axb ».
	assertCounts(triples, { 'KeyQ KeyF KeyU': 6 }, 'triples');
});

check('a pair more frequent than its triples: the rest starts a line', () => {
	// « xb » 8 times, 2 after a: the 6 others have nothing before x.
	const ngrams = {
		chars: { a: 2, b: 8, x: 8 },
		bigrams: { ax: 2, xb: 8 },
		trigrams: { axb: 2 }
	};
	const { presses, pairs } = readKeys(cutLayout(), ngrams);
	assertCounts(pairs, { 'KeyQ KeyF': 2, 'KeyF KeyU': 2 }, 'pairs');
	assertCounts(presses, { KeyQ: 2, KeyU: 8, KeyF: 2 }, 'presses');
});

check('characters without a pair, pairs without a triple', () => {
	const { presses, unsupported } = readKeys(
		contextLayout(CUT_OWN, { KeyF: { rules: { a: 'x' }, fallback: 'y' } }),
		{ chars: { a: 3, x: 5, y: 7 }, bigrams: {} }
	);
	// Nothing before them: y is the fallback, x is typed by nothing.
	assertCounts(presses, { KeyQ: 3, KeyF: 7 }, 'presses');
	assert.equal(unsupported, 5);
	const paired = readKeys(cutLayout(), { chars: { a: 3, x: 3 }, bigrams: { ax: 3 } });
	assertCounts(paired.pairs, { 'KeyQ KeyF': 3 }, 'pairs');
	assertCounts(paired.presses, { KeyQ: 3, KeyF: 3 }, 'presses');
	// A triple whose pairs the cut left out: x follows a, and nothing known
	// stands before « ax ».
	const lone = readKeys(cutLayout(), {
		chars: { b: 5, y: 1 },
		bigrams: { by: 1, xb: 4 },
		trigrams: { axb: 4 }
	});
	assertCounts(lone.triples, { 'KeyQ KeyF KeyU': 4 }, 'triples');
	assertCounts(lone.pairs, { 'KeyU KeyF': 1, 'KeyF KeyU': 4 }, 'pairs');
});

// ==============================
// ======= 4/ A repeat key ======
// ==============================

check('a repeat key types a character beside its own key', () => {
	// The letters are off the home row, the repeat key on it: every doubled
	// letter is typed by it.
	const layout = {
		id: 'repeat',
		rows: {
			KeyQ: ['a', 'A', null, null],
			KeyU: ['b', null, null, null],
			KeyF: EMPTY
		},
		context: { KeyF: [{ repeat: 1 }, null, null, null] }
	};
	const text = 'aab\nbba\nAA\naA';
	const { presses, pairs, triples } = readKeys(layout, E.ngramsFromText(text));
	assertCounts(
		pairs,
		{ 'KeyQ KeyF': 2, 'KeyF KeyU': 1, 'KeyU KeyF': 1, 'KeyF KeyQ': 1, 'KeyQ KeyQ': 1 },
		'pairs'
	);
	assertCounts(triples, { 'KeyQ KeyF KeyU': 1, 'KeyU KeyF KeyQ': 1 }, 'triples');
	// A by itself takes Shift, repeated it does not.
	assertCounts(presses, { KeyQ: 5, KeyU: 2, KeyF: 3, ShiftRight: 2 }, 'presses');
	const { typing } = E.measure(layout, E.ngramsFromText(text));
	assert.deepEqual(typing.paths.A, [
		{ kind: 'shift', steps: [['KeyQ', 'shift']], count: 2 },
		{ kind: 'repeat', steps: [['KeyF', 'base']], count: 1 }
	]);
});

check('a repeat two places back', () => {
	const layout = {
		id: 'repeat_2',
		rows: {
			KeyQ: ['a', null, null, null],
			KeyU: ['b', null, null, null],
			KeyM: ['c', null, null, null],
			KeyO: ['d', null, null, null],
			KeyF: EMPTY
		},
		context: { KeyF: [{ repeat: 2 }, null, null, null] }
	};
	// « aba » and « cdc » end by the key, « ab » has nothing two places back.
	const { presses, triples } = readKeys(layout, E.ngramsFromText('aba\ncdc\nab'));
	assertCounts(triples, { 'KeyQ KeyU KeyF': 1, 'KeyM KeyO KeyF': 1 }, 'triples');
	assertCounts(presses, { KeyQ: 2, KeyU: 2, KeyM: 1, KeyO: 1, KeyF: 2 }, 'presses');
});

check('a chord is no character a repeat key can type', () => {
	// « ou » has one key and no other way; the o repeated is after a chord too.
	const layout = {
		id: 'chord',
		rows: {
			KeyQ: ['a', null, null, null],
			KeyU: ['ou', null, null, null],
			KeyF: EMPTY
		},
		context: { KeyF: [{ magic: 'm' }, null, null, null] },
		magic: { m: { rules: [{ after: 'u', types: 'u' }] } }
	};
	const { presses, pairs } = readKeys(layout, E.ngramsFromText('aouu\nouu'));
	// The chord's own text is the context of what follows it.
	assertCounts(pairs, { 'KeyQ KeyU': 1, 'KeyU KeyF': 2 }, 'pairs');
	assertCounts(presses, { KeyQ: 1, KeyU: 2, KeyF: 2 }, 'presses');
});

check('a chord a magic key types too stays the chord', () => {
	// The chord « ou » is one token of the tables already, and only a character
	// is a token a magic key takes: the key of « ou » after a is not used.
	const layout = {
		id: 'both',
		rows: { KeyQ: ['a', null, null, null], KeyU: ['ou', null, null, null], KeyF: EMPTY },
		context: {
			KeyF: [{ magic: 'm' }, null, null, null],
			KeyJ: [{ repeat: 1 }, null, null, null]
		},
		magic: {
			m: {
				rules: [
					{ after: 'a', types: 'ou' },
					{ after: 'u', types: 'x' }
				]
			}
		}
	};
	const { presses } = readKeys(layout, E.ngramsFromText('aoux'));
	assertCounts(presses, { KeyQ: 1, KeyU: 1, KeyF: 1 }, 'presses');
});
