// tools/test/analyzer-formats/layout_formats.read_kawalyzer.test.cjs

/**
 * ==============================================================================
 * MODULE: Reading Kawalyzer Replacements
 * DESCRIPTION:
 * Which Clever Keys rules a magic table holds, and why the others stay out.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');

const F = load('layout_formats.js', 'LAYOUT_FORMATS');

const rules = (essential, optional) => {
	const json = {};
	if (essential) json.essentialCorrections = essential;
	if (optional) json.optionalCorrections = optional;
	return json;
};
const rule = (keys, text, extra) => ({ keys, text, ...extra });
const long = 'x'.repeat(256);

// ====================================
// ======= 1/ Magic rules =============
// ====================================

/** The rules a magic table holds. */
function magicRules() {
	const read = F.fromKawalyzerRules(
		JSON.stringify(
			rules(
				[
					rule('#', 'the'),
					rule('i#', 'ion'),
					rule('qu#', 'quand'),
					rule('z#', `z${long}`),
					rule('y#', 'y𝕒', { allowedBefore: [], allowedAfter: [], noLetterBefore: 'no' })
				],
				[rule('e#', 'est')]
			)
		)
	);
	assert.equal(read.format, 'kawalyzer_rules');
	assert.equal(read.fallback, 'the');
	assert.deepStrictEqual(read.rules, [
		{ after: 'i', types: 'on' },
		{ after: 'qu', types: 'and' },
		{ after: 'z', types: long },
		{ after: 'y', types: '𝕒' },
		{ after: 'e', types: 'st' }
	]);
	assert.deepStrictEqual(read.unmapped, []);
}

// ====================================
// ======= 2/ Left out ================
// ====================================

/** Why the other rules stay out. */
function leftOut() {
	// Every other rule stays out, with its reason.
	const cases = [
		['kawalyzer_not_magic', rule('ab', 'abc')],
		['kawalyzer_not_magic', rule('', 'abc')],
		['kawalyzer_not_magic', rule('##', '#c')],
		['kawalyzer_not_magic', rule('$#', '$c')],
		['kawalyzer_not_magic', rule('*#', '*c')],
		['kawalyzer_not_magic', rule('ab#', 'acd')],
		['kawalyzer_not_magic', rule('ab#', 'a')],
		['kawalyzer_not_magic', rule('ab#', 'ab')],
		['kawalyzer_long_output', rule('a#', `a${long}y`)],
		['kawalyzer_long_context', rule('abc#', 'abcd')],
		['kawalyzer_condition', rule('a#', 'ab', { noLetterBefore: true })],
		['kawalyzer_condition', rule('a#', 'ab', { noLetterAfter: true })],
		['kawalyzer_condition', rule('a#', 'ab', { allowedBefore: ['x'] })],
		['kawalyzer_condition', rule('a#', 'ab', { allowedAfter: ['x'] })]
	];
	for (const [reason, one] of cases) {
		const got = F.fromKawalyzerRules(rules(null, [one]));
		assert.deepStrictEqual(
			[got.rules, got.fallback, got.unmapped],
			[[], null, [{ text: one.text, keys: one.keys, reason }]],
			JSON.stringify(one).slice(0, 60)
		);
	}

	// The first rule of a context keeps it, the fallback too.
	const twice = F.fromKawalyzerRules(
		rules([rule('#', 'a'), rule('b#', 'bc'), rule('#', 'd'), rule('b#', 'be'), rule('c#', 'cd')])
	);
	assert.equal(twice.fallback, 'a');
	assert.deepStrictEqual(twice.rules, [
		{ after: 'b', types: 'c' },
		{ after: 'c', types: 'd' }
	]);
	assert.deepStrictEqual(
		twice.unmapped.map((item) => [item.text, item.reason]),
		[
			['d', 'kawalyzer_duplicate'],
			['be', 'kawalyzer_duplicate']
		]
	);
}

// ====================================
// ======= 3/ Refusals ================
// ====================================

/** Documents and rules that are refused. */
function damaged() {
	// A document that is not a replacements file.
	const array = Object.assign([], { essentialCorrections: [] });
	const callable = Object.assign(() => {}, { essentialCorrections: [] });
	for (const input of ['null', '[]', '3', '{}', {}, array, callable])
		assert.throws(
			() => F.fromKawalyzerRules(input),
			{
				code: 'format_invalid',
				detail: 'kawalyzer: no essentialCorrections nor optionalCorrections'
			},
			String(input)
		);
	assert.throws(() => F.fromKawalyzerRules('{'), { code: 'format_syntax' });
	assert.throws(() => F.fromKawalyzerRules({ optionalCorrections: {} }), {
		code: 'format_invalid',
		detail: 'kawalyzer optionalCorrections is not a list'
	});
	const fn = Object.assign(() => {}, rule('a#', 'ab'));
	for (const bad of [
		null,
		'a#',
		fn,
		{ keys: 'a#' },
		rule('a#', ''),
		rule('a#', ['a']),
		rule(['a'], 'ab')
	])
		assert.throws(
			() => F.fromKawalyzerRules(rules([rule('#', 'x'), bad])),
			{ code: 'format_invalid', detail: 'kawalyzer essentialCorrections[1]' },
			String(JSON.stringify(bad))
		);

	const two = F.fromKawalyzerRules(rules([rule('qu#', 'que'), rule('qu#', 'qui')]));
	assert.deepStrictEqual(two.rules, [{ after: 'qu', types: 'e' }]);
	assert.equal(two.unmapped[0]?.reason, 'kawalyzer_duplicate');
}

module.exports = async () => {
	magicRules();
	leftOut();
	damaged();
};
