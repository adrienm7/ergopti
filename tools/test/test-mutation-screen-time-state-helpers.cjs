// tools/test/test-mutation-screen-time-state-helpers.cjs

/**
 * ==============================================================================
 * MODULE: Screen-Time Types, Durations and Dates
 * DESCRIPTION:
 * Calls the helpers of the real apps page and states which type a stored name
 * stands for, how a duration and a date are written, and how the page starts.
 *
 * FEATURES & RATIONALE:
 * 1. A user who changes language must keep the types they gave their apps.
 * 2. A figure this computer cannot measure never reads as a measured zero.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { loadMetricsAppsPage } = require('./support/metrics-apps-page.cjs');

/** A loaded page and a way to run statements in it. */
function fixture(afterScript) {
	const page = loadMetricsAppsPage('macos', afterScript);
	const run = (code) => vm.runInContext(code, page.context);
	const call = (name, ...args) => structuredClone(run(`${name}(...${JSON.stringify(args)})`));
	return { ...page, run, call };
}
const spaced = (text) => text.replace(/[\u202f\u00a0]/g, ' ');

// Every stored spelling of a preset: the system's English, the old French
// strings and the stable id itself.
const PRESETS = [
	['Productivity', 'Productivité', 'productivity'],
	['Social networking', 'Réseaux sociaux', 'social'],
	['Games', 'Jeux', 'games'],
	['Entertainment', 'Divertissement', 'entertainment'],
	['Utilities', 'Utilitaires', 'utility'],
	['Education', 'Éducation', 'education'],
	['Finance', 'Finance', 'finance'],
	['Business', 'Business', 'business'],
	['Graphics design', 'Design graphique', 'graphics_design'],
	['Photography', 'Photographie', 'photography'],
	['Video', 'Vidéo', 'video'],
	['Music', 'Musique', 'music'],
	['Medical', 'Médical', 'medical'],
	['Health fitness', 'Santé & Forme', 'health'],
	['Lifestyle', 'Style de vie', 'lifestyle'],
	['News', 'Actualités', 'news'],
	['Weather', 'Météo', 'weather'],
	['Sports', 'Sport', 'sports'],
	['Travel', 'Voyage', 'travel'],
	['Navigation', 'Navigation', 'navigation'],
	['Reference', 'Références', 'reference'],
	['Developer tools', 'Développement', 'development'],
	['Unknown', 'Général', 'general']
];
const types = fixture();
const id = (name) => types.call('categoryToId', name);
for (const [english, french, stable] of PRESETS) {
	assert.equal(id(english), stable, english);
	assert.equal(id(french), stable, french);
	assert.equal(id(stable), stable, stable);
}
for (const spelling of ['General', 'Allgemein', 'Общее', '常规', '일반'])
	assert.equal(id(spelling), 'general', spelling);
for (const custom of ['Atelier', 'toString', 'constructor', ' jeux', 'games '])
	assert.equal(id(custom), custom, custom);
for (const nothing of ['', '   ', null, undefined, 7, {}])
	assert.equal(types.run(`categoryToId(${JSON.stringify(nothing) ?? 'undefined'})`), 'utility');
// An id stays itself even where its French label is spelled the same.
assert.equal(types.call('translateCategory', 'finance'), 'Finance');
assert.equal(types.call('translateCategory', 'business'), 'Affaires');
assert.equal(types.call('translateCategory', 'navigation'), 'Navigation');
assert.equal(types.call('translateCategory', 'Games'), 'Jeux');
assert.equal(types.call('translateCategory', 'games'), 'Jeux');
assert.equal(types.call('translateCategory', 'Atelier'), 'Atelier');
assert.equal(types.call('translateCategory', ''), 'Utilitaires');
console.log('ok a stored type keeps its identity whatever wrote it');

// A label met once in another language stays its own preset afterwards.
const travelled = fixture();
travelled.run(`const french = window._i18n_strings;
	window._i18n_strings = { 'app_category.games': 'Spiele' };`);
