// tools/test/test-mutation-metrics-table-rest-rows.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Table Rows, Characters and Figures
 * DESCRIPTION:
 * A printable character is written as itself; speeds and distances keep the decimals the table promises, and a
 * sequence of unknown distance sorts as one that did not travel.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadTablePage, entry } = require('./support/metrics-table-mutation-page.cjs');

const page = loadTablePage();
const { run } = page;

const draw = (tab, data) => {
	page.setData({ [tab]: data });
	page.show(tab);
};
const chip = (key) => {
	draw('c', { [key]: entry(1) });
	return page.rows()[0].keyHtml;
};
const mono = (label) => `<kbd class="mono-space">${label}</kbd>`;

// The characters next to the control codes are written as they are.
for (const key of ['!', '~', '\u0080', 'a']) assert.equal(chip(key), mono(key), key);

// Nothing stands between two rows.
draw('w', { a: entry(2), b: entry(1) });
assert.equal(page.rows().length, 2);
assert.match(page.body.innerHTML, /<\/tr><tr /);

// Speeds keep one decimal.
draw('w', { a: entry(4, { time: 2800 }) });
assert.equal(page.rows()[0].avg, '700 ms');
assert.match(page.rows()[0].wpm, /^17,1 /);
draw('w', { a: entry(4, { time: 501 }) });
assert.equal(page.rows()[0].avg, '125,3 ms');

// A sequence typed once by hand has its delay.
draw('w', { a: entry(1, { time: 700 }) });
assert.equal(page.rows()[0].avg, '700 ms');

// Sequences typed once count in the column's mean delay.
draw('w', { a: entry(1, { time: 700 }), b: entry(3, { time: 300 }) });
assert.equal(page.text('col_global_avg'), '~ 250 ms');
// An untimed sequence does not pull that mean down.
draw('w', { a: entry(1, { time: 700 }), b: entry(3, { time: 300 }), c: entry(4) });
assert.equal(page.text('col_global_avg'), '~ 250 ms');

// A combination written between brackets is a shortcut, not a character.
page.setData({ c: { a: entry(1) }, sc: { '[ctrl+a]': entry(5) } });
page.show('c');
assert.deepEqual(
	page.rows().map((row) => row.key),
	['a']
);

// Past a kilometer the distance keeps two decimals.
draw('kc', { 12: entry(50000) });
assert.match(page.rows()[0].km, /^1,\d\d km$/);

// A key of unknown place sorts as one that did not travel, below any distance.
page.setData({ kc: { 12: entry(1), 999: entry(100) } });
page.show('kc');
const sorted = (ascending) => {
	run(`app_state.sort_col = 'km'; app_state.sort_asc = ${ascending}; render_table()`);
	page.paint();
	return page.rows().map((row) => row.key.split(' ')[1]);
};
assert.deepEqual(sorted(true), ['999', '12']);
assert.deepEqual(sorted(false), ['12', '999']);

// The same between characters, whichever of the two was recorded first.
page.setData({ c: { '☃': entry(100), a: entry(1) } });
page.show('c');
run("app_state.sort_col = 'km'; app_state.sort_asc = true; render_table()");
page.paint();
assert.deepEqual(
	page.rows().map((row) => row.key),
	['☃', 'a']
);

console.log('OK typing metrics table rows, characters and figures');
