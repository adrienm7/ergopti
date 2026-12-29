// tools/test/test-mutation-metrics-table-sfb.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Same-Finger Heatmap
 * DESCRIPTION:
 * The keyboard of same-finger bigrams: each key's color follows its count, and
 * its popup lists every pair its finger can type with the pair's shares.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadHeatmapPage } = require('./support/metrics-table-mutation-heatmap.cjs');

const page = loadHeatmapPage('mac');
const { run, node, lines, keyOf } = page;
const t = (key) => run(`_t(${JSON.stringify(key)})`).replace(/\s+/g, ' ');
const color = (name) => run(`ThemeTokens.color('${name}')`);
page.context.window.keycode_layout = {};

/** Draws the heatmap of these totals, pairs and presses, by key code. */
function sfb(totals, pairs = {}, presses = {}) {
	page.context.__sfb = [totals, pairs, presses];
	run('render_sfb_heatmap(...__sfb)');
}
const pair = (partner_kc, count) => ({ partner_kc, count });
const COLUMNS = ['sfb_pairs_col_pair', 'sfb_pairs_col_count', 'sfb_pairs_col_share_key'];
COLUMNS.push('sfb_pairs_col_rate', 'sfb_pairs_col_share_total');
const head = () => `${COLUMNS.map((key) => t(['ui_typing', key].join('.'))).join(' | ')} |`;
const NONE = '— | — | — | — |';

// E (14) shares the middle finger with D, X, 3 and F3.
sfb(
	{ 14: 30, 2: 10, 8: 10, 0: 1 },
	{ 14: [pair('14', 4), pair('2', 6), pair('2', 2)], 2: [pair('14', 8)] },
	{ 14: { count: 200 }, 2: { count: 0 }, 8: {} }
);
assert.deepEqual(lines('hm_sfb', 14), [
	'e (kc 14)',
	'Occurrences : 200',
	'SFBs : 30 — taux : 15.0%',
	head(),
	'ed | 8 | 27% | 4.0% | 29.09% |',
	'ee | 4 | 13% | 2.0% | 14.55% |',
	`ex | ${NONE}`,
	`e3 | ${NONE}`,
	`ef3 | ${NONE}`
]);
assert.deepEqual(lines('hm_sfb', 2).slice(0, 6), [
	'd (kc 2)',
	'Occurrences : 0',
	'SFBs : 10 — taux : 0.0%',
	head(),
	'de | 8 | 80% | 0.0% | 29.09% |',
	`dd | ${NONE}`
]);
assert.equal(lines('hm_sfb', 8)[1], 'Occurrences : 0');
// A key of no column only has itself to repeat, and no SFB line without one.
assert.deepEqual(lines('hm_sfb', 49), [
	'space (kc 49)',
	'Occurrences : 0',
	head(),
	`spacespace | ${NONE}`
]);
assert.equal(keyOf('hm_sfb', 14).name, 'e');
assert.equal(keyOf('hm_sfb', 14).label, 'E');

