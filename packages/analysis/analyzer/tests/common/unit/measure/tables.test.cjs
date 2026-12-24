// packages/analysis/analyzer/tests/common/unit/measure/tables.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis N-gram Tables
 * DESCRIPTION:
 * The count tables the layout analysis reads: those of a text, those of the
 * keystats store, and what is refused of either. A text's tables are compared
 * with every window of one, two and three characters read one by one.
 *
 * WHAT IS CHECKED:
 * 1. ngramsFromText on random texts of letters, astral characters, line
 *    breaks and tabs: the main tables hold the n-grams of each line, `breaks`
 *    those of the whole text that hold a break, each counted once.
 * 2. prepareNgrams: entries, totals, optional tables, kept once per input,
 *    and every malformed table refused with its message.
 * 3. ngramsFromKeystats: markers and control characters skipped, breaks kept
 *    apart, `final` converted alike, malformed payloads refused.
 * 4. Tables too large for exact sums, or fractional, measure the same shares.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('measure: tables');
const { engine: E } = loadAnalysis();

const FAMILIES = ['chars', 'bigrams', 'trigrams'];
const TEXTS = 60;
const TEXT_LENGTH = 40;
const ALPHABET = ['a', 'b', '𝄞', ' ', '\n', '\t', '\r', '\r\n'];

// ==============================
// ======= 1/ From a text =======
// ==============================

/** Every window of 1, 2 and 3 characters of a list of characters that `keep` accepts. */
function windows(chars, keep, into) {
	FAMILIES.forEach((family, i) => {
		const size = i + 1;
		for (let at = 0; at + size <= chars.length; at++) {
			const window = chars.slice(at, at + size);
			if (!keep(window)) continue;
			const gram = window.join('');
			into[family][gram] = (into[family][gram] || 0) + 1;
		}
	});
}

const emptyTables = () => ({ chars: {}, bigrams: {}, trigrams: {} });

/** What ngramsFromText documents, read window by window. */
function countText(text) {
	const isBreak = (c) => c === '\n' || c === '\t';
	const chars = Array.from(text.split('\r\n').join('\n').split('\r').join('\n'));
	const out = emptyTables();
	windows(chars, (window) => !window.some(isBreak), out);
	out.breaks = emptyTables();
	windows(chars, (window) => window.some(isBreak), out.breaks);
	return out;
}

check('a text of every kind of break', () => {
	assert.deepEqual(E.ngramsFromText('ab\r\nc\tab'), {
		chars: { a: 2, b: 2, c: 1 },
		bigrams: { ab: 2 },
		trigrams: {},
		breaks: {
			chars: { '\n': 1, '\t': 1 },
			bigrams: { 'b\n': 1, '\nc': 1, 'c\t': 1, '\ta': 1 },
			trigrams: { 'ab\n': 1, 'b\nc': 1, '\nc\t': 1, 'c\ta': 1, '\tab': 1 }
		}
	});
});

check('random texts, window by window', () => {
	let state = 7;
	const random = (limit) => {
		state = (Math.imul(state, 1103515245) + 12345) & 0x7fffffff;
		return Math.floor((state / 0x80000000) * limit);
	};
	for (let i = 0; i < TEXTS; i++) {
		let text = '';
		for (let j = random(TEXT_LENGTH); j > 0; j--) text += ALPHABET[random(ALPHABET.length)];
		assert.deepEqual(E.ngramsFromText(text), countText(text), JSON.stringify(text));
	}
});

// ============================
// ======= 2/ Prepared =======
// ============================

