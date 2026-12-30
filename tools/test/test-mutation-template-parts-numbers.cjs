// tools/test/test-mutation-template-parts-numbers.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Template Numbers Behavior
 * DESCRIPTION:
 * What hotstring_template_numbers.js answers when it reads a number a person
 * wrote, writes it with the separators of a language, in words or in euros, and
 * what it refuses as ambiguous, malformed or too long.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert');
const fs = require('node:fs');
const { shared } = require('../lib/paths.cjs');
const { loadScript } = require('./lib/mutation-template-parts-load.cjs');

const NUMBERS = loadScript('hotstring_template_numbers.js', 'HOTSTRING_TEMPLATE_NUMBERS');
const registry = JSON.parse(
	fs.readFileSync(shared('hotstrings/data/template_variables.json'), 'utf8')
);
const numbers = NUMBERS.create(registry);
const { filters } = numbers;
assert.ok(Object.isFrozen(NUMBERS) && Object.isFrozen(numbers) && Object.isFrozen(filters));

const NARROW = '\u202f';
const refusal = (reason) => ({ reason });
const BAD = refusal('bad_number');
const AMBIGUOUS = refusal('ambiguous_number');
const TOO_LONG = refusal('number_out_of_range');

const write = (value, filter = {}, lang = 'en', mark = null) =>
	filters.number(filter, value, { lang, mark });
const spoken = (value, lang = 'fr', filter = {}, mark = null) =>
	filters.number_words(filter, value, { lang, mark });
const amount = (value, lang = 'fr', filter = {}, mark = null) =>
	filters.amount_words(filter, value, { lang, mark });
const each = (run, cases) => {
	for (const [input, expected] of cases)
		assert.deepStrictEqual(run(input), expected, `number ${JSON.stringify(input)}`);
};

/** What is read as a number, and what is refused. */
function reading() {
	each(write, [
		['0', '0'],
		['9', '9'],
		['007', '7'],
		['000', '0'],
		[' \t5\r\n', '5'],
		['-5', '-5'],
		['−5', '-5'],
		['+5', '5'],
		['- 5', '-5'],
		['-0', '0'],
		['-0,00', '0.00'],
		['-0.5', '-0.5'],
		['1.5', '1.5'],
		['1,5', '1.5'],
		['0,123', '0.123'],
		['01,234', '1.234'],
		['1234,567', '1,234.567'],
		['1234.5', '1,234.5'],
		['1.234.567', '1,234,567'],
		['1,234,567', '1,234,567'],
		['1.234,5', '1,234.5'],
		['1,234.5', '1,234.5'],
		['1 234,5', '1,234.5'],
		['1 234', '1,234'],
		['12 345', '12,345'],
		['12 34 567', '1,234,567'],
		['1 23 456', '123,456'],
		['1\u00a0234\u202f567\u2009890', '1,234,567,890'],
		["1'234’567", '1,234,567']
	]);
	each(write, [
		['1,234', AMBIGUOUS],
		['1.234', AMBIGUOUS],
		['12,345', AMBIGUOUS],
		['123.456', AMBIGUOUS]
	]);
	for (const input of [
		'',
		'-',
		'--5',
		'a',
		'5a',
		'5€',
		'1/2',
		'5,',
		'.234.567',
		'1234.567.890',
		'1234 567',
		'12 34',
		'1 2 345',
		'1 2345 678',
		'1 234 56 789',
		'1 23',
		'1,234,56',
		'1.234 567',
		'12 34,5'
	])
		assert.deepStrictEqual(write(input), BAD, `refuses ${JSON.stringify(input)}`);
}

/** The pipeline or a calculation may name the decimal mark. */
function marks() {
	assert.strictEqual(write('1,234', { mark: 'comma' }), '1.234');
	assert.strictEqual(write('1,234', { mark: 'dot' }), '1,234');
	assert.strictEqual(write('1.234', { mark: 'dot' }), '1.234');
	assert.strictEqual(write('1.234', { mark: 'comma' }), '1,234');
	assert.strictEqual(write('1.234', {}, 'en', 'dot'), '1.234');
	assert.strictEqual(write('1,234', { mark: 'comma' }, 'en', 'dot'), '1.234');
	assert.deepStrictEqual(write('1.234.5', { mark: 'dot' }), BAD);
	assert.deepStrictEqual(write('1,234,5', { mark: 'comma' }), BAD);
}

