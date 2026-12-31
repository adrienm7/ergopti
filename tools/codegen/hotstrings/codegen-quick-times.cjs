// tools/codegen/hotstrings/codegen-quick-times.cjs

/**
 * ==============================================================================
 * MODULE: Random Hours Codegen
 * DESCRIPTION:
 * Writes quick_times_random.cases.json: hours of one city asked in another, drawn
 * from a fixed seed, each in every order that keeps its meaning, with the answer of
 * the clock of JavaScript, for every port of the quick answers to replay.
 *
 * FEATURES & RATIONALE:
 * 1. One case holds all its orders: they must give one answer.
 * 2. The hours come from Intl, which shares nothing with the rules the app ships.
 * 3. The cities keep a time that no recent law changed: an older Node writes the
 *    same file.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { drawer } = require('../../lib/hotstrings/seeded-draws.cjs');

const DATA = repoPaths.abs('hotstrings.catalog', 'common/quick_answers');
const TESTS = repoPaths.abs('hotstrings', 'tests/common/unit');
const OUT_PATH = path.join(TESTS, '_generated/quick_times_random.cases.json');
const SEED = 20261231;
// How many pairs are drawn in each language.
const PAIRS = 60;
const MINUTE = 60_000;
const DAY = 1440;
const CITIES = [
	'Paris, FR',
	'London, GB',
	'New York City, US',
	'Los Angeles, US',
	'Chicago, US',
	'Tokyo, JP',
	'Seoul, KR',
	'Beijing, CN',
	'Singapore, SG',
	'Bangkok, TH',
	'Mumbai, IN',
	'Dubai, AE',
	'Berlin, DE',
	'Madrid, ES',
	'Rome, IT',
	'Athens, GR',
	'Helsinki, FI',
	'Nairobi, KE',
	'Johannesburg, ZA',
	'Lagos, NG',
	'Sydney, AU',
	'Auckland, NZ',
	'Montréal, CA',
	'Lima, PE',
	'Bogotá, CO'
];

// The orders a question is asked in, by language: H an hour, A its city, B the other one.
const LANGUAGES = {
	fr: {
		orders: [
			'H A à B =',
			'H à A à B =',
			'H A B =',
			'à B H A =',
			'H à A, quelle heure à B =',
			'quelle heure à B quand il est H à A ? =',
			'quand il est H à A quelle heure est-il à B =',
			'H A -> B =',
			'heure B H A=',
			'combien de H A à B =',
			'H heure de A en heure de B ='
		],
		hour: (hour, minute) => `${hour} h${minute ? ` ${minute}` : ''}`
	},
	en: {
		orders: [
			'H A to B =',
			'H in A to B =',
			'H A B =',
			'to B H A =',
			'H in A, what time in B =',
			'what time is it in B when it is H in A ? =',
			'when it is H in A what time is it in B =',
			'H A -> B =',
			'H A time in B time='
		],
		hour: (hour, minute) => `${hour}:${String(minute).padStart(2, '0')}`
	}
};

const readJson = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));

/** Minutes since 1970 on the wall of a zone at an instant. */
function wallOf(zone, instant) {
	const parts = new Intl.DateTimeFormat('en-GB', {
		timeZone: zone,
		year: 'numeric',
		month: 'numeric',
		day: 'numeric',
		hour: 'numeric',
		minute: 'numeric',
		hourCycle: 'h23'
	}).formatToParts(instant * MINUTE);
	const part = (type) => Number(parts.find((one) => one.type === type).value);
	return (
		Date.UTC(part('year'), part('month') - 1, part('day'), part('hour'), part('minute')) / MINUTE
	);
}

function main() {
	const { places } = readJson(path.join(DATA, 'places.json'));
	const now = Date.parse(readJson(path.join(TESTS, 'quick_times.cases.json')).now) / MINUTE;
	const draw = drawer(SEED);
	const pick = (list) => list[draw(list.length)];
	const english = readJson(path.join(DATA, 'locales/en.json')).names;
	const vectors = [];
	for (const [language, { orders, hour }] of Object.entries(LANGUAGES)) {
		const { names, hours } = readJson(path.join(DATA, `locales/${language}.json`));
		for (let pair = 0; pair < PAIRS; pair++) {
			const from = pick(CITIES);
			const to = pick(CITIES.filter((city) => city !== from));
			const typed = { hour: draw(24), minute: pick([0, 0, 15, 30, 45]) };
			const zone = places[from][0];
			const today = Math.floor(wallOf(zone, now) / DAY);
			const wall = today * DAY + typed.hour * 60 + typed.minute;
			// No clock changes near this day.
			const instant = now + wall - wallOf(zone, now);
			const there = wallOf(places[to][0], instant);
			const days = Math.floor(there / DAY) - today;
			const clock = new Date(there * MINUTE).toISOString().slice(11, 16);
			const said = {
				H: hour(typed.hour, typed.minute),
				A: names[from] ?? english[from],
				B: names[to] ?? english[to]
			};
			vectors.push({
				language,
				typed: orders.map((order) => order.replace(/\b[HAB]\b/g, (part) => said[part])),
				expected: clock + (days === 0 ? '' : ` (${hours.days[days]})`)
			});
		}
	}
	const description =
		'Questions drawn by codegen-quick-times.cjs, at the instant of quick_times.cases.json: every text of « typed » asks the same and has the one answer « expected ». Do not edit; run the tool.';
	fs.writeFileSync(OUT_PATH, JSON.stringify({ description, vectors }, null, '\t') + '\n');
	console.log(`${vectors.length} questions`);
}

main();
