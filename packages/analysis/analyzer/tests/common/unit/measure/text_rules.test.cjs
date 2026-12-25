// packages/analysis/analyzer/tests/common/unit/measure/text_rules.test.cjs

/**
 * ==============================================================================
 * MODULE: Token Tables Of Magic Rules That Type A Text
 * DESCRIPTION:
 * textRuleTable against the documented « Repeat and magic keys »: the characters of a text a
 * magic key types, after the rule's context, become one token. The tables hold
 * nothing longer than three characters, so what surrounds a text is a chain,
 * each character given its two neighbours. The oracle here writes that chain
 * out: every surrounding of each text with its probability, the n-grams of the
 * plain string that touch the text taken out, those of the string with the
 * token put in.
 *
 * WHAT IS CHECKED:
 * 1. Random corpora and rules (contexts of one and two characters, fallbacks,
 *    several rules) against the oracle.
 * 2. A corpus the chain describes exactly gives the counts of the corpus with
 *    the text replaced, and a text at the ends of the lines.
 * 3. Which keys type a token, and when there is none.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { bump, createRandom, layoutOf } = require('../lib/analysis_measure_typist.cjs');

const check = createChecks('measure: text_rules');
const { engine: E } = loadAnalysis();

const TOLERANCE = 1e-7;
const EMPTY = [null, null, null, null];
const SEPARATOR = '\u0002';
const TABLES = { uni: 1, bi: 2, tri: 3 };

/**
 * A layout with one magic key and its table.
 * @param {Array<{after: string, types: string}>} rules - The table's rules.
 * @param {string} [fallback] - Its fallback.
 * @returns {object} The input.
 */
const magicLayout = (rules, fallback) =>
	layoutOf(
		{ KeyA: 'a', KeyK: EMPTY },
		{ context: { KeyK: [{ magic: 'm' }, null, null, null] }, magic: { m: { rules, fallback } } }
	);

/** A table's entries as « tokens joined by | » → count. */
function byTokens(rows, size) {
	const out = {};
	for (const row of rows) {
		assert.equal(row.length, size + 1);
		const key = row.slice(0, size).join('|');
		assert.equal(key in out, false, `${key} is there twice`);
		out[key] = row[size];
	}
	return out;
}

/** Asserts the three tables equal expected counts; a count of 0 or less is absent. */
function assertTables(table, expected, what) {
	for (const [name, size] of Object.entries(TABLES)) {
		const got = byTokens(table[name], size);
		for (const key of new Set([...Object.keys(got), ...Object.keys(expected[name])])) {
			const want = Math.max(0, expected[name][key] || 0);
			const has = got[key] || 0;
			assert.ok(Math.abs(has - want) <= TOLERANCE, `${what}: ${name} ${key}: ${has} != ${want}`);
			if (key in got) assert.ok(has > 0, `${what}: ${name} ${key} kept at ${has}`);
		}
	}
}

// ======================
// ======= 1/ Oracle ====
// ======================

/**
 * The corpus as a chain of characters, each given its two neighbours.
 * @param {string} text - The corpus.
 * @returns {object} own: size → n-gram → count; occurrences(chars): how often
 *   a string occurs; neighbours(pair, side): each character before or after a
 *   pair with its probability, '' for none.
 */
function chainOf(text) {
	const counts = E.ngramsFromText(text);
	const own = { 1: counts.chars, 2: counts.bigrams, 3: counts.trigrams };
	const count = (chars) => own[chars.length][chars.join('')] || 0;
	const occurrences = (chars) => {
		let n = count(chars.slice(0, 3));
		for (let i = 3; i < chars.length; i++) {
			const two = count(chars.slice(i - 2, i));
			n *= two > 0 ? count(chars.slice(i - 2, i + 1)) / two : 0;
		}
		return n;
	};
	const neighbours = (pair, side) => {
		const all = count(pair);
		if (all === 0) return [['', 1]];
		const found = Object.keys(counts.chars)
			.map((c) => [c, count(side === 'before' ? [c, ...pair] : [...pair, c]) / all])
			.filter(([, share]) => share > 0);
		const none = 1 - found.reduce((sum, [, share]) => sum + share, 0);
		return [...found, ['', none]];
	};
	return { own, occurrences, neighbours };
}

