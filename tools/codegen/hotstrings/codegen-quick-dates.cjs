// tools/codegen/hotstrings/codegen-quick-dates.cjs

/**
 * ==============================================================================
 * MODULE: Names Of The Days Codegen
 * DESCRIPTION:
 * Writes quick_answers/dates/<code>.json, the names of the days, months and lengths
 * of time of « dans 3 semaines = » in the 21 languages and how each writes a day,
 * from the Unicode CLDR data.
 *
 * FEATURES & RATIONALE:
 * 1. CLDR holds every form of a name (« неделя », « недели », « недель ») and the
 *    phrase of each coming or past day, so nobody writes those by hand.
 * 2. The form a number takes (« 2 дня », « 5 дней ») is a table the engines read:
 *    the rules of the plurals repeat every hundred, and are run here only.
 *
 * USAGE:
 *     npm pack cldr-dates-full@49.1.0 cldr-units-full@49.1.0, unpack them, then
 *     node codegen-quick-dates.cjs --dates=<folder> --units=<folder>
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { cliOption } = require('../../lib/host/cli-option.cjs');

const OUT = repoPaths.abs('hotstrings.catalog', 'common/quick_answers/dates');
const LOCALES = repoPaths.abs('i18n.package', 'locales');
const WIDTHS = ['long', 'short', 'narrow'];
const NAME_WIDTHS = ['wide', 'abbreviated'];
const FORMS = ['format', 'stand-alone'];
const UNITS = ['day', 'week', 'month', 'year'];
const WEEKDAYS = ['sun', 'mon', 'tue', 'wed', 'thu', 'fri', 'sat'];
const COUNT = 'unitPattern-count-';
// « dagar », the days a person counts, where « dygn » is the one of a measure.
const KEYS = ['day-person', 'week', 'month', 'year'];
// The form a number takes repeats every hundred, from a hundred on.
const PLURALS = 200;

const readJson = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));
const plain = (text) => text.replace(/[\u00A0\u202F]/g, ' ').replace(/\p{Cf}/gu, '');

/** A name that says more than its first letter, and no number. */
const isName = (name) => (name.match(/[\p{L}\p{M}]/gu) || []).length > 1 && !/\d/.test(name);

/** « EEEE d 'de' MMMM y » as ["EEEE", " ", "d", " de ", "MMMM", " ", "y"]. */
function partsOf(pattern) {
	const parts = [];
	for (const [piece, , quoted] of plain(pattern).matchAll(/([a-zA-Z])\1*|'([^']*)'|[^a-zA-Z']+/g)) {
		const isField = /^[a-zA-Z]/.test(piece);
		const text = quoted ?? piece;
		if (!isField && parts.length > 0 && !parts.at(-1).isField) parts.at(-1).text += text;
		else parts.push({ text, isField });
	}
	return parts.map(({ text }) => text);
}

/** Each name of `lists[key]` with what `valueOf(key)` says it is. */
function named(calendar, field, valueOf) {
	const names = {};
	for (const form of FORMS)
		for (const width of NAME_WIDTHS)
			for (const [key, name] of Object.entries(calendar[field][form][width] || {}))
				if (isName(name)) names[name] ??= valueOf(key);
	return names;
}

/** « lundi prochain » as [1, 1]: the day, and the weeks it is from now. */
function weekdayPhrases(fields) {
	const phrases = {};
	WEEKDAYS.forEach((key, day) => {
		for (const width of ['', '-short'])
			for (const shift of [-1, 0, 1]) {
				const phrase = fields[key + width]?.[`relative-type-${shift}`];
				if (phrase) phrases[plain(phrase)] ??= [day, shift];
			}
	});
	return phrases;
}

