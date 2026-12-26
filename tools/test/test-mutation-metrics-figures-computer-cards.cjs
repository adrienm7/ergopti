// tools/test/test-mutation-metrics-figures-computer-cards.cjs

/**
 * ==============================================================================
 * MODULE: Computer Figures Of The Screen-Time Window
 * DESCRIPTION:
 * The real cards.js writes when the computer rested, was unlocked, woke at
 * night, stayed awake, ran on battery, was muted and changed network; a count
 * the host cannot measure shows its reason instead of a zero.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadFigures, projection } = require('./support/metrics-figures-cards.cjs');

const view = loadFigures();
const { context, text, words, run } = view;
const pair = (id) => [text(id), text(`${id}-detail`)];
const filled = (key, value) => words(key).replace('{dur}', value);
const computer = (data) => context.renderComputerFacts(projection(data));

computer({
	time: {
		passive_count: 1234,
		passive_locked_ms: 3_600_000,
		passive_sleep_ms: 1_800_000,
		awake_ms: 5_400_000
	},
	_sys: { unlock: 2345, wifi: { Maison: 5, Bureau: 9 } },
	system: {
		night_wake_count: 2,
		battery_count: 4,
		battery_sum: 250,
		battery_min: 20,
		battery_max: 95,
		audio_muted_ms: 600_000,
		wifi_changes: 1500,
		space_switches: 7
	}
});
assert.deepEqual(pair('kpi-sys-passive'), [
	'1 234',
	filled('ui_apps.kpi_lock_sleep_cumul', '1 h 30')
]);
assert.equal(text('kpi-sys-lock-vs-sleep'), '1 h 00 / 30 min');
assert.equal(text('kpi-unlocks'), '2 345');
assert.deepEqual(pair('kpi-sys-night'), ['2', words('ui_apps.kpi_night_wakes')]);
assert.deepEqual(pair('kpi-sys-awake'), ['1 h 30', words('ui_apps.kpi_awake_excluded')]);
assert.deepEqual(pair('kpi-sys-battery'), ['63 %', '20 % → 95 %']);
assert.deepEqual(pair('kpi-sys-mute'), ['10 min', '']);
assert.deepEqual(pair('kpi-sys-wifi'), ['1 500', words('ui_apps.kpi_wifi_switches')]);
assert.equal(text('kpi-wifi'), 'Bureau');
assert.deepEqual(pair('kpi-sys-spaces'), ['7', words('ui_apps.kpi_space_switches')]);

run('currentCountAwake = true');
computer({
	time: { passive_count: 1, passive_sleep_ms: 1, awake_ms: 1 },
	system: {
		night_wake_count: 1,
		battery_count: 1,
		battery_sum: 80,
		audio_muted_ms: 1,
		wifi_changes: 1
	}
});
assert.deepEqual(pair('kpi-sys-passive'), ['1', filled('ui_apps.kpi_lock_sleep_cumul', '1 ms')]);
assert.equal(text('kpi-sys-lock-vs-sleep'), '0 min / 1 ms');
assert.deepEqual(pair('kpi-sys-night'), ['1', words('ui_apps.kpi_night_wakes')]);
assert.deepEqual(pair('kpi-sys-awake'), ['1 ms', words('ui_apps.kpi_awake_included')]);
assert.deepEqual(pair('kpi-sys-battery'), ['80 %', ''], 'no lowest level, no range');
assert.deepEqual(pair('kpi-sys-mute'), ['1 ms', '']);
assert.deepEqual(pair('kpi-sys-wifi'), ['1', words('ui_apps.kpi_wifi_switches')]);

computer({ _sys: { unlock: 1, wifi: { Maison: 1 } } });
assert.equal(text('kpi-wifi'), 'Maison', 'a network seen once is the top one');

// Nothing measured, and a host that cannot count the desktop switches says why.
context.metricsUnmeasured = { space_switches: 'ui_apps.kpi_never_active' };
computer({ _sys: { wifi: {} } });
assert.deepEqual(pair('kpi-sys-passive'), ['0', words('ui_apps.kpi_no_lock')]);
assert.equal(text('kpi-sys-lock-vs-sleep'), '—');
assert.equal(text('kpi-unlocks'), '0');
assert.deepEqual(pair('kpi-sys-night'), ['0', words('ui_apps.kpi_sleep_intact')]);
assert.deepEqual(pair('kpi-sys-awake'), ['—', words('ui_apps.kpi_never_active')]);
assert.deepEqual(pair('kpi-sys-battery'), ['—', words('ui_apps.kpi_no_data')]);
assert.deepEqual(pair('kpi-sys-mute'), ['—', words('ui_apps.kpi_no_mute')]);
assert.deepEqual(pair('kpi-sys-wifi'), ['0', words('ui_apps.kpi_no_mobility')]);
assert.equal(text('kpi-wifi'), '—');
assert.deepEqual(pair('kpi-sys-spaces'), ['—', words('ui_apps.kpi_never_active')]);

console.log('PASS the computer figures of the screen-time window');
