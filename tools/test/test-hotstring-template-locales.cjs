// tools/test/test-hotstring-template-locales.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Template Locale Data
 * DESCRIPTION:
 * The dates and numbers a template writes in the driver language must be the
 * ones Unicode CLDR gives that language. The registry's `locales` section is
 * generated once; this gate renders it with the page's template engine and
 * compares each result with Intl.
 *
 * FEATURES & RATIONALE:
 * 1. Every date style of every language, over one day of each month and both
 *    halves of the day: a month form read in the wrong case (« декабрь » for
 *    « декабря »), a swapped day and month or a missing literal fails.
 * 2. Numbers around each grouping threshold, Indian grouping included.
 * 3. The section must equal what the generator writes, for the languages the
 *    drivers ship and no other.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert');
const fs = require('node:fs');
const { shared } = require('../lib/paths.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { loadTemplatePage } = require('./lib/hotstring-template-scripts.cjs');
const {
	templateLocales,
	driverLanguages,
	plain,
	DATE_STYLES,
	TIME_STYLES,
	LATIN_DIGITS
} = require('../lib/hotstrings/hotstring-template-locales.cjs');

const registry = JSON.parse(
	fs.readFileSync(repoPaths.abs('hotstrings.catalog', 'common', 'template_variables.json'), 'utf8')
);
const engine = loadTemplatePage().Template.create(registry);
const languages = driverLanguages();
const shipped = fs
	.readdirSync(shared('core/i18n/data/locales'))
	.filter((name) => /\.json$/.test(name));
assert.strictEqual(languages.length, shipped.length, 'one locale record per driver language');
assert.ok(languages.includes('fr') && languages.includes('ru'), 'the languages were read');
assert.deepStrictEqual(
	registry.locales,
	templateLocales(languages),
	'the locales section differs from CLDR: run npm run codegen:hotstring-template-registry'
);

/** The text of a template for a language at a moment. */
function render(template, lang, date, clipboard = '') {
	const result = engine.render(engine.compile(template), {
		os: 'linux',
		lang,
		now: {
			year: date.getFullYear(),
			month: date.getMonth() + 1,
			day: date.getDate(),
			hour: date.getHours(),
			min: date.getMinutes(),
			sec: date.getSeconds()
		},
		provider: () => clipboard
	});
	assert.ok(result.ok, `${lang} ${template}: ${result.reason}`);
	return result.ops[0].text;
}

let compared = 0;
const same = (actual, expected, what) => {
	assert.strictEqual(actual, expected, what);
	compared++;
};

const moments = [];
for (let month = 0; month < 12; month++) {
	moments.push(new Date(2026, month, month + 1, month, 5, 9));
	moments.push(new Date(2027, month, 28 - month, 12 + month, 45, 30));
}
for (const lang of languages) {
	const styled = (options) =>
		new Intl.DateTimeFormat(lang, { numberingSystem: LATIN_DIGITS, ...options });
	for (const [kind, option, styles] of [
		['date', 'dateStyle', DATE_STYLES],
		['time', 'timeStyle', TIME_STYLES]
	]) {
		for (const style of styles) {
			const reference = styled({ [option]: style });
			for (const moment of moments)
				same(
					render(`{${kind}:${style}}`, lang, moment),
					plain(reference.format(moment)),
					`${lang} ${kind} ${style} of ${moment.toISOString()}`
				);
		}
	}
	const alone = styled({ month: 'long' });
	const weekday = styled({ weekday: 'long' });
	for (const moment of moments) {
		same(render('{date:MMMM}', lang, moment), plain(alone.format(moment)), `${lang} month alone`);
		same(render('{weekday}', lang, moment), plain(weekday.format(moment)), `${lang} weekday`);
	}
	const number = new Intl.NumberFormat(lang, {
		numberingSystem: LATIN_DIGITS,
		maximumFractionDigits: 3
	});
	for (const value of [0.5, 7, 999, 1234.5, 12345, 123456, 1234567.25, 98765432101])
		same(
			render('{clipboard|number:dot}', lang, moments[0], String(value)),
			number.format(value),
			`${lang} number ${value}`
		);
}
assert.ok(compared > languages.length * 150, 'the comparison covered every language');
console.log(`hotstring template locales: ${compared} dates and numbers equal CLDR`);
