// tools/codegen/hotstrings/codegen-quick-date-cases.cjs

/**
 * ==============================================================================
 * MODULE: Drawn Questions About Days Codegen
 * DESCRIPTION:
 * Draws questions about days and asks each in every order a person types it, for the
 * ports of quick_answers/dates.lua.
 *
 * FEATURES & RATIONALE:
 * 1. The expected days come from the Date of JavaScript, and never from the rule under
 *    test: the two agree or the suite fails.
 * 2. The draw has a seed, so that the file is the same on every machine.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { drawer } = require('../../lib/hotstrings/seeded-draws.cjs');

const NAMES = repoPaths.abs('hotstrings.catalog', 'common/quick_answers/dates');
const TESTS = repoPaths.abs('hotstrings', 'tests/common/unit');
const OUT_PATH = path.join(TESTS, '_generated/quick_dates_random.cases.json');
const SEED = 20270105;
// How many dates are drawn in each language, and how far from today, in days.
const DATES = 50;
const SPREAD = 4000;
const LONGEST_SPAN = 400;
const DAY = 86_400_000;

// The orders a question is asked in: A the sooner day, B the later one, N a number of days.
const LANGUAGES = {
	fr: {
		between: [
			'B - A =',
			'A - B =',
			'combien de jours entre le A et le B =',
			'du A au B =',
			'nombre de jours du A au B =',
			'jours entre le B et le A ? ='
		],
		after: [
			'A + N jours =',
			'N jours après le A =',
			'le A + N jours =',
			'quel jour N jours après le A =',
			'après le A, N jours ='
		],
		before: ['A - N jours =', 'N jours avant le A =', 'avant le A, N jours ='],
		weekday: ['quel jour est le A =', 'A quel jour =', 'le A tombe quel jour ? =']
	},
	en: {
		between: [
			'B - A =',
			'A - B =',
			'how many days between A and B =',
			'days from A to B =',
			'between A and B, how many days ='
		],
		after: [
			'A + N days =',
			'N days after A =',
			'what day is N days after A =',
			'after A, N days ='
		],
		before: ['A - N days =', 'N days before A =', 'what date is N days before A ='],
		weekday: ['what day is A =', 'A what day =', 'A is what day of the week ? =']
	}
};

const readJson = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));
const two = (value) => String(value).padStart(2, '0');

/** The ways a person types a day: in numbers, in letters, and as computers sort it. */
function writingsOf(language, shown, day) {
	const date = new Date(day * DAY);
	const [year, month, of] = [date.getUTCFullYear(), date.getUTCMonth(), date.getUTCDate()];
	const name = shown.months[month];
	const iso = `${year}-${two(month + 1)}-${two(of)}`;
	if (language === 'en') return [`${month + 1}/${of}/${year}`, `${name} ${of}, ${year}`, iso];
	return [`${two(of)}/${two(month + 1)}/${year}`, `${of} ${name} ${year}`, iso];
}

/** A day written in full, by the pattern of its language. */
function fullDay(language, shown, day) {
	const date = new Date(day * DAY);
	const of = date.getUTCDate();
	const signs = {
		EEEE: shown.weekdays[date.getUTCDay()],
		MMMM: shown.months[date.getUTCMonth()],
		d: language === 'fr' && of === 1 ? '1er' : of,
		y: date.getUTCFullYear()
	};
	return shown.full.map((part) => signs[part] ?? part).join('');
}

function main() {
	const now = Date.parse(readJson(path.join(TESTS, 'quick_dates.cases.json')).now);
	const today = Math.floor(now / DAY);
	const draw = drawer(SEED);
	const vectors = [];
	for (const [language, orders] of Object.entries(LANGUAGES)) {
		const { shown } = readJson(path.join(NAMES, `${language}.json`));
		const say = (order, said) => order.replace(/\b[ABN]\b/g, (part) => said[part]);
		for (let index = 0; index < DATES; index++) {
			const first = today - SPREAD / 2 + draw(SPREAD);
			const count = 2 + draw(LONGEST_SPAN);
			const sooner = writingsOf(language, shown, first);
			const later = writingsOf(language, shown, first + count);
			const ask = (list, expected) =>
				vectors.push({
					language,
					typed: list.flatMap((order) =>
						sooner.map((written, way) => say(order, { A: written, B: later[way], N: count }))
					),
					expected
				});
			ask(orders.between, `${count} ${language === 'fr' ? 'jours' : 'days'}`);
			ask(orders.after, fullDay(language, shown, first + count));
			ask(orders.before, fullDay(language, shown, first - count));
			ask(orders.weekday, fullDay(language, shown, first));
		}
	}
	const description =
		'Questions drawn by codegen-quick-date-cases.cjs, at the instant of quick_dates.cases.json: every text of « typed » asks the same and has the one answer « expected ». Do not edit; run the tool.';
	fs.writeFileSync(OUT_PATH, JSON.stringify({ description, vectors }, null, '\t') + '\n');
	console.log(`${vectors.length} questions`);
}

main();
