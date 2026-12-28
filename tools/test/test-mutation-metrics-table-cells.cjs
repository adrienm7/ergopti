// tools/test/test-mutation-metrics-table-cells.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Sequence Cells and Search Words
 * DESCRIPTION:
 * How each tab writes a sequence (key chips, shortcut arrows, words), which
 * columns it shows, and the words that find a sequence nobody can type as such.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadTablePage, entry } = require('./support/metrics-table-mutation-page.cjs');

const page = loadTablePage();
const { run, node } = page;
node('btn_case_sensitive').classList.remove('active');
page.context.window.keycode_layout = {};

function draw(tab, data) {
	page.setData(data);
	page.show(tab);
}
const chips = (tab, key) => {
	draw(tab, { [tab === 'mods' ? 'sc' : tab]: { [key]: entry(1) } });
	return page.rows()[0].keyHtml;
};
const control = (label) => `<kbd class="shortcut-chip shortcut-key-control">${label}</kbd>`;
const mono = (label) => `<kbd class="mono-space">${label}</kbd>`;
const ARROW = '\u00a0<small class="muted">→</small>\u00a0';
const shortcut = (key) => run(`format_shortcut_key(${JSON.stringify(key)})`);

// A physical key: its code, and its name when one is known.
const kc = (name) => `<kbd class="mono-space kc-chip">${name}</kbd>`;
const named = (code, name) => kc(`kc ${code}&nbsp;<span class="kc-name">(${name})</span>`);
assert.equal(chips('kc', '12'), named(12, 'q'));
assert.equal(chips('kc', '9999'), kc('kc 9999'));
page.context.window.keycode_layout = { 12: '<é>' };
assert.equal(chips('kc', '12'), named(12, '&lt;é&gt;'), "the user's layout names it");
assert.equal(chips('kc', '53'), named(53, 'escape'), 'the standard name fills the gaps');
run('delete window.keycode_layout');
assert.equal(chips('kc', '12'), named(12, 'q'));
page.context.window.keycode_layout = {};

// Shortcuts, and runs of shortcuts joined by arrows.
assert.equal(chips('sc', 'cmd+c'), `<kbd class="shortcut-seq">${shortcut('cmd+c')}</kbd>`);
assert.equal(chips('mods', 'cmd+c'), `<kbd class="shortcut-seq">${shortcut('cmd')}</kbd>`);
for (const tab of ['sc_bg', 'sc_tg', 'sc_qg', 'sc_pg'])
	assert.equal(
		chips(tab, 'cmd+c→left'),
		`<kbd class="shortcut-seq">${shortcut('cmd+c')}${ARROW}${shortcut('left')}</kbd>`,
		tab
	);
// A control key typed alone shows its symbol in a chip.
assert.equal(chips('c', '[ESC]'), control('Escape'));

// The sequence column sorts by its text and the counts by their value, both ways.
draw('w', { w: { beta: entry(10), gamma: entry(9), alpha: entry(1) } });
const sorted = (column) => {
	page.sortBy(column);
	return page.rows().map((row) => row.key);
};
assert.deepEqual([sorted('key'), sorted('key')].sort(), [
	['alpha', 'beta', 'gamma'],
	['gamma', 'beta', 'alpha']
]);
assert.deepEqual([sorted('count'), sorted('count')].sort(), [
	['alpha', 'gamma', 'beta'],
	['beta', 'gamma', 'alpha']
]);

// Runs of words, each in its chip.
for (const tab of ['w_bg', 'w_tg', 'w_qg', 'w_pg'])
	assert.equal(
		chips(tab, 'left <b>'),
		`<kbd class="seq-chips">${mono('left')}${ARROW}${mono('&lt;b&gt;')}</kbd>`,
		tab
	);

// A named key alone wears its name; a word of the same letters does not.
assert.equal(chips('c', ' '), control('Espace'));
assert.equal(chips('c', '\u00a0'), control('NBSP'));
assert.equal(chips('c', '\u202f'), control('NNBSP'));
assert.equal(chips('c', '[BS]'), control('Retour arrière'));
assert.equal(chips('c', 'e'), mono('e'));
assert.equal(chips('w', 'left'), mono('left'));
assert.equal(
	chips('w', 'a[BS]'),
	`<kbd class="seq-chips">${mono('a')}${control('Retour arrière')}</kbd>`
);
for (const space of ['\u00a0', '\u202f'])
	assert.match(chips('w', `a${space}b`), /^<kbd class="seq-chips">/);
for (const [tab, size] of Object.entries({ bg: 2, tg: 3, qg: 4, pg: 5, hx: 6, hp: 7 }))
	assert.equal(
		chips(tab, 'a'.repeat(size)),
		`<kbd class="seq-chips">${mono('a').repeat(size)}</kbd>`,
		tab
	);

