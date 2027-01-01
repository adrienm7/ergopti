// tools/codegen/hotstrings/codegen-quick-places.cjs

/**
 * ==============================================================================
 * MODULE: Places And Their Time Codegen
 * DESCRIPTION:
 * Writes quick_answers/places.json, the cities and countries « heure New York = »
 * knows with the time each of them keeps, and quick_answers/locales/<code>.json,
 * their names and what an hour is written with in the 21 languages.
 *
 * FEATURES & RATIONALE:
 * 1. Nobody chooses a city by hand: a capital, or a city that has a name of its own in
 *    most of the languages read (GeoNames), is one that people ask for.
 * 2. The hour of each zone is the rule that ends its file of the IANA time zone
 *    data, which has no last year. A zone that leaves its rule for a time, as Cuba in
 *    the winter of 2026, has its changes listed until it comes back to it.
 * 3. A country has the time of all its zones, or of the one CLDR calls its first. One
 *    with several and no first, as the United States, is left out: no hour is its own.
 *
 * USAGE:
 *     Unpack cldr-core, cldr-dates-full and cldr-localenames-full 49.1.0 from npm and
 *     cities15000 and alternateNamesV2 from download.geonames.org/export/dump, then
 *     node codegen-quick-places.cjs --core=<folder> --dates=<folder> --names=<folder> \
 *         --geonames=<folder> --zoneinfo=/usr/share/zoneinfo --year=<first year of the zone rules>
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const readline = require('readline');
const { execFileSync } = require('child_process');
const repoPaths = require('../../lib/repo-paths.cjs');
const { cliOption } = require('../../lib/host/cli-option.cjs');
const { zoneOf } = require('../../lib/hotstrings/zone-rules.cjs');

const DATA = repoPaths.abs('hotstrings.catalog', 'common/quick_answers');
const LOCALES = repoPaths.abs('i18n.package', 'locales');
const PROOF_PATH = repoPaths.abs('hotstrings', 'tests/common/unit/zone_offsets.cases.json');
const ENGLISH = 'en';
// GeoNames calls one language by another code than the app.
const GEONAMES_CODES = { nb: 'no' };
const ABBREVIATION = 'abbr';
const CAPITAL = 'PPLC';
// A city that this many of the 21 languages name, or fewer of them when it is very large.
const KNOWN = { languages: 18, people: 100000 };
const LARGE = { languages: 12, people: 1000000 };
const MINUTE = 60000;
const UTC = { key: 'UTC', zone: 'Etc/UTC' };
const HALVES = {
	am: ['am', 'morning1', 'morning2'],
	pm: ['pm', 'afternoon1', 'afternoon2', 'evening1', 'evening2']
};
const WIDTHS = ['wide', 'abbreviated', 'narrow'];
const DAYS = [-2, -1, 1, 2];
// A country's name this short is its initials.
const INITIALS = 3;
// How far apart the instants are whose offsets the test file holds, and how many.
const PROOF = { step: 61 * 24 * 60 + 7 * 60, count: 24 };

const readJson = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));
const foldOf = readJson(repoPaths.abs('ergoptia.shared', 'core/text/data/text_fold.json')).fold;
// What quick_answers/text.lua parts words at, and the signs it reads one by one: those of
// the scripts that put no space between words.
const BREAKS = /[-‑’‘'"״׳，、.:,\s]+/gu;
// The sign for a city after a name of two signs or more.
const CITY_OF = /^[\u3040-\uD7FF]{2,}市$/u;
const ALONE = /[\u3040-\uD7FF]/gu;

/** A name as the question reads it: its words without accents nor capitals. */
const folded = (name) =>
	[...name.normalize('NFC').replace(BREAKS, ' ').replace(ALONE, ' $& ')]
		.map((sign) => foldOf[sign] ?? sign.toLowerCase())
		.join('')
		.replace(/ +/g, ' ')
		.trim();

// ===========================
// ===========================
// ======= 1/ Places =======
// ===========================
// ===========================

/** The cities of GeoNames, the largest first. */
function citiesOf(folder) {
	return fs
		.readFileSync(path.join(folder, 'cities15000.txt'), 'utf8')
		.split('\n')
		.filter(Boolean)
		.map((line) => line.split('\t'))
		.map((row) => ({
			id: row[0],
			name: row[1],
			feature: row[7],
			country: row[8],
			people: Number(row[14]),
			zone: row[17]
		}))
		.sort((a, b) => b.people - a.people || Number(a.id) - Number(b.id));
}

