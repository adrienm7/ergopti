// tools/codegen/hotstrings/codegen-quick-answers.cjs

/**
 * ==============================================================================
 * MODULE: Random Quick Answers Codegen
 * DESCRIPTION:
 * Writes quick_answers_random.cases.json: questions drawn from a fixed seed out of
 * the data itself, each asked in every order that keeps its meaning, with the
 * answer of a calculator that shares nothing with the ports (Lua, AutoHotkey, Java
 * and Swift), for each of them to replay.
 *
 * FEATURES & RATIONALE:
 * 1. A question is its parts: a quantity, the unit asked for, what people say
 *    around them. One case holds all its orders: they must give one answer.
 * 2. Each unit of the data is asked for at least once, by a name or a sign that no
 *    other unit has: what two units share is a choice, held by the written cases.
 * 3. The value is computed in exact fractions from the decimal texts of units.json.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { drawer } = require('../../lib/hotstrings/seeded-draws.cjs');

const PACKAGE = repoPaths.abs('hotstrings');
const DATA = repoPaths.abs('hotstrings.catalog', 'common/quick_answers');
const OUT_PATH = path.join(PACKAGE, 'tests/common/unit/_generated/quick_answers_random.cases.json');
const SEED = 20261231;
// How many questions are drawn from each unit, in each language.
const ROUNDS = 2;
// As DIGITS in quick_answers/units.lua, and the digits read past them to see a near half.
const DIGITS = 6;
const GUARD = 4;
// The bounds of an answer that is written.
const LARGEST = 1e15;
const SMALLEST = 1e-9;
// A value right on a bound is written or not by the last bits of a double.
const EDGE = 1.01;
const LANGUAGES = {
	fr: { mark: ',', link: 'en', asks: ['combien font', 'convertis', 'c’est quoi'] },
	en: { mark: '.', link: 'to', asks: ['how much is', 'convert', 'what is'] }
};

const readJson = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));

/** The fraction a JavaScript number is written as: « 1e-7 » is 1 / 10000000. */
function fractionOf(number) {
	const [digits, exponent = '0'] = String(number).split('e');
	const [whole, part = ''] = digits.split('.');
	const places = part.length - Number(exponent);
	const top = BigInt(whole + part);
	return places >= 0
		? { top, bottom: 10n ** BigInt(places) }
		: { top: top * 10n ** BigInt(-places), bottom: 1n };
}

const times = (a, b) => ({ top: a.top * b.top, bottom: a.bottom * b.bottom });
const over = (a, b) => ({ top: a.top * b.bottom, bottom: a.bottom * b.top });

/** The answer in decimal digits, or null when its rounding hangs on the last bits of a double. */
function written(value, mark) {
	const size = Number(value.top) / Number(value.bottom);
	if (size >= LARGEST || size < SMALLEST * EDGE) return null;
	const magnitude = Math.floor(Math.log10(size)) + 1;
	const places = Math.max(0, DIGITS - magnitude);
	const scale = 10n ** BigInt(places + GUARD);
	const read = (value.top * scale) / value.bottom;
	const unit = 10n ** BigInt(GUARD);
	const rest = read % unit;
	if (rest > unit / 2n - 5n && rest < unit / 2n + 5n) return null;
	const digits = String((read + unit / 2n) / unit).padStart(places + 1, '0');
	if (places === 0) return digits;
	const text = `${digits.slice(0, -places)}.${digits.slice(-places)}`.replace(/\.?0+$/, '');
	return text.replace('.', mark);
}

const folded = (name) =>
	name
		.normalize('NFD')
		.replace(/[\u0300-\u036f]/g, '')
		.toLowerCase()
		.replace(/[-’' ]+/g, ' ');

/** The names of each unit that no other unit, link or article has. */
function ownNames(units, words, language) {
	const holders = new Map();
	const hold = (name, id) => {
		const key = folded(name);
		holders.set(key, (holders.get(key) || new Set()).add(id));
	};
	for (const unit of units)
		for (const code of ['en', language]) {
			for (const name of unit.signs || []) hold(name, unit.id);
			for (const name of unit.names?.[code] || []) hold(name, unit.id);
			for (const name of readJson(
				repoPaths.abs('hotstrings.catalog', `common/locales/${code}.json`)
			).units[unit.id] || [])
				hold(name, unit.id);
		}
	// The words that multiply are the names of their numbers.
	for (const code of ['en', language])
		for (const list of Object.values(words[code]))
			for (const word of Array.isArray(list) ? list : Object.keys(list)) hold(word, 'word');
	return new Map(
		units.map((unit) => [
			unit.id,
			[...(unit.signs || []), ...(unit.names?.[language] || [])].filter(
				(name) => holders.get(folded(name)).size === 1
			)
		])
	);
}

/** Every order of the parts of a question that keeps its meaning. */
function ordersOf({ amount, from, to, ask, link }) {
	return [
		`${amount} ${from} ${link} ${to} =`,
		`${amount} ${from} ${to} =`,
		`${to} ${amount} ${from}=`,
		`${link} ${to} ${amount} ${from} =`,
		`${ask} ${amount} ${from} ${link} ${to} ? =`,
		`${ask} ${to} ${amount} ${from} =`,
		`${amount}  ${from}  ->  ${to}  =`,
		`${amount} ${from.replace(/-/g, ' ')} ${link} ${to.replace(/-/g, ' ')} =`
	];
}

function main() {
	const { units } = readJson(path.join(DATA, 'units.json'));
	const words = readJson(path.join(DATA, 'words.json')).languages;
	const draw = drawer(SEED);
	const pick = (list) => list[draw(list.length)];
	const vectors = [];
	for (const [language, { mark, link, asks }] of Object.entries(LANGUAGES)) {
		const names = ownNames(units, words, language);
		const drawn = units.filter((unit) => !unit.offset && names.get(unit.id).length > 0);
		for (const from of drawn)
			for (let round = 0; round < ROUNDS; round++) {
				const others = drawn.filter((unit) => unit.dimension === from.dimension && unit !== from);
				if (others.length === 0) continue;
				const to = pick(others);
				const number = pick([1, 2, 5, 12, 0.5, 2.5, 37.25, 640]);
				const value = over(
					times(fractionOf(number), fractionOf(from.factor)),
					fractionOf(to.factor)
				);
				const answer = written(value, mark);
				if (answer === null) continue;
				const amount = String(number).replace('.', mark);
				const parts = { amount, from: pick(names.get(from.id)), to: pick(names.get(to.id)) };
				vectors.push({
					language,
					typed: ordersOf({ ...parts, ask: pick(asks), link }),
					expected: `${answer} ${to.sign_in?.[language] || to.sign}`
				});
			}
	}
	const description =
		'Questions drawn by codegen-quick-answers.cjs: every text of « typed » asks the same and has the one answer « expected ». Do not edit; run the tool.';
	fs.writeFileSync(OUT_PATH, JSON.stringify({ description, vectors }, null, '\t') + '\n');
	console.log(`${vectors.length} questions`);
}

main();