// ── Columns ──────────────────────────────────────────────────────────────────
const WITH_REP = ['c', 'bg', 'tg', 'w', 'sc'];
const HIDDEN_REP = ['qg', 'pg', 'hx', 'hp', 'sc_bg', 'sc_tg', 'sc_qg', 'sc_pg'];
HIDDEN_REP.push('w_bg', 'w_tg', 'w_qg', 'w_pg');
const SAMPLE = { c: 'a', bg: 'ab', tg: 'abc', qg: 'abcd', pg: 'abcde', hx: 'abcdef' };
SAMPLE.hp = 'abcdefg';
const table = node('metrics_table');
for (const tab of [...WITH_REP, ...HIDDEN_REP, 'kc', 'mods']) {
	const key = SAMPLE[tab] ?? 'cmd+a';
	draw(tab, { [tab === 'mods' ? 'sc' : tab]: { [key]: entry(1) } });
	const [row] = page.rows();
	assert.equal(row.rep, WITH_REP.includes(tab) ? '0' : '—', `${tab}: repetitions`);
	assert.equal(table.classList.contains('hide-rep'), HIDDEN_REP.includes(tab), `${tab}: column`);
}

// Rows are numbered for readers after the header rows, one when none is told.
draw('w', { w: { a: entry(2), b: entry(1) } });
assert.deepEqual(
	page.rows().map((row) => [row.number, row.index]),
	[
		[1, 2],
		[2, 3]
	]
);
assert.equal(table['aria-rowcount'], '3');

// From a kilometer on, the distance keeps two decimals.
draw('kc', { kc: { 12: entry(1000000) } });
assert.equal(page.rows()[0].km, '29,04 km');

// A key code a host names after an Object member is listed, with no known place.
draw('kc', { kc: { constructor: entry(2), 12: entry(1) } });
assert.deepEqual(
	page
		.rows()
		.map((row) => [row.count, row.km])
		.sort(),
	[
		['1', '0 km'],
		['2', '—']
	]
);

// ── Words that find a sequence ───────────────────────────────────────────────
const found = (tab, data, text) => {
	draw(tab, { [tab]: data });
	page.search(text);
	const keys = JSON.parse(run('JSON.stringify(app_state.rendered_list.map((r) => r.key))'));
	const shown = page.rows().map((row) => row.key);
	run("app_state.search_query = ''");
	return keys.length && /<td colspan="8"/.test(page.body.innerHTML) ? 0 : shown.length;
};
const chars = { '\u00a0': entry(1), '\u202f': entry(1), '[BS]': entry(1), e: entry(1) };
assert.equal(found('c', chars, 'nbsp'), 2);
assert.equal(found('c', chars, 'nnbsp'), 1);
assert.equal(found('c', chars, 'backspace'), 1);
assert.equal(found('c', chars, 'retour'), 1);
assert.equal(found('c', chars, 'NBSP'), 2, 'capitals do not matter without the toggle');
assert.equal(found('c', chars, 'mutated'), 0);
assert.equal(found('bg', { 'a[bs]': entry(1), ab: entry(1) }, 'backspace'), 1);
assert.equal(found('bg', { 'a[left]': entry(1), ab: entry(1) }, 'left'), 1);
assert.equal(found('sc', { '\u001e': entry(1), x: entry(1) }, 'rs'), 1);
assert.equal(found('sc', { '\u001e': entry(1), x: entry(1) }, 'RS'), 1);
assert.equal(found('sc', { '\u001e\u001e': entry(1) }, 'rs'), 0, 'only a lone control character');
assert.equal(found('sc', { space: entry(1) }, 'espace'), 1);
assert.equal(found('w', { left: entry(1) }, 'left'), 1);
assert.equal(
	found('w', { escape: entry(1), space: entry(1) }, 'espace'),
	0,
	'a word is its letters'
);
assert.equal(found('kc', { 49: entry(1), 12: entry(1) }, 'space'), 1);
assert.equal(found('kc', { 49: entry(1) }, 'mutated'), 0);
assert.equal(found('kc', { 999: entry(1) }, 'undefined'), 0);
assert.equal(found('sc', { 49: entry(1) }, 'space'), 0, 'only the key code tab reads codes');
page.context.window.keycode_layout = { 49: 'Barre' };
assert.equal(found('kc', { 49: entry(1) }, 'barre'), 1);
run('delete window.keycode_layout');
assert.equal(found('kc', { 49: entry(1) }, 'space'), 1);
page.context.window.keycode_layout = {};

// A no-break space inside a sequence is found by its name.
assert.equal(found('bg', { 'a\u00a0': entry(1), ab: entry(1) }, 'nbsp'), 1);
assert.equal(found('bg', { 'a\u202f': entry(1), ab: entry(1) }, 'nnbsp'), 1);
assert.equal(found('bg', { 'a[BS]': entry(1), ab: entry(1) }, 'retour'), 1);
assert.equal(
	found('bg', { 'a[F16]': entry(1), ab: entry(1) }, 'ab'),
	1,
	'a marker without a label'
);
// Each name follows the key after a space.
const searchable = (tab, key) => {
	run(`app_state.current_tab = '${tab}'`);
	page.context.__key = key;
	return run('build_searchable_key(__key, false)');
};
assert.equal(searchable('kc', '49'), '49 space');
assert.equal(searchable('sc', '\u001e'), '\u001e rs');
assert.equal(searchable('sc', 'space'), 'space espace');
assert.equal(searchable('bg', 'a[BS]'), 'a[bs] backspace retour arrière');

