// tools/test/test-metrics-words.cjs

/**
 * ==============================================================================
 * MODULE: The Typing Metrics Speak One Language
 * DESCRIPTION:
 * A speed is written with the same abbreviation everywhere in a language, and
 * words per minute never read as characters per minute.
 *
 * ROOT CAUSE ENCODED:
 * 1. Each label of the catalogue spelt the unit by itself. Russian, Ukrainian
 *    and Turkish had one abbreviation for both units, English and six others
 *    showed the French « MPM » beside a chart titled « WPM », and the German
 *    menu said « TPM ».
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');

const LOCALES = path.join(repoPaths.abs('i18n'), 'data', 'locales');
const locales = fs.readdirSync(LOCALES).filter((name) => name.endsWith('.json'));
const catalogue = (name) => JSON.parse(fs.readFileSync(path.join(LOCALES, name), 'utf8'));
// The labels that name words per minute, and those that name characters per minute.
const WORDS = ['menu.metrics.wpm_unit', 'ui_typing.h3_speed', 'ui_typing.col_wpm'];
const CHARACTERS = [
	'ui_typing.unit_cpm_burst',
	'ui_typing.unit_cpm_record',
	'ui_apps.chart_speed_by_hour'
];

assert.ok(locales.length > 20, 'every locale is read');
const wrong = [];
for (const name of locales) {
	const strings = catalogue(name);
	const words = strings['ui_typing.unit_mpm'];
	const characters = strings['ui_typing.unit_cpm'];
	if (words === characters) wrong.push(`${name}: « ${words} » is both units`);
	for (const [unit, keys] of [
		[words, WORDS],
		[characters, CHARACTERS]
	])
		for (const key of keys)
			if (!strings[key].includes(unit))
				wrong.push(`${name}: ${key} « ${strings[key]} » does not say « ${unit} »`);
}
assert.deepEqual(wrong, [], 'Units written differently from one label to the next');
console.log(`metrics-words: ${locales.length} languages, one name per unit.`);