// A pair typed reads bright, one never typed reads dim.
const tip = keyOf('hm_sfb', 14).tip_html;
const rowOf = (name) => tip.split('<tr>').find((row) => row.includes(`>${name}</td>`));
const colours = (name) => [...rowOf(name).matchAll(/;color:([^;"]+)/g)].map((match) => match[1]);
assert.notEqual(color('grey-ddd'), color('grey-555'));
assert.deepEqual(colours('ed').slice(0, 2), [color('grey-ddd'), color('grey-ddd')]);
assert.deepEqual(colours('ex').slice(0, 2), [color('grey-555'), color('grey-555')]);
// Each cell's style is a complete declaration list, its color closed like the rest.
for (const [name, grey] of [
	['ed', 'grey-ddd'],
	['ex', 'grey-555']
]) {
	assert.ok(rowOf(name).includes(`<td style="padding:1px 6px 1px 0;color:${color(grey)};">`), name);
	assert.ok(
		rowOf(name).includes(`<td style="padding:1px 4px;text-align:end;color:${color(grey)};">`),
		name
	);
}

// The paint follows the key with the most.
assert.deepEqual(
	{ ...keyOf('hm_sfb', 14).paint },
	{
		fill: 'var(--subject-accent)',
		ink: 'var(--scale-card)'
	}
);
assert.equal(keyOf('hm_sfb', 49).paint.fill, 'var(--scale-card)');
sfb({ 14: 1000, 2: 1 });
assert.equal(keyOf('hm_sfb', 2).paint.fill, 'var(--subject-heat-1)');
sfb({ 2: 1 });
assert.equal(keyOf('hm_sfb', 2).paint.fill, 'var(--subject-accent)');
// No pair at all: every share reads « — » and the board stays blank.
sfb({});
assert.equal(keyOf('hm_sfb', 2).paint.fill, 'var(--scale-card)');
assert.equal(lines('hm_sfb', 2).at(-1), `df3 | ${NONE}`);

// Shares are of the key's own total, of its presses and of every pair typed.
sfb({ 14: 8, 2: 8 }, { 14: [pair('2', 8)], 2: [pair('14', 8)] }, { 14: { count: 3 } });
assert.equal(lines('hm_sfb', 14)[4], 'ed | 8 | 100% | 266.7% | 100.00% |');
assert.equal(lines('hm_sfb', 2)[4], 'de | 8 | 100% | 0.0% | 100.00% |');
// A key whose totals were not counted still lists its pairs.
sfb({}, { 14: [pair('2', 1)] }, { 14: { count: 1 } });
assert.equal(lines('hm_sfb', 14)[3], 'ed | 1 | 0% | 100.0% | 0.00% |');

// The caption, the popups and their layout names reach the page as text.
const html = () => node('sfb_heatmap_container').innerHTML;
assert.ok(
	html().includes(
		`<figcaption id="sfb_heatmap_caption">${run("_t('ui_typing.heatmap_sfb_title')")}`
	)
);
assert.ok(html().includes('id="hm_sfb_14"'));
assert.ok(html().includes('max-width:280px'));
assert.ok(html().includes('<style scoped>'));
page.context.window.keycode_layout = { 14: '<', 2: '', 7: '&' };
sfb({ 14: 4, 7: 4 }, { 14: [pair('7', 4)] });
assert.equal(lines('hm_sfb', 14)[0], '&lt; (kc 14)');
assert.equal(lines('hm_sfb', 14)[4], '&lt;&amp; | 4 | 100% | 0.0% | 100.00% |');
assert.equal(keyOf('hm_sfb', 2).name, '2');
assert.equal(lines('hm_sfb', 2)[0], '2 (kc 2)');
// A partner the user's layout does not name keeps its standard name, a label-less
// layout falls back to the standard names altogether.
page.context.window.keycode_layout = { 14: 'é' };
sfb({ 14: 1 }, { 14: [pair('2', 1)] });
assert.ok(lines('hm_sfb', 14)[4].startsWith('éd |'));
run('delete window.keycode_layout');
sfb({ 14: 1 }, { 14: [pair('2', 1)] });
assert.ok(lines('hm_sfb', 14)[4].startsWith('ed |'));

// The largest count is the largest, wherever its key comes.
page.context.window.keycode_layout = {};
sfb({ 2: 30, 14: 1 });
assert.equal(keyOf('hm_sfb', 2).paint.fill, 'var(--subject-accent)');
assert.equal(keyOf('hm_sfb', 14).paint.fill, 'var(--subject-heat-3)');
// One SFB on one press is a full share.
sfb({ 14: 1 }, { 14: [pair('2', 1)] }, { 14: { count: 1 } });
assert.equal(lines('hm_sfb', 14)[2], 'SFBs : 1 — taux : 100.0%');
assert.equal(lines('hm_sfb', 14)[4], 'ed | 1 | 100% | 100.0% | 200.00% |');
// A key without a label repeats under its code.
page.context.window.keycode_layout = { 2: '' };
sfb({ 2: 2 }, { 2: [pair('2', 2)] });
assert.equal(lines('hm_sfb', 2)[4], '22 | 2 | 100% | 0.0% | 100.00% |');
page.context.window.keycode_layout = {};

// The pairs are a table, each share column explained.
sfb({ 14: 1 }, { 14: [pair('2', 1)] });
const table = keyOf('hm_sfb', 14).tip_html;
assert.match(table, /<table style="[^"]+"><tr style="color:[^"]+">.*<\/tr><\/table>$/);
for (const key of ['sfb_share_key_tooltip', 'tooltip_sfb_rate', 'sfb_share_total_tooltip'])
	assert.ok(
		table.includes(`title="${run(`escapeHtml(_t('${['ui_typing', key].join('.')}'))`)}"`),
		key
	);

page.elements.delete('sfb_heatmap_container');
run('render_sfb_heatmap({}, {}, {})');

console.log('test-mutation-metrics-table-sfb: PASS');