check('prepareNgrams splits each table into entries', () => {
	const counts = {
		chars: { a: 3, '𝄞': 2, x: 0, y: -1 },
		bigrams: { 'a𝄞': 2, xx: 0 },
		trigrams: { 'a𝄞a': 1, aaa: -2 }
	};
	const prepared = E.prepareNgrams(counts);
	assert.deepEqual(prepared, {
		prepared: true,
		uni: [
			['a', 3],
			['𝄞', 2]
		],
		bi: [['a', '𝄞', 2]],
		tri: [['a', '𝄞', 'a', 1]],
		breaks: null,
		analysers: null,
		references: null,
		totalChars: 5
	});
	// Split once: the same counts give the same table, and a table itself.
	assert.equal(E.prepareNgrams(counts), prepared);
	assert.equal(E.prepareNgrams(prepared), prepared);
	assert.deepEqual(E.prepareNgrams({ chars: {}, bigrams: {} }).tri, []);
});

check('prepareNgrams keeps the optional tables', () => {
	const analysers = { any: 1 };
	const references = { any: 2 };
	const breaks = { chars: { '\n': 2, '\t': 1 }, bigrams: { 'a\n': 2 }, trigrams: { 'a\nb': 1 } };
	const prepared = E.prepareNgrams({ chars: { a: 2 }, bigrams: {}, analysers, references, breaks });
	assert.equal(prepared.analysers, analysers);
	assert.equal(prepared.references, references);
	assert.deepEqual(prepared.breaks, {
		uni: [
			['\n', 2],
			['\t', 1]
		],
		bi: [['a', '\n', 2]],
		tri: [['a', '\n', 'b', 1]]
	});
	// The breaks are not among the characters every analysis counts.
	assert.equal(prepared.totalChars, 2);
	const pairsOnly = { chars: {}, bigrams: {}, breaks: { chars: {}, bigrams: {} } };
	assert.deepEqual(E.prepareNgrams(pairsOnly).breaks.tri, []);
});

check('prepareNgrams refuses a malformed table', () => {
	const refused = (counts, message) =>
		assert.throws(() => E.prepareNgrams(counts), { name: 'Error', message });
	const needs = 'layout_analysis: n-grams need chars and bigrams';
	for (const counts of [undefined, null, {}, { chars: {} }, { bigrams: {} }])
		refused(counts, needs);
	const good = { chars: { a: 1 }, bigrams: {} };
	refused({ ...good, chars: { ab: 1 } }, 'layout_analysis: "ab" is not a 1-gram');
	refused({ ...good, bigrams: { a: 1 } }, 'layout_analysis: "a" is not a 2-gram');
	refused({ ...good, trigrams: { ab: 0 } }, 'layout_analysis: "ab" is not a 3-gram');
	for (const value of [null, 'text', 3]) {
		refused({ ...good, analysers: value }, 'layout_analysis: analysers must be an object');
		refused({ ...good, references: value }, 'layout_analysis: references must be an object');
	}
	for (const breaks of [null, {}, { chars: {} }, { bigrams: {} }])
		refused({ ...good, breaks }, 'layout_analysis: breaks need chars and bigrams');
	refused(
		{ ...good, breaks: { chars: { '\n': 1, '\r': 1 }, bigrams: {} } },
		'layout_analysis: breaks count "\\r"'
	);
	refused(
		{ ...good, breaks: { chars: {}, bigrams: {}, trigrams: { '\n': 1 } } },
		'layout_analysis: "\n" is not a 3-gram'
	);
});

// ==============================
// ======= 3/ Keystats =======
// ==============================

/** A key reader for these tests: tokens apart by « | ». */
const tokenize = (key) => key.split('|');

