// tools/test/test-mutation-metrics-figures-records-cards.cjs

/**
 * ==============================================================================
 * MODULE: Streaks, Records And Daily Goal Of The Screen-Time Window
 * DESCRIPTION:
 * The real cards.js counts the days in a row, names the day with the most text
 * and reads the daily goal on the chosen day; the goal is changed by its button
 * and kept when the answer is not a count of minutes within a day.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadFigures, projection, plain } = require('./support/metrics-figures-cards.cjs');

const MINUTE = 60_000;
const view = loadFigures();
const { context, text, words, run, node } = view;
const pair = (id) => [text(id), text(`${id}-detail`)];
const remember = (manifest) => run(`manifestData = ${JSON.stringify(manifest)}`);
const records = (byDate = {}) => context.renderRecordsFacts(projection({ by_date: byDate }));
const choose = (day) => run(`currentSelectedDate = ${JSON.stringify(day)}`);
const day = (chars, minutes) => ({ Code: { chars, time: minutes * MINUTE } });

// Streaks follow the calendar, whatever order the days arrive in.
remember({
	'2026-03-05': day(1000, 30),
	'2026-03-01': day(5000, 45),
	'2026-03-02': day(1500, 40),
	'2026-03-03': day(999, 29),
	'2026-03-04': {
		Code: { chars: 600, time: 20 * MINUTE },
		Mail: { chars: 400, time: 10 * MINUTE }
	},
	'2026-03-07': day(2000, 60)
});
records();
assert.deepEqual(pair('kpi-streak-chars'), ['2', words('ui_apps.kpi_streak_chars')]);
assert.deepEqual(pair('kpi-streak-focus'), ['2', words('ui_apps.kpi_streak_focus')]);

// Three days in a row with 1 000 characters and half an hour: each counts, and
// the system entries of a day add neither text nor time.
remember({
	'2026-03-03': day(1000, 30),
	'2026-03-02': day(1000, 30),
	'2026-03-01': day(1000, 30),
	'2026-03-04': { _sys: { chars: 9999, time: 999 * MINUTE } },
	'2026-03-05': { _system: { chars: 9999, time: 999 * MINUTE } },
	'2026-03-06': { Code: {} },
	'2026-03-07': null,
	'not a day': day(9999, 999)
});
records();
assert.equal(text('kpi-streak-chars'), '3');
assert.equal(text('kpi-streak-focus'), '3');

// The longest streak is kept, even when a later one is shorter.
remember({
	'2026-03-01': day(1000, 30),
	'2026-03-02': day(1000, 30),
	'2026-03-04': day(1000, 30)
});
records();
assert.equal(text('kpi-streak-chars'), '2');

// A system entry alone is no day of work, and neither is an application
// without a count: it adds no character and no time.
remember({
	'2026-03-01': { Code: { chars: 999, time: 30 * MINUTE - 1 }, Mail: {} },
	'2026-03-02': day(1000, 30),
	'2026-03-03': { _system: { chars: 9999, time: 999 * MINUTE } }
});
records();
assert.deepEqual(pair('kpi-streak-chars'), ['1', words('ui_apps.kpi_streak_chars')]);
assert.deepEqual(pair('kpi-streak-focus'), ['1', words('ui_apps.kpi_streak_focus')]);

remember({ '2026-03-01': day(999, 29) });
records();
assert.deepEqual(pair('kpi-streak-chars'), ['0', words('ui_apps.kpi_never_reached')]);
assert.deepEqual(pair('kpi-streak-focus'), ['0', words('ui_apps.kpi_never_reached')]);

// The day with the most text, among the days of the selection.
const bestOn = (date) => words('ui_apps.kpi_day_best').replace('{date}', date);
records({
	'2026-03-01': { chars: 1200 },
	'2026-03-02': { chars: 3400 },
	'2026-03-03': { chars: 3400 },
	'2026-03-04': { chars: 10 }
});
assert.deepEqual(pair('kpi-rec-day-chars'), ['3 400', bestOn('02/03/2026')]);
records({ '2026-03-09': { chars: 1 } });
assert.deepEqual(pair('kpi-rec-day-chars'), ['1', bestOn('09/03/2026')]);
records({ '2026-03-09': { chars: 0 } });
assert.deepEqual(pair('kpi-rec-day-chars'), ['—', '']);

// The goal is read on the chosen day, else on the last recorded one.
const left = (percent) => words('ui_apps.goal_remaining').replace('{pct}', percent);
const goal = () => [text('kpi-goal-progress'), text('kpi-goal-detail'), node('kpi-goal-bar').value];
remember({ '2026-03-03': day(10, 90), '2026-03-02': day(10, 150), '2026-03-01': day(10, 30) });
choose('2026-03-01');
node('kpi-goal-status').textContent = 'stale';
records();
assert.equal(node('kpi-goal-value').textContent, '120\u00A0min');
assert.equal(node('kpi-goal-progress').textContent, '30 / 120\u00A0min');
assert.deepEqual(goal(), ['30 / 120 min', left('75'), 25]);
assert.equal(text('kpi-goal-status'), '', 'opening the view announces nothing');
choose(null);
records();
assert.deepEqual(goal(), ['90 / 120 min', left('25'), 75]);
choose('2026-03-02');
records();
assert.deepEqual(goal(), ['150 / 120 min', words('ui_apps.goal_reached'), 100]);
remember({ '2026-03-02': day(10, 120) });
records();
assert.deepEqual(goal(), ['120 / 120 min', words('ui_apps.goal_reached'), 100]);
remember({});
records();
assert.deepEqual(goal(), ['0 / 120 min', left('100'), 0]);
// A page without the bar or the button still writes the goal.
const bar = node('kpi-goal-bar');
const button = node('kpi-goal-value');
view.elements.delete('kpi-goal-bar');
view.elements.delete('kpi-goal-value');
records();
assert.equal(text('kpi-goal-progress'), '0 / 120 min');
view.elements.set('kpi-goal-bar', bar);
view.elements.set('kpi-goal-value', button);

// The goal's button asks for minutes, once bound however often it is drawn.
const clicks = view.listeners.get('kpi-goal-value');
assert.deepEqual(
	clicks.map(({ name }) => name),
	['click']
);
const asked = [];
let answer = '';
let drawn = 0;
context.prompt = (message, current) => {
	asked.push([plain(message), current]);
	return answer;
};
context.renderDashboard = () => {
	drawn += 1;
	records();
};
remember({ '2026-03-02': day(10, 60) });
for (const refused of [null, '', 'abc', '0', '-5', '1440', '5000']) {
	answer = refused;
	clicks[0].callback();
}
assert.equal(asked.length, 7);
assert.deepEqual(asked[0], [words('ui_apps.goal_prompt'), '120']);
assert.equal(drawn, 0, 'a refused goal redraws nothing');
assert.equal(run('dailyGoalMinutes'), 120);
for (const [typed, minutes] of [
	['1', 1],
	['1439', 1439],
	['240 min', 240]
]) {
	answer = typed;
	clicks[0].callback();
	assert.equal(run('dailyGoalMinutes'), minutes, typed);
}
assert.equal(drawn, 3);
assert.equal(text('kpi-goal-status'), '60 / 240 min', 'a changed goal is announced');
assert.equal(asked.at(-1)[1], '1439', 'the question offers the current goal');

// The goal the host stores replaces the one of the page, and is drawn at once.
context.takeDailyGoal(45);
assert.equal(text('kpi-goal-value'), '45 min');
assert.equal(drawn, 4);
for (const nothing of [undefined, 0, 45]) context.takeDailyGoal(nothing);
assert.equal(run('dailyGoalMinutes'), 45);
assert.equal(drawn, 4, 'no goal, or the same one, redraws nothing');

console.log('PASS the streaks, records and daily goal of the screen-time window');