/** What can stand before a text and its context, nearest last: [characters, share]. */
function leftSides({ neighbours }, context, typed) {
	// A context of two characters keeps its own neighbours.
	if (context.length === 2) return [[[], 1]];
	return neighbours([...context, ...typed].slice(0, 2), 'before').flatMap(([p, share]) => {
		if (p === '' || context.length === 1) return [[p === '' ? [] : [p], share]];
		return neighbours([p, typed[0]], 'before').map(([q, more]) => [
			q === '' ? [p] : [q, p],
			share * more
		]);
	});
}

/** What can stand after a text, nearest first: [characters, share]. */
function rightSides({ neighbours }, typed) {
	return neighbours(typed.slice(-2), 'after').flatMap(([z, share]) => {
		if (z === '') return [[[], share]];
		return neighbours([typed[typed.length - 1], z], 'after').map(([y, more]) => [
			y === '' ? [z] : [z, y],
			share * more
		]);
	});
}

/** Adds n to the n-grams of a string that touch its characters from `from` to `to`. */
function countTouching(out, chars, from, to, n) {
	for (const [table, size] of [
		[out.bi, 2],
		[out.tri, 3]
	])
		for (let i = 0; i + size <= chars.length; i++)
			if (i < to && i + size > from) bump(table, chars.slice(i, i + size).join('|'), n);
}

/**
 * The tables with each rule's text as a token, from the definition.
 * @param {string} text - The corpus.
 * @param {Array<{after: string|null, types: string, others?: string[]}>} rules -
 *   The rules in order; a fallback has a null context and the others' ones.
 * @returns {{uni: object, bi: object, tri: object, tokens: Map}} Counts by
 *   tokens, and each token's text.
 */
function replaceTexts(text, rules) {
	const chain = chainOf(text);
	const out = { uni: {}, bi: {}, tri: {}, tokens: new Map() };
	for (const [name, size] of Object.entries(TABLES))
		for (const [gram, n] of Object.entries(chain.own[size]))
			out[name][Array.from(gram).join('|')] = n;
	rules.forEach(({ after, types, others = [] }, index) => {
		const typed = Array.from(types);
		const context = Array.from(after || '');
		let n = chain.occurrences([...context, ...typed]);
		for (const other of others) n -= chain.occurrences([...Array.from(other), ...typed]);
		if (n <= 0.5) return;
		const token = `${types}${SEPARATOR}t${index}`;
		out.tokens.set(token, types);
		for (const char of typed) bump(out.uni, char, -n);
		bump(out.uni, token, n);
		for (const [left, ls] of leftSides(chain, context, typed))
			for (const [right, rs] of rightSides(chain, typed)) {
				// The n-grams that touch the text leave, those with the token enter.
				const lead = [...left, ...context];
				const at = lead.length;
				const share = n * ls * rs;
				countTouching(out, [...lead, ...typed, ...right], at, at + typed.length, -share);
				countTouching(out, [...lead, token, ...right], at, at + 1, share);
			}
	});
	return out;
}

// ============================
// ======= 2/ The checks ======
// ============================

const RULE_SETS = [
	{ rules: [{ after: 'a', types: 'bc' }] },
	{ rules: [{ after: 'ab', types: 'cd' }] },
	{ rules: [{ after: 'b', types: 'cda' }] },
	{ rules: [{ after: 'ca', types: 'bdc' }] },
	{ rules: [], fallback: 'ab' },
	{ rules: [], fallback: 'cab' },
	{ rules: [{ after: 'd', types: 'a' }], fallback: 'bc' },
	{ rules: [{ after: 'cd', types: 'a' }], fallback: 'ab' },
	{
		rules: [
			{ after: 'a', types: 'cc' },
			{ after: 'b', types: 'dd' }
		],
		fallback: 'dc'
	}
];
const CORPUS_LENGTH = 400;

check('random corpora against the chain written out', () => {
	RULE_SETS.forEach(({ rules, fallback }, i) => {
		const random = createRandom(i + 1);
		const listed = rules.filter((rule) => rule.types.length > 1);
		// Each rule's context and text, a few times whatever the draws.
		let text = listed.map((rule) => `${rule.after}${rule.types}b\n`.repeat(20)).join('');
		if (fallback) text += `${fallback}c\n`.repeat(20);
		for (let j = 0; j < CORPUS_LENGTH; j++) text += 'aabbcddS\n'[random(9)];
		if (fallback)
			listed.push({ after: null, types: fallback, others: rules.map((rule) => rule.after) });
		const expected = replaceTexts(text, listed);
		const ngrams = E.ngramsFromText(text);
		const { table, tokens } = E.textRuleTable(magicLayout(rules, fallback), ngrams);
		assert.deepEqual(
			[...tokens].map(([token, { text: typed, keys }]) => [token, typed, keys]),
			[...expected.tokens].map(([token, typed]) => [token, typed, [0]]),
			`rules ${i}`
		);
		assertTables(table, expected, `rules ${i}`);
		// The characters of the corpus, whatever types them.
		assert.equal(table.totalChars, E.prepareNgrams(ngrams).totalChars);
		assert.equal(tokens.size, listed.length, `rules ${i}: every text is a token`);
	});
});