check('the keystats tables: markers and controls out, breaks apart', () => {
	const payload = {
		chars: {
			a: 5,
			'𝄞': 2,
			' ': 3,
			'\n': 4,
			'\t': 1,
			'\u00a0': 6,
			'~': 7,
			// Left out: a marker, the control characters' bounds, no count.
			'[BS]': 100,
			'\u0000': 200,
			'\u0008': 400,
			'\u001b': 800,
			'\u001f': 1600,
			'\u007f': 3200,
			'\u009f': 6400,
			b: 0,
			c: -5
		},
		bigrams: {
			'a|𝄞': 2,
			'a|\n': 3,
			'[BS]|a': 9,
			'a|\u001b': 9,
			// The wrong number of tokens for its family.
			a: 9,
			'a|a|a': 9
		},
		trigrams: { 'a|a|𝄞': 1, '\t|a|a': 2, 'a|a': 9, 'a|[LEFT]|a': 9 }
	};
	assert.deepEqual(E.ngramsFromKeystats(payload, tokenize), {
		chars: { a: 5, '𝄞': 2, ' ': 3, '\u00a0': 6, '~': 7 },
		bigrams: { 'a𝄞': 2 },
		trigrams: { 'aa𝄞': 1 },
		breaks: {
			chars: { '\n': 4, '\t': 1 },
			bigrams: { 'a\n': 3 },
			trigrams: { '\taa': 2 }
		},
		// The characters alone, the breaks among them.
		total: 5 + 2 + 3 + 4 + 1 + 6 + 7,
		skipped: 100 + 200 + 400 + 800 + 1600 + 3200 + 6400
	});
});

check('two stored keys of one text add up, in the final text too', () => {
	// The store's escape: « [[ » and a one-character reading of the same sign.
	const escaped = (key) => (key === '[[' ? ['['] : [key]);
	const final = { chars: { x: 1 }, bigrams: {} };
	const out = E.ngramsFromKeystats(
		{ chars: { '[[': 2, '[': 3 }, bigrams: {}, trigrams: undefined, final },
		escaped
	);
	assert.deepEqual(out.chars, { '[': 5 });
	assert.deepEqual(out.final, {
		chars: { x: 1 },
		bigrams: {},
		trigrams: {},
		breaks: emptyTables(),
		total: 1,
		skipped: 0
	});
	assert.equal('final' in E.ngramsFromKeystats({ chars: {}, bigrams: {} }, tokenize), false);
});

check('the keystats refusals', () => {
	const refused = (payload, reader, message) =>
		assert.throws(() => E.ngramsFromKeystats(payload, reader), { name: 'Error', message });
	const good = { chars: { a: 1 }, bigrams: {} };
	refused(good, undefined, 'layout_analysis: keystats n-grams need the key reader');
	for (const payload of [undefined, null, {}, { chars: {} }, { bigrams: {} }])
		refused(payload, tokenize, 'layout_analysis: the keystats tables need chars and bigrams');
	refused(
		{ ...good, final: { chars: {} } },
		tokenize,
		'layout_analysis: the keystats final text need chars and bigrams'
	);
	for (const count of ['3', Number.NaN, Number.POSITIVE_INFINITY, null])
		refused(
			{ ...good, bigrams: { 'a|"': count } },
			tokenize,
			'layout_analysis: the keystats count of "a|\\"" is no number'
		);
});

// =============================
// ======= 4/ Any counts =======
// =============================

check('the shares do not depend on the size of the counts', () => {
	// Nothing in a share depends on how often the corpus is repeated: whole
	// counts, sums beyond the exact integers, and fractions must agree.
	const rows = {};
	for (const letter of 'asdfewrjkluioc')
		rows[`Key${letter.toUpperCase()}`] = [letter, null, null, null];
	rows.Space = [' ', null, null, null];
	const layout = { id: 'sizes', rows };
	const ngrams = E.ngramsFromText(
		'the lads used a wide red wool sack\nfour jokes were said as we rowed'
	);
	const reference = E.measure(layout, ngrams);
	const bySize = (factor) => {
		const scaled = {};
		for (const family of FAMILIES) {
			scaled[family] = {};
			for (const [gram, n] of Object.entries(ngrams[family])) scaled[family][gram] = n * factor;
		}
		return E.measure(layout, scaled);
	};
	for (const factor of [2 ** 40, 2 ** 52, 1 / 3, 1e-9]) {
		const result = bySize(factor);
		for (const [id, value] of Object.entries(reference.metrics))
			assert.ok(
				Math.abs(result.metrics[id] - value) <= 1e-9 * Math.max(1, Math.abs(value)),
				`${id} at ${factor}: ${result.metrics[id]} != ${value}`
			);
	}
});