/** The names of a length of time, and those that say how many: « أسبوعان », two weeks. */
function lengthsOf(units, fields) {
	const names = {};
	const spans = {};
	for (const unit of UNITS) {
		const patterns = WIDTHS.flatMap((width) =>
			[unit, `${unit}-person`].flatMap((key) =>
				Object.entries(units[width][`duration-${key}`] || {})
			)
		);
		for (const [field, text] of patterns) {
			if (field !== 'displayName' && !field.includes('count')) continue;
			const name = plain(text).replace('{0}', '').trim();
			const hasDigit = text.includes('{0}') || field === 'displayName';
			if (hasDigit) names[name] ??= unit;
			else spans[name] ??= [field.includes('count-two') ? 2 : 1, unit];
		}
		for (const time of ['future', 'past'])
			for (const [field, text] of Object.entries(fields[unit][`relativeTime-type-${time}`])) {
				// « خلال أسبوعين »: the two weeks come after the word that says when.
				const isTwo = field.endsWith('count-two') && !text.includes('{0}');
				if (isTwo) spans[plain(text).split(' ').at(-1)] ??= [2, unit];
			}
	}
	for (const name of Object.keys(names)) delete spans[name];
	return { units: names, spans };
}

/** How a number of days, weeks, months or years is written. */
function countsOf(language, units) {
	const rules = new Intl.PluralRules(language);
	const categories = rules.resolvedOptions().pluralCategories;
	const plural = Array.from({ length: PLURALS }, (_, n) => categories.indexOf(rules.select(n)));
	const forms = Object.fromEntries(
		UNITS.map((unit, index) => {
			const keys = [KEYS[index], unit].map((key) => units.long[`duration-${key}`]);
			const said = keys.find((names) => names?.[`${COUNT}other`]);
			return [
				unit,
				categories.map((category) => plain(said[COUNT + category] ?? said[`${COUNT}other`]))
			];
		})
	);
	return { plural: plural.join(''), ...forms };
}

function namesIn(language, dates, units) {
	const calendar = dates.calendars.gregorian;
	const { fields } = dates;
	const week = [-1, 1].map((shift) => plain(fields.week[`relative-type-${shift}`]));
	const phrases = weekdayPhrases(fields);
	const monday = [-1, 1].map((shift) => plain(fields.mon[`relative-type-${shift}`]));
	const days = Object.entries(fields.day).filter(([field]) => field.startsWith('relative-type-'));
	return {
		months: named(calendar, 'months', (key) => parseInt(key, 10)),
		weekdays: named(calendar, 'days', (key) => WEEKDAYS.indexOf(key)),
		weekday_phrases: phrases,
		// « 下周一 » is the Monday of the week after this one; « lundi prochain » the first to come.
		phrases_name_the_week: monday.every((phrase, index) => phrase.includes(week[index])),
		days: Object.fromEntries(
			days.map(([field, name]) => [plain(name), Number(field.replace('relative-type-', ''))])
		),
		...lengthsOf(units, fields),
		day_first: /d.*M/.test(calendar.dateTimeFormats.availableFormats.Md),
		shown: {
			full: partsOf(calendar.dateFormats.full),
			long: partsOf(calendar.dateFormats.long),
			months: Object.values(calendar.months.format.wide),
			weekdays: WEEKDAYS.map((day) => calendar.days.format.wide[day])
		},
		counts: countsOf(language, units)
	};
}

function main() {
	const folders = { dates: cliOption('dates'), units: cliOption('units') };
	if (!folders.dates || !folders.units)
		throw new Error('--dates= and --units= name the unpacked CLDR packages');
	const languages = fs
		.readdirSync(LOCALES)
		.filter((file) => /^[a-z]{2}\.json$/.test(file))
		.map((file) => path.basename(file, '.json'));
	fs.mkdirSync(OUT, { recursive: true });
	for (const language of languages) {
		const read = (folder, file) =>
			readJson(path.join(folder, 'main', language, file)).main[language];
		const gregorian = read(folders.dates, 'ca-gregorian.json').dates;
		const { fields } = read(folders.dates, 'dateFields.json').dates;
		const out = {
			schema_version: 1,
			_comment:
				'Generated by codegen-quick-dates.cjs from Unicode CLDR 49.1 (Unicode License V3). Edit quick_answers/date_words.json for a word it lacks.',
			...namesIn(language, { ...gregorian, fields }, read(folders.units, 'units.json').units)
		};
		fs.writeFileSync(path.join(OUT, `${language}.json`), JSON.stringify(out, null, '\t') + '\n');
	}
	console.log(`${languages.length} languages`);
}

main();