assert.equal(travelled.call('translateCategory', 'Games'), 'Spiele');
travelled.run('window._i18n_strings = french');
assert.equal(travelled.call('translateCategory', 'Spiele'), 'Jeux');
travelled.run('window._i18n_strings = undefined');
assert.equal(travelled.call('_t', 'some.key'), 'some.key');
travelled.run('window._i18n_strings = { present: "là" }');
assert.equal(travelled.call('_t', 'present'), 'là');
assert.equal(travelled.call('_t', 'absent'), 'absent');
console.log('ok a label of another language is recognized after a change of language');

assert.throws(
	() =>
		fixture((name, context) => {
			if (name.endsWith('metrics_general_category_aliases.js'))
				context.GeneralCategoryAliases = undefined;
		}),
	/metrics_general_category_aliases\.js must load before helpers\.js/
);
console.log('ok a page without the alias data stops instead of losing types');

const seeded = fixture((name, context) => {
	if (!name.endsWith('metrics_general_category_aliases.js')) return;
	context.ManifestData = { m: 1 };
	context.UserCategories = { c: 1 };
	context.AppIcons = { i: 1 };
});
assert.deepEqual(seeded.run('[manifestData.m, userCategories.c, appIcons.i].join()'), '1,1,1');
const fresh = fixture();
assert.equal(
	fresh.run(`JSON.stringify([manifestData, userCategories, appIcons, currentSelectedDate,
		currentPeriod, currentCategoryFilter, currentWeekdayFilter, currentCompareEnabled,
		currentCountAwake])`),
	'[{},{},{},null,"week",null,null,false,false]'
);
assert.equal(
	fresh.run('JSON.stringify(METRICS_PERIOD_DAYS)'),
	'{"day":1,"week":7,"month":30,"year":365}'
);
assert.equal(fresh.run('Object.isFrozen(METRICS_PERIOD_DAYS)'), true);
console.log('ok the window opens on the last week, comparing nothing');

const kpi = (...args) => fresh.call('systemKpiReading', ...args);
assert.deepEqual(kpi(3, 'ui_apps.kpi_no_lock', 'ui_apps.kpi_no_data'), {
	value: '3',
	detail: 'aucune donnée'
});
assert.deepEqual(kpi(1, undefined, 'ui_apps.kpi_no_data'), { value: '1', detail: 'aucune donnée' });
assert.deepEqual(kpi(0, 'ui_apps.kpi_no_lock', 'ui_apps.kpi_no_data'), {
	value: '—',
	detail: 'aucun verrou détecté'
});
assert.deepEqual(kpi(0, undefined, 'ui_apps.kpi_no_data'), { value: '0', detail: '—' });
console.log('ok a zero that cannot be measured is not shown as measured');

const written = (ms) => spaced(fresh.run(`formatDuration(${JSON.stringify(ms)})`));
assert.equal(written(0), '0 min');
assert.equal(written(-5), '0 min');
assert.equal(written('abc'), '0 min');
assert.equal(written(null), '0 min');
assert.equal(written(1), '1 ms');
assert.equal(written(59000), '59 s');
assert.equal(written(60000), '1 min');
assert.equal(written(119999), '1 min');
assert.equal(written(7680000), '2 h 08');
assert.equal(written('420000'), '7 min');
assert.equal(written(4.35 * 3600000), '4 h 21', 'no minute is lost to the float');
assert.equal(fresh.run('formatDuration(60000)'), '1\u00a0min');
assert.equal(fresh.run('formatDuration(0)'), '0\u00a0min');
console.log('ok a duration is written to the minute');

const scale = (values, use) =>
	spaced(
		String(
			fresh.run(`(({ of, format, axis }) => ${use})(durationScale(${JSON.stringify(values)}))`)
		)
	);
