// packages/analysis/analyzer/tests/common/unit/reports/blend_query.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Blend And Query Gate
 * DESCRIPTION:
 * blendNgrams() mixes corpora by weight and compileQuery() reads the Comparer's
 * values query. Both are held to their documented definitions.
 *
 * WHAT IS CHECKED:
 * 1. A blend scales each part to its share of BLEND_CHARS, sums breaks and word
 *    tables, and refuses bad parts.
 * 2. A query's comparisons, words, precedence, numbers and each refusal with its
 *    code, place and token.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const { engine } = loadAnalysis();
const check = createChecks('reports: blend_query');

// =============================
// ======= 1/ Blends ===========
// =============================

// A part of 4 characters and one of 2, weighed 3 to 1: factors 187 500 and 125 000.
const FIRST = {
	chars: { a: 3, b: 1, q: 0, r: -2 },
	bigrams: { ab: 2 },
	trigrams: { aab: 1 },
	breaks: { chars: { '\n': 1 }, bigrams: { 'a\n': 1 }, trigrams: { 'ba\n': 1 } },
	words: { ab: 3, aa: 1 }
};
const SECOND = { chars: { a: 1, c: 1 }, bigrams: { ac: 1 }, trigrams: {}, words: { ac: 2 } };

check('blend: each part weighs its share of the characters', () => {
	const blend = engine.blendNgrams([
		{ ngrams: FIRST, weight: 3 },
		{ ngrams: SECOND, weight: 1 }
	]);
	assert.equal(engine.BLEND_CHARS, 1000000);
	assert.deepEqual(blend.chars, { a: 687500, b: 187500, c: 125000 });
	assert.deepEqual(blend.bigrams, { ab: 375000, ac: 125000 });
	assert.deepEqual(blend.trigrams, { aab: 187500 });
	assert.deepEqual(blend.breaks, {
		chars: { '\n': 187500 },
		bigrams: { 'a\n': 187500 },
		trigrams: { 'ba\n': 187500 }
	});
	// Word tables scale on their own totals (4 and 2 words), most frequent first.
	assert.deepEqual(Object.entries(blend.words), [
		['ab', 562500],
		['ac', 250000],
		['aa', 187500]
	]);
});

check('blend: a part of weight 0 is skipped, a part without tables is fine', () => {
	const blend = engine.blendNgrams([
		{ ngrams: { chars: { z: 1 } }, weight: 0 },
		{ ngrams: { chars: { a: 2 } }, weight: 5 }
	]);
	assert.deepEqual(blend, {
		chars: { a: 1000000 },
		bigrams: {},
		trigrams: {},
		breaks: { chars: {}, bigrams: {}, trigrams: {} },
		words: null
	});
});

check('blend: an empty word table mixes no word', () => {
	const blend = engine.blendNgrams([
		{ ngrams: { chars: { a: 1 }, words: {} }, weight: 1 },
		{ ngrams: { chars: { b: 1 }, words: { ab: 0 } }, weight: 1 }
	]);
	assert.equal(blend.words, null);
	assert.deepEqual(blend.chars, { a: 500000, b: 500000 });
});

check('blend: invalid parts are refused', () => {
	for (const parts of [undefined, {}, []])
		assert.throws(() => engine.blendNgrams(parts), {
			message: 'layout_analysis: blendNgrams needs at least one part'
		});
	for (const part of [
		null,
		{ ngrams: FIRST },
		{ ngrams: FIRST, weight: '1' },
		{ ngrams: FIRST, weight: -1 },
		{ ngrams: FIRST, weight: Number.NaN },
		{ ngrams: FIRST, weight: Infinity }
	])
		assert.throws(() => engine.blendNgrams([{ ngrams: FIRST, weight: 1 }, part]), {
			message: 'layout_analysis: a blend weight must be a number ≥ 0'
		});
	assert.throws(() => engine.blendNgrams([{ ngrams: FIRST, weight: 0 }]), {
		message: 'layout_analysis: a blend needs a weight above 0'
	});
	for (const chars of [undefined, {}, { a: 0 }, { a: -3 }])
		assert.throws(() => engine.blendNgrams([{ ngrams: { chars }, weight: 1 }]), {
			message: 'layout_analysis: a blended corpus has no characters'
		});
});

// ======================================
// ======= 2/ Values query ==============
// ======================================

const NAMES = { numbers: ['sfb', 'row1', 'roll_in2'], flags: ['complete', 'mine'] };
const holds = (text, values) => engine.compileQuery(text, NAMES)(values);

check('query: every comparison at its boundary', () => {
	// One column per operator: value below, equal to and above the bound 2.
	const table = {
		'<': [true, false, false],
		'<=': [true, true, false],
		'>': [false, false, true],
		'>=': [false, true, true],
		'=': [false, true, false],
		'==': [false, true, false],
		'!=': [true, false, true]
	};
	for (const [op, expected] of Object.entries(table))
		assert.deepEqual(
			[1, 2, 3].map((sfb) => holds(`sfb ${op} 2`, { sfb })),
			expected,
			op
		);
});

