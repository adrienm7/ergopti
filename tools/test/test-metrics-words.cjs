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
 * 2. The finger, bigram and trigram tables wrote their column titles and their
 *    sequence kinds in French, whatever the language of the window.
 * 3. A named key (Backspace, Tab) had no finger distance once its name was in the
 *    interface language, and a key at rest read like one whose place is unknown.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('../lib/repo-paths.cjs');
const { loadMetricsTypingPage } = require('./support/metrics-apps-page.cjs');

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

// The sortable tables of a window in German, drawn on one row each.
const german = catalogue('de.json');
const page = loadMetricsTypingPage();
Object.assign(page.context._i18n_strings, german);
vm.runInContext(
	`app_state.data = {
		kc: { 0: { count: 90, time: 0 }, 38: { count: 10, time: 0 } },
		c: {}, bg: { sd: { count: 9, errors: 1 } }, tg: { sdf: { count: 5 }, sfd: { count: 5 } }
	};
	render_distance_kpi();
	render_ergo_bigram_kpi();
	render_ergo_trigram_kpi();`,
	page.context
);
const known = new Set(Object.values(german));
const TABLES = ['dist_fingers', 'ergo_bigram_table', 'ergo_trigram_table'];
for (const table of TABLES) {
	const html = page.elements.get(`${table}_container`).innerHTML;
	const titles = [...html.matchAll(/<button[^>]*class="th-sort"[^>]*>([^<]*)</g)].map((match) =>
		match[1].replace(/[\u00a0↕↑↓]/g, '').trim()
	);
	assert.ok(titles.length >= 3, `${table} shows its titles`);
	assert.deepEqual(
		titles.filter((title) => !known.has(title)),
		[],
		`${table}: titles the German catalogue does not have`
	);
}
const kinds = ['ergo_bigram_table', 'ergo_trigram_table'].flatMap((table) =>
	[
		...page.elements
			.get(`${table}_container`)
			.innerHTML.matchAll(/text-muted\);">([^<]*)<\/td><\/tr>/g)
	].map((match) => match[1])
);
assert.ok(kinds.includes(german['ui_typing.lbl_roll_in']), `kinds drawn: ${kinds.join(', ')}`);
for (const french of ['Roul. int.', 'Ciseau', 'Redirection'])
	assert.ok(!kinds.includes(french), `« ${french} » in a German window`);

// Each driver's own labels, on a layout whose home row starts with « a, i, e ».
for (const os of ['mac', 'win']) {
	page.context.window.driver_meta = { os };
	const km = vm.runInContext(
		`window.keycode_layout = name_keycode_layout({ 0: 'a', 1: 'i', 2: 'e', 14: 'o' }, window.driver_meta);
		app_state.current_tab = 'c';
		app_state.data = Object.fromEntries(Object.keys(app_state.data).map((tab) => [tab, {}]));
		app_state.data.c = Object.fromEntries(['e', 'o', '[BS]', 'ß'].map((key) => [key, { count: 1000 }]));
		render_current_tab();
		Object.fromEntries(app_state.rendered_list.map(({ key, km }) => [key, km]));`,
		page.context
	);
	assert.equal(km.e, 0, `${os}: a key at rest moves no finger`);
	assert.ok(km.o > 0, `${os}: the key above it does`);
	assert.ok(km['[BS]'] > km.o, `${os}: Backspace keeps its distance in German`);
	assert.equal(km['ß'], null, `${os}: no key types it, so its distance is unknown`);
}
console.log(`metrics-words: ${locales.length} languages, one name per unit.`);