check('a corpus the chain describes exactly', () => {
	// Every character follows its two before it, so the estimates are the
	// counts of the corpus with « tion » after « a » replaced.
	const text = 'x nation y\n'.repeat(5) + 'ation y\n'.repeat(20) + 'x nation\n'.repeat(2);
	const { table, tokens } = E.textRuleTable(
		magicLayout([{ after: 'a', types: 'tion' }]),
		E.ngramsFromText(text)
	);
	const [token] = tokens.keys();
	const SIGN = '§';
	const exact = E.ngramsFromText(text.split('ation').join(`a${SIGN}`));
	const expected = {};
	for (const [name, family] of [
		['uni', 'chars'],
		['bi', 'bigrams'],
		['tri', 'trigrams']
	]) {
		expected[name] = {};
		for (const [gram, n] of Object.entries(exact[family])) {
			const key = Array.from(gram, (c) => (c === SIGN ? token : c)).join('|');
			expected[name][key] = n;
		}
	}
	assertTables(table, expected, 'nation');
});

check('two lines of the text alone leave the token alone', () => {
	const { table, tokens } = E.textRuleTable(magicLayout([], 'ab'), E.ngramsFromText('ab\nab'));
	assert.deepEqual([...tokens.values()], [{ text: 'ab', keys: [0] }]);
	assert.deepEqual(table.uni, [[`ab${SEPARATOR}t0`, 2]]);
	assert.deepEqual(table.bi, []);
	assert.deepEqual(table.tri, []);
});

check('neighbours known from the pairs alone stay as they are', () => {
	// Nothing in the triples says what stands around « ab »: the pairs with S,
	// on other lines, keep their counts.
	const { table, tokens } = E.textRuleTable(magicLayout([], 'ab'), E.ngramsFromText('ab\nSa\nbS'));
	const [token] = tokens.keys();
	assertTables(
		table,
		{ uni: { a: 1, b: 1, S: 2, [token]: 1 }, bi: { 'S|a': 1, 'b|S': 1 }, tri: {} },
		'S'
	);
	// The table is a prepared one, that every analysis takes as it is.
	assert.equal(E.prepareNgrams(table), table);
});

check('tables cut to their most frequent n-grams', () => {
	const cut = (rules, fallback, bigrams, trigrams) =>
		E.textRuleTable(magicLayout(rules, fallback), {
			chars: { a: 4, b: 4, c: 4, d: 4, x: 4, z: 4 },
			bigrams,
			trigrams
		});
	const around = { abc: 4, xab: 4, qxa: 4, bcz: 4, czy: 4 };
	const others = { 'q|x|a': 4, 'c|z|y': 4 };
	const T = `abc${SEPARATOR}t0`;
	const uni = { d: 4, x: 4, z: 4, [T]: 4 };
	// No pair is known: nothing says what stands beside the text.
	const alone = cut([], 'abc', {}, around);
	assertTables(alone.table, { uni, bi: {}, tri: { ...others, 'x|a|b': 4, 'b|c|z': 4 } }, 'alone');
	// Its own pairs are: one neighbour on each side, and not the next one.
	const beside = cut([], 'abc', { ab: 4, bc: 4 }, around);
	const bi = { [`x|${T}`]: 4, [`${T}|z`]: 4 };
	assertTables(beside.table, { uni, bi, tri: { ...others, [`x|${T}|z`]: 4 } }, 'beside');
	// « abcd » cannot be estimated without the pair « bc ».
	const long = cut([{ after: 'a', types: 'bcd' }], '', {}, { abc: 4, bcd: 4 });
	assert.equal(long.tokens.size, 0);
	// Nor taken out of a fallback, which then keeps its three characters.
	const fallback = cut([{ after: 'a', types: 'x' }], 'bcd', {}, { abc: 4, bcd: 4 });
	assert.equal(fallback.table.uni.find(([token]) => token === `bcd${SEPARATOR}t0`)[1], 4);
});