/** The names of the cities by language, without those of the past and the nicknames. */
async function cityNamesOf(folder, cities, languages) {
	const names = new Map(cities.map(({ id }) => [id, {}]));
	const lines = readline.createInterface({
		input: fs.createReadStream(path.join(folder, 'alternateNamesV2.txt'))
	});
	for await (const line of lines) {
		const [, id, code, name, , , isColloquial, isHistoric] = line.split('\t');
		const language = GEONAMES_CODES[code] ?? code;
		if (!names.has(id) || isColloquial || isHistoric) continue;
		if (language !== ABBREVIATION && !languages.includes(language)) continue;
		// « 7th District », « User:… » are no names a question holds.
		if (!/^[\p{L}\p{M}\s.'’ʻ‑-]+(?:\s*\(.*\))?$/u.test(name)) continue;
		// « L.A. » is a sign, whose capitals say something; « St.John.s » is a slip.
		const isSign = /^(?:[A-Z]\.){2,}$/.test(name);
		if (!isSign && /\.\S/.test(name)) continue;
		(names.get(id)[isSign ? ABBREVIATION : language] ??= []).push(
			isSign ? name.replaceAll('.', '') : name.replace(/\s*\(.*\)$/, '').trim()
		);
	}
	return names;
}

/** Whether a city gives its name to its zone, « America/New_York ». */
const isNamesake = (city, names) =>
	[city.name, ...(names[ENGLISH] || [])].some(
		(name) => name.replaceAll(' ', '_') === city.zone.split('/').at(-1)
	);

/** Whether people of many countries ask for the hour of a city. */
function isAsked(city, names) {
	if (city.feature === CAPITAL || isNamesake(city, names)) return true;
	const languages = Object.keys(names).filter((code) => code !== ABBREVIATION).length;
	return [KNOWN, LARGE].some((bar) => languages >= bar.languages && city.people >= bar.people);
}

/** The zone of each country that has one time. */
function countryZones(zoneinfo, primary, zones) {
	const all = {};
	for (const line of fs.readFileSync(path.join(zoneinfo, 'zone.tab'), 'utf8').split('\n')) {
		if (!line || line.startsWith('#')) continue;
		const [country, , zone] = line.split('\t');
		(all[country] ??= []).push(zone);
	}
	const one = {};
	for (const [country, list] of Object.entries(all)) {
		const times = new Set(list.map((zone) => JSON.stringify(zones(zone))));
		if (primary[country]) one[country] = primary[country];
		else if (times.size === 1) one[country] = list[0];
	}
	return one;
}

/** The short names of the zones, « PST », « CET », by the zone that keeps that time. */
function zoneSigns(metazones, languageNames) {
	const zoneBy = Object.fromEntries(
		metazones
			.filter(({ mapZone }) => mapZone._territory === '001')
			.map(({ mapZone }) => [mapZone._other, mapZone._type])
	);
	const signs = {};
	for (const names of languageNames)
		for (const [metazone, { short = {} }] of Object.entries(names.metazone))
			for (const sign of Object.values(short))
				if (/^[A-Z]{2,5}$/.test(sign) && zoneBy[metazone])
					(signs[zoneBy[metazone]] ??= new Set()).add(sign);
	return signs;
}

// ==========================
// ==========================
// ======= 2/ Names =======
// ==========================
// ==========================

/** A list of names without those that read as one already there. */
function distinct(names) {
	const seen = new Set(['']);
	return names.filter((name) => !seen.has(folded(name)) && seen.add(folded(name)));
}

/**
 * The names of one language: how each place is shown, and what each name reads as.
 * @param {Array<[string, string[]]>} entries The names by place, the largest first.
 * @param {{names: object, index: object}} english Those of English, read with every
 *   language: what they say already is left out.
 */
function indexOf(entries, english = { names: {}, index: {} }) {
	const names = {},
		index = {};
	for (const [key, written] of entries) {
		// « Myanmar (Burma) » is never asked for with the brackets, nor « Reyk­ja­vik » with
		// the places it may be cut at.
		const list = written.map((name) =>
			name
				.replace(/\p{Cf}/gu, '')
				.replace(/\s*[（(].*$/, '')
				.replace(/ - |[’']-/g, '-')
		);
		if (list.length > 0 && list[0] !== english.names[key]) names[key] = list[0];
		// Two places of one name: the first, which is the largest.
		for (const name of list) index[folded(name)] ??= key;
	}
	// « 大阪市 », the city of Osaka, is said « 大阪 ».
	for (const [key, list] of entries)
		for (const name of list) if (CITY_OF.test(name)) index[folded(name.slice(0, -1))] ??= key;
	for (const [name, key] of Object.entries(index))
		if (english.index[name] === key) delete index[name];
	delete index[''];
	return { names, index };
}

/** « h:mm a » as ["h", ":", "mm", " ", "a"]. */
const partsOf = (pattern) => pattern.match(/([a-zA-Z])\1*|[^a-zA-Z]+/g);

/** What a language writes an hour with: its halves of the day, its days, its patterns. */
function hourWordsOf(dates) {
	const gregorian = dates.calendars.gregorian;
	const halves = (keys) =>
		distinct(
			WIDTHS.flatMap((width) =>
				keys.flatMap((key) =>
					['format', 'stand-alone'].map((form) => gregorian.dayPeriods[form][width][key])
				)
			).filter((name) => name && (name.match(/\p{L}/gu) || []).length > 1)
		);
	const patterns = gregorian.dateTimeFormats.availableFormats;
	const { am, pm } = gregorian.dayPeriods.format.abbreviated;
	return {
		am: halves(HALVES.am),
		pm: halves(HALVES.pm),
		shown: { am, pm },
		pattern: partsOf(patterns.Hm),
		half_pattern: partsOf(patterns.hm.replace(/[\u00A0\u202F]/g, ' ')),
		days: Object.fromEntries(
			DAYS.filter((day) => dates.fields.day[`relative-type-${day}`]).map((day) => [
				day,
				dates.fields.day[`relative-type-${day}`]
			])
		)
	};
}

const COMMENT =
	'Generated by codegen-quick-places.cjs from GeoNames (CC BY 4.0), the IANA time zone data and Unicode CLDR 49.1 (Unicode License V3). Never edit it by hand.';

function write(file, content) {
	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(
		file,
		JSON.stringify({ schema_version: 1, _comment: COMMENT, ...content }, null, '\t') + '\n'
	);
}

/** What the C library says of each zone at instants spread over the years, for the tests. */
function writeProof(zones, since) {
	const instants = Array.from({ length: PROOF.count }, (_, index) => since + index * PROOF.step);
	const offsets = {};
	for (const zone of zones) {
		const said = instants.map((minute) => {
			const [, sign, hours, minutes] = execFileSync('date', ['-d', `@${minute * 60}`, '+%z'], {
				env: { ...process.env, TZ: zone },
				encoding: 'utf8'
			}).match(/([+-])(\d\d)(\d\d)/);
			return (sign === '-' ? -1 : 1) * (Number(hours) * 60 + Number(minutes));
		});
		offsets[zone] = said;
	}
	write(PROOF_PATH, { instants, offsets });
}

/** The unpacked sources named on the command line. */
function sources() {
	const year = Number(cliOption('year'));
	if (!Number.isInteger(year)) throw new Error('--year= is the first year the zone rules cover');
	const folders = {};
	for (const name of ['core', 'dates', 'names', 'geonames', 'zoneinfo']) {
		folders[name] = cliOption(name);
		if (!folders[name]) throw new Error(`--${name}= names an unpacked source; see the header`);
	}
	const main = (folder, language, file) =>
		readJson(path.join(folder, 'main', language, file)).main[language];
	return {
		...folders,
		year,
		supplemental: (file) => readJson(path.join(folders.core, 'supplemental', file)).supplemental,
		datesOf: (language, file) => main(folders.dates, language, file).dates,
		territoriesOf: (language) =>
			main(folders.names, language, 'territories.json').localeDisplayNames.territories
	};
}

/** The city each zone is known by: its namesake, or its largest. */
function signersOf(cities, cityNames) {
	const signer = new Map();
	for (const city of cities)
		if (!signer.has(city.zone) || isNamesake(city, cityNames.get(city.id)))
			signer.set(city.zone, city);
	return signer;
}

/** The places people ask for: UTC, the cities, the countries that have one time. */
function placesOf({ cities, cityNames, signer, signs, countries }) {
	const places = [{ key: UTC.key, zone: UTC.zone, signs: [UTC.key, 'GMT'] }];
	const keys = new Set();
	for (const city of cities) {
		const key = `${city.name}, ${city.country}`;
		// The largest city of that name in that country.
		if (keys.has(key)) continue;
		keys.add(key);
		const own = cityNames.get(city.id)[ABBREVIATION] || [];
		const known = [
			...own.filter((name) => /^[A-Z]{2,4}$/.test(name)),
			...((signer.get(city.zone) === city && signs[city.zone]) || [])
		];
		places.push({
			key,
			zone: city.zone,
			country: city.country,
			city,
			signs: [...new Set(known)].sort()
		});
	}
	for (const [country, zone] of Object.entries(countries).sort())
		places.push({ key: country, zone, country });
	return places;
}

/** Writes the places with their zones; returns the names of these. */
function writePlaces(places, zone) {
	const names = [...new Set(places.map((place) => place.zone))].sort();
	const signed = {};
	for (const { key, signs = [] } of places) for (const sign of signs) signed[sign] ??= key;
	write(path.join(DATA, 'places.json'), {
		zones: Object.fromEntries(names.map((name) => [name, zone(name)])),
		signs: signed,
		// The zone, and the country unless the place is one.
		places: Object.fromEntries(
			places.map(({ key, zone: id, country }) => [
				key,
				country && country !== key ? [id, country] : [id]
			])
		)
	});
	return names;
}

/** The name CLDR gives the city of a zone, in the script of today: GeoNames gives Chinese two. */
function zoneCity(zone, zoneNames, language) {
	const parts = zone.split('/');
	const saidIn = (names) => parts.reduce((level, part) => level?.[part], names.zone);
	// CLDR calls some zones by an old name, « Europe/Kiev », and GeoNames then says the city.
	if (!Object.values(zoneNames).some(saidIn)) return [];
	// It leaves out a name that is the one of the zone.
	return [saidIn(zoneNames[language])?.exemplarCity ?? parts.at(-1).replaceAll('_', ' ')];
}

/** The names of a city in one language, the one shown first. */
function cityNamesIn(language, city, { cityNames, signer, zoneNames }) {
	const all = cityNames.get(city.id);
	const own = [...(all[language] || [])];
	if (language === ENGLISH) own.unshift(city.name);
	if (signer.get(city.zone) === city && isNamesake(city, all))
		own.unshift(...zoneCity(city.zone, zoneNames, language));
	return own;
}

/** The names of a country in one language: « É.-U. » is read, « États-Unis » shown. */
function countryNamesIn(territories, country) {
	const forms = ['-alt-short', '', '-alt-variant'].map((form) => territories[country + form]);
	const isInitials = (name) => name.length <= INITIALS || name.includes('.');
	return forms.filter(Boolean).sort((a, b) => isInitials(a) - isInitials(b));
}

/** Writes how each language names the places and says the hour. */
function writeNames(places, languages, from) {
	const countries = [...new Set(places.map(({ country }) => country).filter(Boolean))].sort();
	const isPlace = new Set(places.map(({ key }) => key));
	const namesIn = (language, english) => {
		const territories = from.territoriesOf(language);
		const cities = places.filter(({ city }) => city);
		const { names, index } = indexOf(
			[
				...cities.map(({ key, city }) => [key, cityNamesIn(language, city, from)]),
				...countries.map((country) => [country, countryNamesIn(territories, country)])
			],
			english
		);
		// A country with several hours is named, and answers nothing.
		const found = Object.entries(index).filter(([, key]) => isPlace.has(key));
		return { names, index: Object.fromEntries(found) };
	};
	const english = namesIn(ENGLISH);
	for (const language of languages)
		write(path.join(DATA, 'locales', `${language}.json`), {
			hours: hourWordsOf({
				calendars: from.datesOf(language, 'ca-gregorian.json').calendars,
				fields: from.datesOf(language, 'dateFields.json').fields
			}),
			...(language === ENGLISH ? english : namesIn(language, english))
		});
}

async function main() {
	const from = sources();
	const languages = fs
		.readdirSync(LOCALES)
		.filter((file) => /^[a-z]{2}\.json$/.test(file))
		.map((file) => path.basename(file, '.json'));
	const since = Math.floor(Date.UTC(from.year, 0, 1) / MINUTE);
	const read = {};
	const zone = (id) => (read[id] ??= zoneOf(from.zoneinfo, id, since));

	const all = citiesOf(from.geonames);
	const cityNames = await cityNamesOf(from.geonames, all, languages);
	const cities = all.filter((city) => isAsked(city, cityNames.get(city.id)));
	const signer = signersOf(cities, cityNames);
	const zoneNames = Object.fromEntries(
		languages.map((code) => [code, from.datesOf(code, 'timeZoneNames.json').timeZoneNames])
	);
	const signs = zoneSigns(
		from.supplemental('metaZones.json').metaZones.metazones,
		Object.values(zoneNames)
	);
	const { primaryZones } = from.supplemental('primaryZones.json');
	const countries = countryZones(from.zoneinfo, primaryZones, zone);
	const places = placesOf({ cities, cityNames, signer, signs, countries });
	const zones = writePlaces(places, zone);
	writeProof(zones, since);
	writeNames(places, languages, { ...from, cityNames, signer, zoneNames });
	console.log(
		`${cities.length} cities, ${Object.keys(countries).length} countries, ${zones.length} zones, ${languages.length} languages`
	);
}

main();