/** The digits kept, the limits and the rounding of a number of decimals. */
function limitsAndRounding() {
	const { number_max_digits: digits, number_max_decimals: decimals } = registry.limits;
	const longest = '1'.repeat(digits);
	assert.strictEqual(write(longest).replace(/,/g, ''), longest);
	assert.deepStrictEqual(write(`${longest}1`), TOO_LONG);
	assert.strictEqual(write(`${'0'.repeat(digits)}1`), '1');
	const fraction = '1'.repeat(decimals);
	assert.strictEqual(write(`0.${fraction}`), `0.${fraction}`);
	assert.deepStrictEqual(write(`0.${fraction}1`), TOO_LONG);
	const at = (count) => (value) => write(value, { decimals: count });
	each(at(2), [
		['2', '2.00'],
		['1.5', '1.50'],
		['1.50', '1.50'],
		['1.0050', '1.01'],
		['1.0040', '1.00'],
		['0,005', '0.01'],
		['9,995', AMBIGUOUS],
		['9.9950', '10.00'],
		['-0.0040', '0.00'],
		['-0.0050', '-0.01'],
		['-1.25', '-1.25'],
		['x', BAD]
	]);
	each(at(1), [
		['1.45', '1.5'],
		['0.05', '0.1'],
		['-1.25', '-1.3'],
		['999.95', '1,000.0']
	]);
	each(at(0), [
		['2.5', '3'],
		['0.4', '0'],
		['7', '7']
	]);
}

/** Separators per language. */
function languages() {
	const format = (lang) => (value) => write(value, {}, lang);
	each(format('en'), [
		['123', '123'],
		['1234', '1,234'],
		['1234567.5', '1,234,567.5'],
		['-1234', '-1,234']
	]);
	each(format('fr'), [['1234567,5', `1${NARROW}234${NARROW}567,5`]]);
	each(format('de'), [['1234567,5', '1.234.567,5']]);
	each(format('es'), [
		['1234', '1234'],
		['12345', '12.345']
	]);
	each(format('hi'), [['12345678', '1,23,45,678']]);
	assert.strictEqual(write('1234', { language: 'de' }, 'en'), '1.234');
	assert.strictEqual(write('1234', {}, 'fr-BE'), `1${NARROW}234`);
	assert.strictEqual(numbers.locale('fr-CA'), registry.locales.fr);
	assert.strictEqual(numbers.locale('xx'), null);
	assert.strictEqual(numbers.locale('toString'), null);
}

/** Which words a language tag selects. */
function wordTables() {
	assert.strictEqual(numbers.wordsFor('de'), null);
	assert.strictEqual(numbers.wordsFor('constructor'), null);
	assert.strictEqual(numbers.wordsFor('en').hundred_and, false);
	assert.strictEqual(numbers.wordsFor('en-US').hundred_and, false);
	assert.strictEqual(numbers.wordsFor('en-GB').hundred_and, true);
	assert.strictEqual(numbers.wordsFor('fr-BE').tens[7], 'septante');
	assert.strictEqual(numbers.wordsFor('fr-BE').tens[8], '');
	assert.strictEqual(numbers.wordsFor('fr').tens[7], '');
	assert.deepStrictEqual(spoken('1', 'de'), refusal('unsupported_language'));
	assert.deepStrictEqual(amount('1', 'ja'), refusal('unsupported_language'));
	assert.strictEqual(spoken('2', 'fr', { language: 'en' }), 'two');
	assert.strictEqual(spoken('2', 'de', { language: 'fr' }), 'deux');
}