check('what rounding leaves of a count is gone', () => {
	const chars = { a: 9, b: 9, c: 1e-9, d: 2e-9 };
	const { table } = E.textRuleTable(magicLayout([], 'ab'), { chars, bigrams: { ab: 1 } });
	const kept = table.uni.map(([token]) => token);
	assert.equal(kept.includes('c'), false);
	assert.equal(kept.includes('d'), true);
});

check('a text is typed as often whatever the unit of the counts', () => {
	// A blend of texts counts per million characters: a rare text is there less
	// than once, and its key types it all the same.
	const table = E.ngramsFromText('ab S\nSab\nS');
	const scaled = (factor) =>
		Object.fromEntries(
			['chars', 'bigrams', 'trigrams'].map((size) => [
				size,
				Object.fromEntries(Object.entries(table[size]).map(([gram, n]) => [gram, n * factor]))
			])
		);
	for (const factor of [1, 0.5, 0.125, 2 ** -10]) {
		const { table: found } = E.textRuleTable(magicLayout([], 'ab'), scaled(factor));
		const [, n] = found.uni.find(([token]) => token === `ab${SEPARATOR}t0`);
		assert.equal(n / factor, 2, `counts times ${factor}`);
	}
});

check('a fallback whose every context has its own rule types nothing', () => {
	// 0.3 - 0.1 - 0.2 leaves a rounding, and a text not there leaves 0.
	const rules = [
		{ after: 'a', types: 'x' },
		{ after: 'b', types: 'x' }
	];
	const tokens = (cd, trigrams) =>
		E.textRuleTable(magicLayout(rules, 'cd'), {
			chars: { a: 1, b: 1, c: 1, d: 1 },
			bigrams: { cd },
			trigrams
		}).tokens.size;
	assert.equal(tokens(0.1 + 0.2, { acd: 0.1, bcd: 0.2 }), 0);
	assert.equal(tokens(0.1 + 0.2, { acd: 0.2, bcd: 0.1 }), 0);
	assert.equal(tokens(0.1 + 0.2, { acd: 0.1 }), 1);
	assert.equal(tokens(0, {}), 0);
	// One in a billion is still a rounding, two are not.
	assert.equal(tokens(1e9, { acd: 1e9 - 1 }), 0);
	assert.equal(tokens(1e9, { acd: 1e9 - 2 }), 1);
});

check('no token without such a text', () => {
	const ngrams = E.ngramsFromText('bab\nbab');
	assert.equal(E.textRuleTable(layoutOf({ KeyA: 'a' }), ngrams), null);
	for (const layout of [
		magicLayout([{ after: 'a', types: 'b' }]),
		magicLayout([{ after: 'a', types: 'xyz' }]),
		// « ab » only ever follows b, which has its own rule: no fallback.
		magicLayout([{ after: 'b', types: 'x' }], 'ab')
	]) {
		const { table, tokens } = E.textRuleTable(layout, ngrams);
		assert.equal(tokens.size, 0);
		assert.equal(table, E.prepareNgrams(ngrams));
	}
});

check('the keys that type a token', () => {
	// K and L read one table; L's Shift level reads another with the same rule;
	// a Corne has no number row, so no Digit1.
	const layout = {
		id: 'keys',
		rows: { KeyA: ['a', null, null, null] },
		context: {
			KeyL: [{ magic: 'm' }, { magic: 'n' }, null, null],
			KeyK: [{ magic: 'm' }, { repeat: 1 }, null, null],
			Digit1: [{ magic: 'm' }, null, null, null]
		},
		magic: {
			m: { rules: [{ after: 'a', types: 'bc' }] },
			n: {
				rules: [
					{ after: 'a', types: 'bc' },
					{ after: 'c', types: 'ab' }
				]
			}
		}
	};
	const ngrams = E.ngramsFromText('abcabcabc');
	const keysOn = (options) =>
		[...E.textRuleTable(layout, ngrams, options).tokens.values()].map(({ keys }) => keys);
	// By code then level: Digit1, K, K's Shift, L, L's Shift.
	assert.deepEqual(keysOn(), [[0, 1, 3, 4], [4]]);
	assert.deepEqual(keysOn({ keyboard: 'corne' }), [[0, 2, 3], [3]]);
});
