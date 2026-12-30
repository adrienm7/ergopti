// tools/test/test-mutation-metrics-table-colors.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Table Colors and Finger Distance
 * DESCRIPTION:
 * The color of a speed, of an accuracy and of a repetition rate follows its
 * value, and the distance column follows where each key sits under the hand,
 * whatever names the user's layout gives the keys.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadTablePage, entry } = require('./support/metrics-table-mutation-page.cjs');

const page = loadTablePage();
const { run, node } = page;
const list = () => JSON.parse(run('JSON.stringify(app_state.rendered_list)'));
const item = (key) => list().find((row) => row.key === key);
node('pause_threshold').value = '2000';

function draw(tab, data) {
	page.setData(data);
	page.show(tab);
}

const ink = (color) => `color-mix(in srgb, ${color}, var(--hue-ink-base) var(--hue-ink-shade))`;
const color = (value, gradient) => run(`gradient_color(${value}, ${gradient})`);

// ── Gradients: each stop wears its color, between two stops they blend ──────
const PRECISION = {
	101: '52,199,89',
	100: '52,199,89',
	90: '154,202,45',
	80: '255,204,0',
	72.5: '255,177,0',
	65: '255,149,0',
	57.5: '255,104,24',
	50: '255,59,48',
	25: '255,59,48',
	0: '255,59,48',
	[-1]: '255,59,48'
};
const SPEED = {
	100: '52,199,89',
	80: '52,199,89',
	65: '96,200,70',
	50: '140,200,50',
	42.5: '198,202,25',
	35: '255,204,0',
	27.5: '255,177,0',
	20: '255,149,0',
	10: '255,104,24',
	0: '255,59,48',
	[-1]: '255,59,48'
};
for (const [stops, table] of [
	['PRECISION_GRADIENT', PRECISION],
	['WPM_GRADIENT', SPEED]
])
	for (const [value, rgb] of Object.entries(table))
		assert.equal(color(value, stops), `rgb(${rgb})`, `${stops} at ${value}`);

// A row wears them as ink: its speed by the speed scale, its accuracy by the other.
draw('bg', {
	bg: {
		ab: entry(10, { time: 4800, accuracy_errors: 1 }),
		cd: entry(10, { synth_hs: 10 })
	}
});
const [speed, accuracy] = page.rowOf('ab').cells.slice(6);
assert.ok(Math.abs(item('ab').wpm - 50) < 0.01);
assert.ok(speed.includes(`<strong style="color:${ink('rgb(140,200,50)')}">`), speed);
assert.ok(accuracy.includes(`<strong style="color:${ink('rgb(154,202,45)')}">`), accuracy);
assert.ok(page.rowOf('cd').cells[6].includes('<strong style="color:inherit">-</strong>'));

// A repetition rate turns yellow from 10 %, red from 20 %.
const repColor = (repeats) => {
	draw('bg', { bg: { ab: entry(1000) }, qg: { abab: entry(repeats) } });
	return /<span style="color:([^"]*)">/.exec(page.rowOf('ab').cells[2])[1];
};
const themed = (name) => ink(run(`ThemeTokens.color('${name}')`));
assert.notEqual(themed('red'), themed('yellow'));
assert.equal(repColor(99), 'inherit');
assert.equal(repColor(100), themed('yellow'));
assert.equal(repColor(199), themed('yellow'));
assert.equal(repColor(200), themed('red'));

// ── Finger distance ──────────────────────────────────────────────────────────
// Out and back from the finger's home key, 19.05 mm a key unit.
const travel = (dx, dy) => (Math.hypot(dx, dy) * 2 * 19.05) / 1e6;
const close = (actual, expected, label) =>
	assert.ok(Math.abs(actual - expected) < 1e-12, `${label}: ${actual} for ${expected}`);

// A key code: Q is a quarter unit left of its finger's home, a row above.
draw('kc', { kc: { 12: entry(1000), 0: entry(5) } });
close(item('12').km, travel(0.25, 0.72) * 1000, 'kc 12');
assert.equal(item('0').km, 0);
assert.equal(page.rowOf('kc 12 (q)').km, '0,029 km');
assert.equal(page.rowOf('kc 0 (a)').km, '0 km');

// A shortcut travels for each of its keys; spaces around them do not matter.
draw('sc', { sc: { 'cmd + q': entry(3), 'Q+Q': entry(1), 'zz+yy': entry(2) } });
const cmd = travel(3.25, 0);
close(item('cmd + q').km, (cmd + travel(0.25, 0.72)) * 3, 'cmd+q');
close(item('Q+Q').km, travel(0.25, 0.72) * 2, 'q+q');
assert.equal(item('zz+yy').km, null, 'no key of this one has a place');
assert.equal(page.rows()[1].km, '—');

// A sequence sums its keys, whatever its capitals.
draw('bg', { bg: { Qq: entry(1) } });
close(item('Qq').km, travel(0.25, 0.72) * 2, 'Qq');

// Every named key is found by its marker as well as by its name.
const stroke = (marker) => {
	page.context.__marker = marker;
	return run('compute_key_km_per_stroke(__marker, build_char_km_map(), false, false)');
};
const NAMED = { '[bs]': 51, '[esc]': 53, '[enter]': 36 };
Object.assign(NAMED, { '[left]': 123, '[right]': 124, '[up]': 126, '[down]': 125, '[caps]': 57 });
Object.assign(NAMED, { '[f1]': 122, '[f2]': 120, '[f3]': 99, '[f4]': 118, '[f5]': 96 });
Object.assign(NAMED, { '[f6]': 97, '[f7]': 98, '[f8]': 100, '[f9]': 101, '[f10]': 109 });
Object.assign(NAMED, { '[f11]': 103, '[f12]': 111 });
const perCode = (code) => run(`compute_key_km_per_stroke('${code}', {}, true, false)`);
// Names in the interface language leave the markers where they are.
for (const layout of [
	'({})',
	'Object.fromEntries(Object.keys(KEY_POSITIONS).map((k) => [k, "Nom" + k]))'
]) {
	run(`window.keycode_layout = ${layout}`);
	for (const [marker, code] of Object.entries(NAMED))
		close(stroke(marker), perCode(code), `${marker} (${layout.length > 4 ? 'named' : 'default'})`);
}
// A layout that puts a named key elsewhere gives its marker that place.
const MOVED = { tab: 12, delete: 13, home: 14, end: 15, pageup: 17, pagedown: 16 };
run(
	`window.keycode_layout = ${JSON.stringify(
		Object.fromEntries(Object.entries(MOVED).map(([name, code]) => [code, name]))
	)}`
);
for (const [name, code] of Object.entries(MOVED)) close(stroke(`[${name}]`), perCode(code), name);
// A layout of one key is a layout: its own name is the one that counts.
run(`window.keycode_layout = { 12: 'é' }`);
close(stroke('é'), travel(0.25, 0.72), 'é');
assert.equal(stroke('a'), null, 'the default names are not mixed in');

console.log('test-mutation-metrics-table-colors: PASS');
