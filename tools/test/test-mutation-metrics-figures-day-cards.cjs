// tools/test/test-mutation-metrics-figures-day-cards.cjs

/**
 * ==============================================================================
 * MODULE: Day And Focus Figures Of The Screen-Time Window
 * DESCRIPTION:
 * The real cards.js writes, in French, the typing share of the screen time, the
 * usual hours of a day, the pace, the productivity, the best hour, the leading
 * type of a weekday and the sessions; what counts nothing shows a dash.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadFigures, projection, plain } = require('./support/metrics-figures-cards.cjs');

const view = loadFigures();
const { context, text, words, run } = view;
const days = (data) => context.renderDaysFacts(projection(data));
const focus = (data, apps = []) => context.renderFocusFacts(projection(data), apps);
const pair = (id) => [text(id), text(`${id}-detail`)];
const filled = (key, name, value) => words(key).replace(`{${name}}`, value);

// The typing share of the screen time, and the usual first and last key.
days({
	time: { focus_ms: 7_200_000, active_ms: 2_700_000 },
	typing: { chars: 4800 },
	by_date: {
		'2026-03-02': { first_min: 480, last_min: 1020 },
		'2026-03-03': { first_min: 545, last_min: 1085 },
		'2026-03-04': { first_min: null, last_min: null }
	}
});
assert.equal(text('kpi-active-time'), '45 min');
assert.equal(text('kpi-active-ratio'), filled('ui_apps.kpi_share_of_screen', 'share', '37,5 %'));
assert.equal(text('kpi-day-bounds'), '08:33 → 17:33', 'a day without a key is left out');
assert.equal(text('kpi-day-amplitude'), filled('ui_apps.kpi_day_length', 'duration', '9 h 00'));
assert.equal(text('kpi-density'), '40');

days({});
assert.equal(text('kpi-active-time'), '0 min');
assert.equal(text('kpi-active-ratio'), '', 'no screen time has no share');
assert.equal(text('kpi-day-bounds'), '—');
assert.equal(text('kpi-day-amplitude'), words('ui_apps.kpi_no_keystrokes'));
assert.equal(text('kpi-density'), '—');

// One millisecond of screen time is screen time: the share shows.
days({ time: { focus_ms: 1, active_ms: 1 } });
assert.equal(text('kpi-active-ratio'), filled('ui_apps.kpi_share_of_screen', 'share', '100,0 %'));
assert.equal(text('kpi-density'), '—', 'screen time without a character has no pace');
// A pace below one character a minute is still a pace.
days({ time: { focus_ms: 100_000 }, typing: { chars: 1 } });
assert.equal(text('kpi-density'), '1');

// A single recorded day is already a usual day; minutes and hours are padded.
days({ by_date: { '2026-03-02': { first_min: 480, last_min: 545 } } });
assert.equal(text('kpi-day-bounds'), '08:00 → 09:05');
// Characters without any screen time give no pace.
days({ typing: { chars: 5 } });
assert.equal(text('kpi-density'), '—');
days({ time: { focus_ms: 1 }, typing: { chars: 1 } });
assert.equal(text('kpi-density'), '60 000');

// A figure whose element the page lacks is skipped, the others are written.
const kept = view.elements.get('kpi-active-time');
view.elements.delete('kpi-active-time');
days({ time: { focus_ms: 100_000 }, typing: { chars: 100 } });
assert.equal(text('kpi-density'), '60');
view.elements.set('kpi-active-time', kept);

// Productivity weighs each application's score (0 to 2) by its time.
focus({}, [
	{ name: 'Code', timeMs: 3000, score: 2 },
	{ name: 'Jeux', timeMs: 1000, score: 0 }
]);
assert.deepEqual(pair('kpi-productivity'), ['75 %', words('ui_apps.detail_productivity_score')]);
focus({}, [{ name: 'Code', timeMs: 1, score: 1 }]);
assert.deepEqual(pair('kpi-productivity'), ['50 %', words('ui_apps.detail_productivity_score')]);
focus({}, []);
assert.deepEqual(pair('kpi-productivity'), ['—', words('ui_apps.kpi_no_data')]);

// The best hour is the one with the highest score for its own time.
const bestScore = (score) => filled('ui_apps.kpi_best_hour_score', 'score', score);
focus({
	by_hour: {
		8: { time_ms: 0, score_x_ms: 99 },
		9: { time_ms: 1000, score_x_ms: 1250 },
		14: { time_ms: 2000, score_x_ms: 3500 },
		17: { time_ms: 1000, score_x_ms: 1750 },
		20: { time_ms: 500 }
	}
});
assert.deepEqual(pair('kpi-best-hour'), [plain(context.hourName(14)), bestScore('1,75')]);
// An hour one millisecond long counts; one never scored reads zero.
focus({ by_hour: { 7: { time_ms: 1 } } });
assert.deepEqual(pair('kpi-best-hour'), [plain(context.hourName(7)), bestScore('0,00')]);
focus({ by_hour: { 8: { time_ms: 0, score_x_ms: 99 } } });
assert.deepEqual(pair('kpi-best-hour'), ['—', words('ui_apps.kpi_no_focus_tracked')]);

// The type that leads today's weekday, else the first weekday recorded.
const names = context.weekday_names();
const clock = (date) =>
	run(`Date = class extends (globalThis.RealDate ||= Date) {
		constructor(...parts) { super(...(parts.length ? parts : [${date}])); }
	}`);
const week = {
	0: { Jeux: 10, Travail: 90 },
	2: {},
	3: { Musique: 5 },
	6: { Sport: 3 }
};
const detail = [`${names[0]} : Travail`, `${names[3]} : Musique`, `${names[6]} : Sport`].join(
	' · '
);
for (const [date, leader, day] of [
	['2026, 0, 8', 'Musique', 'a Thursday'],
	['2026, 0, 11', 'Sport', 'a Sunday'],
	['2026, 0, 5', 'Travail', 'a Monday'],
	['2026, 0, 7', 'Travail', 'a Wednesday with no type']
]) {
	clock(date);
	focus({ weekday_category: week });
	assert.deepEqual(pair('kpi-dom-cat'), [leader, plain(detail)], day);
}
focus({});
assert.deepEqual(pair('kpi-dom-cat'), ['—', words('ui_apps.kpi_no_day_data')]);

// Sessions: how many, their mean, the longest and its application.
focus({
	sessions: { count: 4, total_active_ms: 2_400_000, longest_ms: 5_400_000, longest_app: 'Code' },
	long_sessions: 1234
});
assert.equal(text('kpi-sessions-count'), '4');
assert.equal(text('kpi-sessions-mean'), filled('ui_apps.kpi_session_mean', 'dur', '10 min'));
assert.equal(text('kpi-longest-session'), '1 h 30');
assert.equal(text('kpi-longest-session-app'), filled('ui_apps.kpi_in_app', 'name', 'Code'));
assert.equal(text('kpi-tx-long-sessions'), '1 234');
assert.equal(text('kpi-tx-long-sessions-detail'), words('ui_apps.kpi_app_days_90'));
focus({
	sessions: { count: 1, total_active_ms: 1, longest_ms: 1, longest_app: 'Code' },
	long_sessions: 1
});
assert.equal(text('kpi-sessions-mean'), filled('ui_apps.kpi_session_mean', 'dur', '1 ms'));
assert.equal(text('kpi-longest-session'), '1 ms');
assert.equal(text('kpi-longest-session-app'), filled('ui_apps.kpi_in_app', 'name', 'Code'));
assert.equal(text('kpi-tx-long-sessions-detail'), words('ui_apps.kpi_app_days_90'));
focus({ sessions: { count: 0, total_active_ms: 60_000, longest_ms: 0, longest_app: '' } });
assert.equal(text('kpi-sessions-mean'), '', 'active time with no session counted has no mean');
focus({});
assert.equal(text('kpi-sessions-count'), '0');
assert.equal(text('kpi-sessions-mean'), '');
assert.equal(text('kpi-longest-session'), '—');
assert.equal(text('kpi-longest-session-app'), words('ui_apps.kpi_no_session'));
assert.equal(text('kpi-tx-long-sessions'), '0');
assert.equal(text('kpi-tx-long-sessions-detail'), words('ui_apps.kpi_no_long_session'));

console.log('PASS the day and focus figures of the screen-time window');