assert.equal(scale([3600000], 'of(5400000)'), '1.5');
assert.equal(scale([3599999], 'of(5400000)'), '90');
assert.equal(scale([], 'of(120000)'), '2');
assert.equal(scale([10, 7200000, 20], 'format(1.5)'), '1 h 30');
assert.equal(scale([60000], 'format(1.5)'), '1 min');
assert.equal(scale([3600000], 'axis(2)'), '2 h');
assert.equal(scale([3600000], 'axis(1.5)'), '1,5 h');
assert.equal(scale([3600000], 'axis(1.25)'), '1,25 h');
assert.equal(scale([60000], 'axis(30)'), '30 min');
assert.equal(scale([60000], 'axis(0.5)'), '0,5 min');
assert.equal(fresh.run('durationScale([]).axis(3)'), '3\u00a0min');
console.log('ok an axis of durations is drawn in hours, or minutes under one hour');

// The time of each hour, in minutes, an hour without any left out.
const hoursOf = (app, day, now) => {
	const times = structuredClone(
		fresh.run(`hourTimesOf(${JSON.stringify(app)}, ${JSON.stringify(day)}, new Date(${now}))`)
	);
	return Object.fromEntries(
		Object.entries(times)
			.map(([hour, ms]) => [hour, ms / 60000])
			.filter(([, minutes]) => minutes > 0)
	);
};
const LATER = '2026, 0, 9, 10, 20';
const TODAY = '2026, 0, 5, 10, 20';
const minutes = (count) => count * 60000;
const measured = {
	'08': { time_ms: minutes(30), c: 1 },
	'09': { c: 500 },
	15: { time_ms: minutes(5) }
};
assert.deepEqual(
	hoursOf({ app_time_ms: minutes(60), hourly: measured }, '2026-01-05', LATER),
	{ '08': 30, 15: 5 },
	'an hour typed in without time is no estimate once the hours are measured'
);
assert.deepEqual(
	hoursOf(
		{ app_time_ms: minutes(60), hourly: { '08': { c: 1 }, '09': { c: 3 } } },
		'2026-01-05',
		LATER
	),
	{ '08': 15, '09': 45 },
	'a day before the hours were kept is shared by the characters'
);
assert.deepEqual(hoursOf({ app_time_ms: minutes(60) }, '2026-01-05', LATER), {});
assert.deepEqual(
	hoursOf(
		{ app_time_ms: minutes(125), hourly: { '09': { time_ms: minutes(15) } } },
		'2026-01-05',
		TODAY
	),
	{ '08': 45, '09': 60, 10: 20 },
	'the stay under way ends now and goes back over what is free'
);
assert.deepEqual(
	hoursOf({ app_time_ms: minutes(900), hourly: {} }, '2026-01-05', '2026, 0, 5, 1, 10'),
	{ '00': 60, '01': 10 },
	'a stay never goes back before midnight'
);
console.log('ok the time of each hour is the measured one, today up to now');

const date = (value) => fresh.call('formatDisplayDate', value);
assert.equal(date('2026-01-05'), '05/01/2026');
assert.equal(date('2026-12-31'), '31/12/2026');
assert.equal(date('unknown'), 'unknown');
const integer = (value) => spaced(fresh.run(`format_int(${value})`));
assert.equal(integer(1234567), '1 234 567');
assert.equal(integer(2.6), '3');
assert.equal(integer('undefined'), '0');
fresh.run('window._i18n_locale = "en-US"');
assert.equal(integer(1234), '1,234');
console.log('ok dates and counts are written as the interface writes them');

const port = fixture();
port.run('postBridge({ action: "pick" })');
assert.deepEqual(structuredClone(port.posts), [{ action: 'pick' }]);
port.diagnostics.length = 0;
port.run('safeLog("warn", "one", 2)');
assert.deepEqual(structuredClone(port.diagnostics), [{ level: 'warn', args: ['one', 2] }]);
assert.doesNotThrow(() => port.run('safeLog("missing", 1)'));
port.run('console.warn = () => { throw new Error("closed"); }');
assert.doesNotThrow(() => port.run('safeLog("warn", 1)'));
assert.equal(port.run('$id("apps-tbody")'), port.elements.get('apps-tbody'));
port.run('document.getElementById = () => { throw new Error("detached"); }');
assert.equal(port.run('$id("apps-tbody")'), null);
console.log('ok the log and the page lookups never stop the window');
