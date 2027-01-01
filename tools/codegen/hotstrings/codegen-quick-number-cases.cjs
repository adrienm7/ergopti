// tools/codegen/hotstrings/codegen-quick-number-cases.cjs

/**
 * ==============================================================================
 * MODULE: Drawn Questions About Numbers Codegen
 * DESCRIPTION:
 * Draws questions about numbers and asks each in every order a person types it, for the
 * ports of quick_answers/numbers.lua.
 *
 * FEATURES & RATIONALE:
 * 1. The expected answers are computed here, and never by the rule under test: the two
 *    agree or the suite fails.
 * 2. The draw has a seed, so that the file is the same on every machine.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { drawer } = require('../../lib/hotstrings/seeded-draws.cjs');

const OUT_PATH = repoPaths.abs(
	'hotstrings',
	'tests/common/unit/_generated/quick_numbers_random.cases.json'
);
const SEED = 20270106;
// How many questions of each kind are drawn in each language.
const DRAWN = 40;
const PERCENT = 100;
const LARGEST_ROMAN = 3999;
const LARGEST_WHOLE = 100_000;
const LARGEST_AMOUNT = 2000;
const MOST_PEOPLE = 12;

const ROMAN = [
	['', 'I', 'II', 'III', 'IV', 'V', 'VI', 'VII', 'VIII', 'IX'],
	['', 'X', 'XX', 'XXX', 'XL', 'L', 'LX', 'LXX', 'LXXX', 'XC'],
	['', 'C', 'CC', 'CCC', 'CD', 'D', 'DC', 'DCC', 'DCCC', 'CM'],
	['', 'M', 'MM', 'MMM']
];

// The orders a question is asked in: N a number, M another one, P a percentage, R Roman.
const LANGUAGES = {
	fr: {
		decimal: ',',
		percent: '{0} %',
		hex: ['N en hexa =', 'en hexadécimal, N =', 'convertir N en hexa ='],
		binary: ['N en binaire =', 'en binaire N ='],
		toRoman: ['N en chiffres romains =', 'en chiffres romains, N ='],
		fromRoman: ['R en chiffres arabes =', 'en chiffres arabes, R ='],
		change: ['de N à M en % =', 'en %, de N à M =', 'augmentation de N à M ='],
		share: ['N sur M en % =', 'en %, N sur M =', 'quel pourcentage de M est N ='],
		discount: ['P % de remise sur N =', 'N avec P % de remise =', 'N - remise de P % ='],
		tax: ['N HT en TTC à P % =', 'N HT en TTC, TVA P % =', 'en TTC à P %, N HT ='],
		bill: ['N pour M personnes =', 'N à partager en M =', 'addition N pour M personnes =']
	},
	en: {
		decimal: '.',
		percent: '{0}%',
		hex: ['N in hex =', 'hex of N =', 'convert N to hexadecimal ='],
		binary: ['N in binary =', 'convert N to binary ='],
		toRoman: ['N in roman numerals =', 'convert N to roman numerals ='],
		fromRoman: ['R in arabic numerals =', 'R roman to decimal ='],
		change: ['from N to M in % =', 'percent change from N to M ='],
		share: ['N of M in % =', 'N is what percent of M =', 'what percent of M is N ='],
		discount: ['P% off N =', 'N with P% off =', 'N minus P% discount ='],
		tax: ['N plus P% VAT =', 'add P% VAT to N ='],
		bill: ['N split by M people =', 'split N between M people =', 'N for M people =']
	}
};

/** A value with two decimals at most; an amount has the two once there is one. */
function written(value, decimal, isAmount) {
	const text = (Math.round(value * PERCENT) / PERCENT).toFixed(2);
	const short = text.endsWith('.00') ? text.slice(0, -3) : isAmount ? text : text.replace(/0$/, '');
	return short.replace('.', decimal).replace('-', '−');
}

const toRoman = (number) =>
	[...String(number)].map((digit, at, all) => ROMAN[all.length - 1 - at][Number(digit)]).join('');

/** Whether rounding two ways gives one answer: a half is a matter of bits. */
const isSure = (value) => Math.abs(((Math.abs(value) * PERCENT) % 1) - 0.5) > 1e-6;

function main() {
	const draw = drawer(SEED);
	const vectors = [];
	for (const [language, { decimal, percent, ...orders }] of Object.entries(LANGUAGES)) {
		const ask = (list, said, expected) =>
			vectors.push({
				language,
				typed: list.map((order) => order.replace(/\b[NMPR]\b/g, (part) => said[part])),
				expected
			});
		const askValue = (list, said, value, write) => isSure(value) && ask(list, said, write(value));
		const amount = (value) => written(value, decimal, true);
		const share = (value) => percent.replace('{0}', written(value, decimal));
		for (let index = 0; index < DRAWN; index++) {
			const whole = 1 + draw(LARGEST_WHOLE);
			const roman = 1 + draw(LARGEST_ROMAN);
			const [first, second] = [1 + draw(LARGEST_AMOUNT), 1 + draw(LARGEST_AMOUNT)];
			const rate = 1 + draw(PERCENT - 1);
			const people = 2 + draw(MOST_PEOPLE - 1);
			ask(orders.hex, { N: whole }, `0x${whole.toString(16).toUpperCase()}`);
			ask(orders.binary, { N: whole }, `0b${whole.toString(2)}`);
			ask(orders.toRoman, { N: roman }, toRoman(roman));
			ask(orders.fromRoman, { R: toRoman(roman) }, String(roman));
			askValue(
				orders.change,
				{ N: first, M: second },
				((second - first) / first) * PERCENT,
				(value) => (value > 0 ? '+' : '') + share(value)
			);
			askValue(orders.share, { N: first, M: second }, (first / second) * PERCENT, share);
			askValue(orders.discount, { N: first, P: rate }, first * (1 - rate / PERCENT), amount);
			askValue(orders.tax, { N: first, P: rate }, first * (1 + rate / PERCENT), amount);
			askValue(orders.bill, { N: first, M: people }, first / people, amount);
		}
	}
	const description =
		'Questions drawn by codegen-quick-number-cases.cjs: every text of « typed » asks the same and has the one answer « expected ». Do not edit; run the tool.';
	fs.writeFileSync(OUT_PATH, JSON.stringify({ description, vectors }, null, '\t') + '\n');
	console.log(`${vectors.length} questions`);
}

main();