check('query: a value that is not a finite number fails every comparison', () => {
	for (const sfb of [Number.NaN, Infinity, -Infinity, undefined, '1'])
		for (const op of ['<', '>', '!='])
			assert.equal(holds(`sfb ${op} 2`, { sfb }), false, `${sfb} ${op}`);
});

check('query: a yes-or-no value is true only when true', () => {
	assert.equal(holds('complete', { complete: true }), true);
	for (const complete of [false, undefined, 1, 'yes'])
		assert.equal(holds('complete', { complete }), false, String(complete));
});

check('query: and, or, not, parentheses and precedence', () => {
	const yes = { complete: true, mine: false };
	for (const [text, expected] of [
		['complete & mine', false],
		['complete && complete', true],
		['complete and mine', false],
		['mine | complete', true],
		['mine || mine', false],
		['mine or complete', true],
		['!complete', false],
		['!!complete', true],
		['not mine', true],
		['NOT Mine AND Complete', true],
		// & binds before |.
		['complete | complete & mine', true],
		['(complete | complete) & mine', false],
		['!mine & complete', true],
		['!(mine | complete)', false],
		['mine | mine | complete', true],
		['complete & complete & mine', false]
	])
		assert.equal(holds(text, yes), expected, text);
});

check('query: numbers with a comma, a point, a sign or no integer part', () => {
	assert.equal(holds('sfb = 1,5', { sfb: 1.5 }), true);
	assert.equal(holds('sfb = ,5', { sfb: 0.5 }), true);
	assert.equal(holds('sfb = .25', { sfb: 0.25 }), true);
	assert.equal(holds('sfb = 12.75', { sfb: 12.75 }), true);
	assert.equal(holds('row1 = -1', { row1: -1 }), true);
	assert.equal(holds('row1 = −1', { row1: -1 }), true);
	assert.equal(holds('row1 = −1', { row1: 1 }), false);
	assert.equal(holds('roll_in2 > 9', { roll_in2: 10 }), true);
	assert.equal(holds('  SFB<2   ', { sfb: 1 }), true);
});

check('query: an empty query keeps everything', () => {
	for (const text of ['', '   ', '\n\t']) assert.equal(holds(text, {}), true, JSON.stringify(text));
});

/** The refusal of a query: its code, place, token and message. */
function refusal(text, code, at, token) {
	assert.throws(
		() => engine.compileQuery(text, NAMES),
		(error) => {
			assert.equal(error instanceof engine.QueryError, true);
			assert.equal(error.name, 'QueryError');
			assert.deepEqual([error.code, error.at, error.token], [code, at, token], text);
			assert.equal(error.message, token ? `${code} at ${at}: ${token}` : `${code} at ${at}`);
			return true;
		},
		text
	);
}

check('query: unread text', () => {
	refusal('sfb ~ 2', 'query_unexpected', 4, '~');
	refusal('sfb <   ~~ 2', 'query_unexpected', 8, '~~');
	refusal('#', 'query_unexpected', 0, '#');
});

check('query: an unfinished or misplaced query', () => {
	refusal('sfb < 1 &', 'query_end', 9, '');
	refusal('!', 'query_end', 1, '');
	refusal('(sfb < 1', 'query_parenthesis', 8, '');
	refusal('(sfb < 1 mine', 'query_parenthesis', 9, '');
	refusal('(mine mine', 'query_parenthesis', 6, '');
	refusal('< 1', 'query_unexpected', 0, '<');
	refusal('mine | 12', 'query_unexpected', 7, '12');
	refusal('sfb < 1 1', 'query_unexpected', 8, '1');
	refusal('mine)', 'query_unexpected', 4, ')');
});

check('query: names and what follows them', () => {
	refusal('foo < 1', 'query_unknown_name', 0, 'foo');
	refusal('mine & Bar', 'query_unknown_name', 7, 'bar');
	refusal('sfb', 'query_comparison', 3, 'sfb');
	refusal('sfb mine', 'query_comparison', 4, 'sfb');
	refusal('sfb & mine', 'query_comparison', 4, 'sfb');
	refusal('sfb < ', 'query_number', 6, 'sfb');
	refusal('sfb < mine', 'query_number', 6, 'sfb');
	refusal('sfb < (', 'query_number', 6, 'sfb');
	refusal('complete > 1', 'query_flag', 9, 'complete');
	refusal('mine != 0', 'query_flag', 5, 'mine');
});

check('query: a flag may be followed by any joining operator', () => {
	assert.equal(holds('(complete)', { complete: true }), true);
	assert.equal(holds('complete complete'.replace(' ', ' | '), { complete: true }), true);
});