// The place of the words typed counts before the frequency.
draw('w', { w: { xxab: entry(50), ab: entry(1), xab: entry(9) } });
page.search('ab');
assert.deepEqual(
	page.rows().map((row) => row.key),
	['ab', 'xab', 'xxab']
);
assert.equal(page.text('total_rows'), '3 lignes');
page.search('x');
assert.equal(page.text('total_rows'), '2 lignes');
run("app_state.search_query = ''");

// An unknown distance counts as none, whichever way the rows come.
for (const codes of [
	['999', '12'],
	['12', '999']
]) {
	draw('kc', { kc: Object.fromEntries(codes.map((code) => [code, entry(1)])) });
	run("app_state.sort_col = 'km'; app_state.sort_asc = true; render_table()");
	page.paint();
	assert.ok(page.rows()[0].key.startsWith('kc 999'), codes.join());
}
run("app_state.sort_col = 'count'; app_state.sort_asc = false");

// One expansion is named like any number of them.
draw('w', { w: { a: entry(2, { synth_hs: 1, synth_llm: 1 }) } });
assert.match(page.rows()[0].count, /^2 \(1 HS, 1 /);

// A name already in the sequence is not written a second time.
assert.equal(found('sc', { left: entry(1) }, 'left'), 1);
assert.equal(found('sc', { left: entry(1) }, 'left left'), 0);
assert.equal(found('bg', { 'a[left]': entry(1) }, '] left'), 0);

// A shortcut logged with a marker travels like the key it names.
draw('sc', { sc: { '[return]': entry(1000), '[space]': entry(1000) } });
assert.equal(page.rowOf('[return]').km, '0,105 km');
assert.equal(page.rowOf('[space]').km, '0 km', 'the space bar is at rest, not unknown');
// So does a key the user's layout writes like a marker the board has no key for.
page.context.window.keycode_layout = { 12: '[Home]' };
draw('sc', { sc: { '[home]': entry(1000) } });
assert.equal(page.rows()[0].km, '0,029 km');
page.context.window.keycode_layout = {};

// With the case toggle, every alias keeps its capitals.
node('btn_case_sensitive').classList.add('active');
assert.equal(found('c', chars, 'Retour'), 1);
assert.equal(found('c', chars, 'retour'), 0);
assert.equal(found('sc', { '\u001e': entry(1) }, 'RS'), 1);
assert.equal(found('sc', { '\u001e': entry(1) }, 'rs'), 0);
assert.equal(found('bg', { 'a[left]': entry(1) }, 'Left'), 1);
assert.equal(found('bg', { 'a[left]': entry(1) }, ' left'), 0);
page.context.window.keycode_layout = { 12: 'Qq' };
assert.equal(found('kc', { 12: entry(1) }, 'Qq'), 1);
assert.equal(found('kc', { 12: entry(1) }, 'qq'), 0);
node('btn_case_sensitive').classList.remove('active');
assert.equal(found('kc', { 12: entry(1) }, 'qq'), 1);
page.context.window.keycode_layout = {};

// Without the toggle button the search does not look at capitals.
const toggle = page.elements.get('btn_case_sensitive');
page.elements.delete('btn_case_sensitive');
assert.equal(found('w', { Word: entry(1) }, 'word'), 1);
page.elements.set('btn_case_sensitive', toggle);

// A page without its table still counts the rows it would show.
const body = page.elements.get('metrics_table_body');
page.elements.delete('metrics_table_body');
page.elements.delete('metrics_table');
draw('w', { w: { a: entry(1) } });
assert.equal(page.text('total_rows'), '1 ligne');
page.elements.set('metrics_table_body', body);
page.show('w');
assert.equal(page.rows().length, 1);
page.elements.delete('total_rows');
page.elements.delete('total_occurrences');
for (const id of ['col_global_avg', 'col_global_wpm', 'col_global_acc', 'col_global_km'])
	page.elements.delete(id);
draw('w', { w: { a: entry(1, { time: 100 }) } });
assert.equal(page.rows()[0].avg, '100 ms');

// Today's counts still being read are asked for again with their tab.
let asked = 0;
page.context.request_partial_today_refresh = () => asked++;
run("app_state.today_partial_types = ['w']");
page.show('w');
assert.equal(asked, 1);
page.show('c');
assert.equal(asked, 1);
run('app_state.today_partial_types = undefined');
page.show('w');
assert.equal(asked, 1);

console.log('test-mutation-metrics-table-cells: PASS');