/** French cardinal numbers. */
function french() {
	each(spoken, [
		['0', 'zéro'],
		['1', 'un'],
		['10', 'dix'],
		['11', 'onze'],
		['16', 'seize'],
		['17', 'dix-sept'],
		['18', 'dix-huit'],
		['20', 'vingt'],
		['21', 'vingt et un'],
		['22', 'vingt-deux'],
		['31', 'trente et un'],
		['61', 'soixante et un'],
		['70', 'soixante-dix'],
		['71', 'soixante et onze'],
		['72', 'soixante-douze'],
		['77', 'soixante-dix-sept'],
		['80', 'quatre-vingts'],
		['81', 'quatre-vingt-un'],
		['90', 'quatre-vingt-dix'],
		['91', 'quatre-vingt-onze'],
		['99', 'quatre-vingt-dix-neuf'],
		['100', 'cent'],
		['101', 'cent un'],
		['180', 'cent quatre-vingts'],
		['200', 'deux cents'],
		['201', 'deux cent un'],
		['1000', 'mille'],
		['1001', 'mille un'],
		['2000', 'deux mille'],
		['80000', 'quatre-vingt mille'],
		['200000', 'deux cent mille'],
		['1000000', 'un million'],
		['80000000', 'quatre-vingts millions'],
		['200000000', 'deux cents millions'],
		['2000000000', 'deux milliards'],
		['1000000000000', 'un billion'],
		['-3', 'moins trois']
	]);
	const belgian = (value) => spoken(value, 'fr-BE');
	each(belgian, [
		['70', 'septante'],
		['71', 'septante et un'],
		['80', 'quatre-vingts'],
		['91', 'nonante et un']
	]);
	each(
		(value) => spoken(value, 'fr-CH'),
		[
			['80', 'huitante'],
			['81', 'huitante et un']
		]
	);
}

/** English cardinal numbers, with and without the British « and ». */
function english() {
	each(
		(value) => spoken(value, 'en'),
		[
			['0', 'zero'],
			['19', 'nineteen'],
			['20', 'twenty'],
			['30', 'thirty'],
			['42', 'forty-two'],
			['100', 'one hundred'],
			['101', 'one hundred one'],
			['200', 'two hundred'],
			['1001', 'one thousand one'],
			['2000000', 'two million'],
			['1000000000000', 'one trillion']
		]
	);
	each(
		(value) => spoken(value, 'en-GB'),
		[
			['5', 'five'],
			['101', 'one hundred and one'],
			['200', 'two hundred'],
			['1001', 'one thousand and one'],
			['1099', 'one thousand and ninety-nine'],
			['1100', 'one thousand one hundred'],
			['120000', 'one hundred and twenty thousand']
		]
	);
}

/** Decimals in words. */
function decimalsInWords() {
	each(spoken, [
		['1.5000', 'un virgule cinq zéro zéro zéro'],
		['0.05', 'zéro virgule zéro cinq'],
		['2.00', 'deux virgule zéro zéro'],
		['1,125', AMBIGUOUS],
		['-1.1250', 'moins un virgule un deux cinq zéro']
	]);
	assert.strictEqual(spoken('1,125', 'fr', { mark: 'comma' }), 'un virgule cent vingt-cinq');
	assert.strictEqual(spoken('1.234', 'fr', {}, 'dot'), 'un virgule deux cent trente-quatre');
	assert.strictEqual(spoken('3.14', 'en'), 'three point one four');
	assert.deepStrictEqual(spoken('€5'), BAD);
}

/** Amounts in euros. */
function euros() {
	each(amount, [
		['0', 'zéro euro'],
		['1', 'un euro'],
		['2', 'deux euros'],
		['1.01', 'un euro et un centime'],
		['2,5', 'deux euros et cinquante centimes'],
		['0,50', 'cinquante centimes'],
		['0.05', 'cinq centimes'],
		['-2,50', 'moins deux euros et cinquante centimes'],
		['1.500', AMBIGUOUS],
		['1.5000', 'un euro et cinquante centimes'],
		['1.0050', TOO_LONG],
		['2000', 'deux mille euros'],
		['1000000', "un million d'euros"],
		['2000000000', "deux milliards d'euros"],
		['1000001', 'un million un euros'],
		['€5', 'cinq euros'],
		['5€', 'cinq euros'],
		[' 5 € ', 'cinq euros'],
		['EUR 5', 'cinq euros'],
		['5 EUR', 'cinq euros'],
		['5$', BAD]
	]);
	each(
		(value) => amount(value, 'en'),
		[
			['0', 'zero euros'],
			['1', 'one euro'],
			['0.01', 'one cent'],
			['1000000.02', 'one million euros and two cents']
		]
	);
	assert.strictEqual(amount('1,23', 'fr', { mark: 'comma' }), 'un euro et vingt-trois centimes');
	assert.deepStrictEqual(amount('1,234', 'fr', {}, 'comma'), TOO_LONG);
}

reading();
marks();
limitsAndRounding();
languages();
wordTables();
french();
english();
decimalsInWords();
euros();
console.log('template numbers: reading, rounding, languages, words and euros hold');
