// tools/test/test-mutation-metrics-figures-work-cards.cjs

/**
 * ==============================================================================
 * MODULE: Application, Typing And Switch Figures Of The Screen-Time Window
 * DESCRIPTION:
 * The real cards.js writes the share of the first applications, the application
 * typed worst and slowest to correct, the layouts, the auto-repeat and the
 * passages from one application to another; a figure needs enough data.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadFigures, projection } = require('./support/metrics-figures-cards.cjs');

const view = loadFigures();
const { context, text, words } = view;
const pair = (id) => [text(id), text(`${id}-detail`)];
const filled = (key, name, value) => words(key).replace(`{${name}}`, value);
const inApp = (name) => filled('ui_apps.kpi_in_app', 'name', name);
const ranked = (data, apps) => context.renderAppsFacts(projection(data), apps);
const typing = (data) => context.renderTypingFacts(projection(data));
const switches = (data) => context.renderSwitchesFacts(projection(data));

ranked({}, [
	{ name: 'Code', timeMs: 500 },
	{ name: 'Mail', timeMs: 250 },
	{ name: 'Web', timeMs: 150 },
	{ name: 'Jeux', timeMs: 100 }
]);
assert.equal(text('kpi-top-trio-share'), '90 %');
assert.equal(text('kpi-top-trio-list'), 'Code · Mail · Web');
assert.deepEqual(pair('kpi-focus-index'), ['50 %', inApp('Code')]);
ranked({}, [{ name: 'Code', timeMs: 1 }]);
assert.equal(text('kpi-top-trio-share'), '100 %');
assert.deepEqual(pair('kpi-focus-index'), ['100 %', inApp('Code')]);
ranked({}, []);
assert.equal(text('kpi-top-trio-share'), '—');
assert.equal(text('kpi-top-trio-list'), '');
assert.deepEqual(pair('kpi-focus-index'), ['—', '']);

// The highest rate, among the applications that typed or corrected enough.
const wrong = (share) => filled('ui_apps.kpi_backspace_share', 'share', share);
const slow = (duration) => filled('ui_apps.kpi_on_average', 'duration', duration);
typing({
	apps: {
		Mail: { chars: 1000, bs_total: 50, recovery_count: 10, recovery_sum_ms: 5000 },
		Code: { chars: 200, bs_total: 30, recovery_count: 5, recovery_sum_ms: 45_000 },
		Web: { chars: 400, bs_total: 60, recovery_count: 6, recovery_sum_ms: 54_000 },
		Jeux: { chars: 199, bs_total: 199, recovery_count: 4, recovery_sum_ms: 900_000 }
	},
	layouts: { Ergopti: 900, Azerty: 100 },
	typing: { chars: 2000, auto_repeat_count: 30 }
});
assert.deepEqual(pair('kpi-tx-error-app'), ['Code', wrong('15,0 %')]);
assert.deepEqual(pair('kpi-tx-recovery-app'), ['Code', slow('9 s')]);
assert.deepEqual(pair('kpi-tx-layouts'), [
	'2',
	filled('ui_apps.kpi_top_layout', 'name', 'Ergopti')
]);
assert.deepEqual(pair('kpi-tx-autorepeat'), ['1,5 %', `30 ${words('ui_apps.h2_autorepeat')}`]);

typing({ apps: { Jeux: { chars: 199, bs_total: 199, recovery_count: 4, recovery_sum_ms: 9 } } });
assert.deepEqual(pair('kpi-tx-error-app'), ['—', words('ui_apps.kpi_no_enough_typing')]);
assert.deepEqual(pair('kpi-tx-recovery-app'), ['—', words('ui_apps.kpi_no_enough_errors')]);
assert.deepEqual(pair('kpi-tx-layouts'), ['0', '']);
assert.deepEqual(pair('kpi-tx-autorepeat'), ['—', words('ui_apps.kpi_no_repeat')]);
typing({ typing: { chars: 1, auto_repeat_count: 1 } });
assert.deepEqual(pair('kpi-tx-autorepeat'), ['100,0 %', `1 ${words('ui_apps.h2_autorepeat')}`]);

// The passages from one application to another; counts arrive as text too.
switches({
	time: { focus_ms: 120_000 },
	apps: {
		Mail: { switches: { Code: 4 } },
		Code: { switches: { Mail: '2', Web: 1 } },
		Web: {}
	},
	focus_latency: { count: 1234, sum_ms: 1234 * 350 }
});
assert.equal(text('kpi-hopping-rate'), '3,5');
assert.equal(text('kpi-depth-mean'), '17 s');
assert.equal(text('kpi-pivot-app'), 'Code');
assert.equal(text('kpi-pivot-detail'), filled('ui_apps.kpi_towards_apps', 'n', '2'));
assert.deepEqual(pair('kpi-tx-focus-lat'), [
	'350 ms',
	filled('ui_apps.kpi_focus_taken', 'n', '1 234')
]);

switches({
	time: { focus_ms: 1 },
	apps: { Mail: { switches: { Code: 1 } } },
	focus_latency: { count: 1, sum_ms: 8000 }
});
assert.equal(text('kpi-hopping-rate'), '60 000,0');
assert.equal(text('kpi-depth-mean'), '1 ms');
assert.deepEqual(pair('kpi-tx-focus-lat'), ['8 s', filled('ui_apps.kpi_focus_taken', 'n', '1')]);

switches({ apps: { Mail: {} } });
assert.equal(text('kpi-hopping-rate'), '—');
assert.equal(text('kpi-depth-mean'), '—');
assert.equal(text('kpi-pivot-app'), '—');
assert.equal(text('kpi-pivot-detail'), words('ui_apps.kpi_no_switch'));
assert.deepEqual(pair('kpi-tx-focus-lat'), ['—', words('ui_apps.kpi_not_measured')]);

console.log('PASS the application, typing and switch figures of the screen-time window');
