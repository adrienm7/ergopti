// tools/test/test-mutation-metrics-table-heatmap.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Key Heatmap
 * DESCRIPTION:
 * The keyboard of physical presses: each key's color and ink follow its count,
 * its popup says its presses, holds, shortcuts and following letters, and the
 * function row can be shown.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { shared } = require('../lib/paths.cjs');
const fs = require('node:fs');
const { loadHeatmapPage } = require('./support/metrics-table-mutation-heatmap.cjs');
const { entry, listeningNode } = require('./support/metrics-table-mutation-page.cjs');

const page = loadHeatmapPage('mac');
const { run, node, lines, keyOf } = page;
// As a reader sees it: the catalogue's no-break spaces read as spaces.
const t = (key) => run(`_t(${JSON.stringify(key)})`).replace(/\s+/g, ' ');
const CAPTION = run("_t('ui_typing.heatmap_keys_title')");
page.context.window.keycode_layout = {};
page.context.window.metrics_manifest = {};
run('app_state.selected_apps = new Set(["Editor"])');

/** Draws the heatmap of these presses, by key code. */
function heatmap(counts, data = {}) {
	page.setData(data);
	page.context.__presses = Object.entries(counts).map(([key, count]) => ({ key, count }));
	run('render_kc_heatmap(__presses)');
}
const html = () => node('kc_heatmap_container').innerHTML;

// Without a single press, it says so instead of drawing a keyboard.
for (const nothing of [{}, { 0: 0 }, { 0: undefined }]) {
	heatmap(nothing);
	assert.ok(html().includes('id="kc_heatmap_unavailable" role="status"'));
	assert.ok(html().includes(run("escape_html(_t('ui_typing.heatmap_keys_unavailable'))")));
	assert.ok(html().includes(`<figcaption id="kc_heatmap_caption">${CAPTION}</figcaption>`));
}
assert.equal(page.drawn.size, 0);
assert.match(html(), /^<figure class="hm-figure">.*<\/figure>$/);

// ── Color and ink follow the count ───────────────────────────────────────────
const tint = (name) => ({ fill: `var(--subject-${name})`, ink: 'var(--scale-text)' });
const EMPTY = { fill: 'var(--scale-card)', ink: 'var(--scale-muted)' };
const FULL = { fill: 'var(--subject-accent)', ink: 'var(--scale-card)' };
heatmap({ 0: 1000, 1: 488, 2: 487, 3: 177, 4: 176, 5: 32, 6: 31, 7: 1 });
assert.ok(html().includes(CAPTION));
const paints = [0, 1, 2, 3, 4, 5, 6, 7, 8].map((kc) => ({ ...keyOf('hm_kc', kc).paint }));
assert.deepEqual(paints, [
	FULL,
	FULL,
	tint('heat-5'),
	tint('heat-5'),
	tint('heat-3'),
	tint('heat-3'),
	tint('heat-1'),
	tint('heat-1'),
	EMPTY
]);
// A board of one press wears the hue itself.
heatmap({ 0: 1 });
assert.deepEqual({ ...keyOf('hm_kc', 0).paint }, FULL);

// ── The popup ────────────────────────────────────────────────────────────────
heatmap({ 0: 30, 12: 10 });
assert.deepEqual(lines('hm_kc', 0), [
	'a (kc 0)',
	'Presses : 30',
	`${t('ui_typing.key_tip_freq')} 75.00%`
]);
assert.deepEqual(lines('hm_kc', 1).slice(1), [
	'Presses : 0',
	`${t('ui_typing.key_tip_freq')} 0.00%`
]);
assert.equal(keyOf('hm_kc', 0).name, 'a');
assert.ok(html().includes('a (kc 0) Presses : 30'), "the key's description says its popup");

// Taps and holds, summed over the applications in the period.
const hold = (tap, held, more = {}) => ({ tap, hold: held, ...more });
page.context.window.metrics_manifest = {
	'2026-10-13': {
		Editor: {
			kc_hold: {
				0: hold(30, 5, { s: 900, n: 4, m: 400 }),
				1: hold(10, 0),
				2: hold(0, 15, { s: 10, n: 0 }),
				3: hold(0, 0, { s: 50, n: 1, m: 50 }),
				4: {}
			}
		},
		Other: { kc_hold: { 0: hold(999, 999) } },
		Empty: {}
	},
	'2026-10-14': { Editor: { kc_hold: { 0: hold(30, 0, { s: 100, n: 1, m: 100 }) } } }
};
heatmap({ 0: 70, 2: 30 });
const TAPS = (n, pct) => ` Tap : ${n} (${pct}% des taps)`.trim();
const HOLDS = (n, pct) => `Hold : ${n} (${pct}% des holds)`;
assert.deepEqual(lines('hm_kc', 0), [
	'a (kc 0)',
	'Tap + hold : 70',
	TAPS(60, '85.71'),
	HOLDS(5, '25.00'),
	`${t('ui_typing.key_tip_freq_total')} 70.00%`,
	`${t('ui_typing.key_tip_avg_dur')} 200 ms (max 400)`
]);
assert.deepEqual(lines('hm_kc', 1).slice(1, 4), [
	'Tap + hold : 0',
	TAPS(10, '14.29'),
	HOLDS(0, '0.00')
]);
assert.equal(lines('hm_kc', 1).length, 5, 'no duration was measured');
assert.deepEqual(lines('hm_kc', 2).slice(2, 4), [TAPS(0, '0.00'), HOLDS(15, '75.00')]);
assert.equal(lines('hm_kc', 3)[1], 'Presses : 0', 'neither tapped nor held');
assert.equal(lines('hm_kc', 4)[1], 'Presses : 0');

// A key only tapped, or only held, among keys that never were the other.
for (const [counts, expected] of [
	[hold(4, 0), [TAPS(4, '100.00'), HOLDS(0, '0.00')]],
	[hold(0, 4), [TAPS(0, '0.00'), HOLDS(4, '100.00')]]
]) {
	page.context.window.metrics_manifest = { '2026-10-13': { Editor: { kc_hold: { 0: counts } } } };
	heatmap({ 0: 4 });
	assert.deepEqual(lines('hm_kc', 0).slice(2, 4), expected);
}
const foreach = page.context._foreach_filtered_app;
page.context._foreach_filtered_app = undefined;
heatmap({ 0: 4 });
assert.equal(lines('hm_kc', 0)[1], 'Presses : 4', 'a page without the applications still draws');
page.context._foreach_filtered_app = foreach;
page.context.window.metrics_manifest = {};

// Shortcuts that used the key: the four most used combinations.
const sc = {
	'cmd+a': entry(5),
	'Shift + A': entry(9),
	'ctrl+a': entry(1),
	'alt+a': entry(7),
	'fn+a': entry(3),
	'shift+cmd+s': entry(2),
	'cmd+ctrl': entry(50),
	'q+a': entry(60),
	a: entry(70),
	'cmd+zz': entry(80),
	'cmd+s': {}
};
heatmap({ 0: 1 }, { sc });
assert.deepEqual(lines('hm_kc', 0).slice(3), [
	'Combos modificateurs :',
	'shift : 9',
	'alt : 7',
	'cmd : 5',
	'fn : 3'
]);
assert.deepEqual(lines('hm_kc', 1).slice(3), [
	'Combos modificateurs :',
	'shift+cmd : 2',
	'cmd : 0'
]);
assert.equal(lines('hm_kc', 12).length, 3, 'a key no shortcut used');
heatmap({ 0: 1 }, { sc: { 'cmd+s': entry(1), 'cmd+S ': entry(2) } });
assert.equal(lines('hm_kc', 1)[4], 'cmd : 3', 'the same combination adds up');

// The letters most often typed after it, the three first.
const bg = {
	as: entry(5),
	at: entry(9),
	'a ': entry(7),
	'a\u00a0': entry(1),
	ab: entry(2),
	sat: entry(99),
	s: entry(99),
	a: entry(99),
	sa: {}
};
heatmap({ 0: 1 }, { bg });
assert.deepEqual(lines('hm_kc', 0).slice(3), [
	'Top lettres suivantes :',
	'T : 9',
	'Espace : 7',
	'S : 5'
]);
assert.deepEqual(lines('hm_kc', 1).slice(3), ['Top lettres suivantes :', 'A : 0']);
heatmap({ 0: 1 }, { bg: { 'a\u00a0': entry(1), 'a<': entry(1) } });
assert.deepEqual(lines('hm_kc', 0).slice(4), ['NBSP : 1', '&lt; : 1']);
assert.equal(lines('hm_kc', 49).length, 3, 'a named key has no following letters');
// The layout's capital is looked up in small letters.
page.context.window.keycode_layout = { 0: 'A', 1: '<', 49: 'space', 2: '' };
heatmap({ 0: 1 }, { bg: { ab: entry(4) }, sc: { 'cmd+a': entry(2) } });
assert.deepEqual(lines('hm_kc', 0).slice(3), [
	'Combos modificateurs :',
	'cmd : 2',
	'Top lettres suivantes :',
	'B : 4'
]);
assert.equal(lines('hm_kc', 1)[0], '&lt; (kc 1)', "a layout's label is text");
assert.equal(lines('hm_kc', 2)[0], '2 (kc 2)', 'a key without a label is named by its code');
assert.equal(keyOf('hm_kc', 2).name, '2');
page.context.window.keycode_layout = {};

// ── Small and missing figures ────────────────────────────────────────────────
heatmap({ 0: 5, 1: undefined });
assert.deepEqual(lines('hm_kc', 1).slice(1), [
	'Presses : 0',
	`${t('ui_typing.key_tip_freq')} 0.00%`
]);
assert.equal(lines('hm_kc', 0)[2], `${t('ui_typing.key_tip_freq')} 100.00%`);
page.setData({ kc_physical: { 0: { count: 2 }, 1: {} } });
run('render_kc_heatmap(physical_heatmap_presses())');
assert.equal(lines('hm_kc', 1)[1], 'Presses : 0');
const holds = (kc_hold) => {
	page.context.window.metrics_manifest = { '2026-10-13': { Editor: { kc_hold } } };
	heatmap({ 0: 1 });
	return lines('hm_kc', 0);
};
// One tap and one hold are figures like any other.
let popup = holds({ 0: hold(1, 0, { s: 10, n: 1, m: 10 }) });
assert.deepEqual(popup.slice(2, 4), [TAPS(1, '100.00'), HOLDS(0, '0.00')]);
assert.equal(popup[5], `${t('ui_typing.key_tip_avg_dur')} 10 ms (max 10)`);
popup = holds({ 0: hold(0, 1) });
assert.deepEqual(popup.slice(2, 4), [TAPS(0, '0.00'), HOLDS(1, '100.00')]);
// A counter a source does not hold adds nothing.
assert.equal(
	holds({ 0: hold(1, 0, { n: 2, s: 20 }) })[5],
	`${t('ui_typing.key_tip_avg_dur')} 10 ms (max 0)`
);
assert.equal(holds({ 0: hold(1, 0, { s: 7 }) }).length, 5, 'no duration without a measure');
assert.equal(
	holds({ 0: hold(1, 0, { n: 1, m: 5 }) })[5],
	`${t('ui_typing.key_tip_avg_dur')} 0 ms (max 5)`
);
page.context.window.metrics_manifest = {};

// A rule separates each part of the popup, and the board is captioned.
heatmap({ 0: 1 }, { sc: { 'cmd+a': entry(1) }, bg: { as: entry(1) } });
const rule = `<hr style="border-color:${run("ThemeTokens.color('grey-444')")};margin:3px 0"><br>`;
for (const part of ['Combos modificateurs', 'Top lettres suivantes'])
	assert.ok(keyOf('hm_kc', 0).tip_html.includes(`${rule}${part}`), part);
assert.ok(html().includes('<figcaption id="kc_heatmap_caption">'));
assert.ok(html().includes('max-width:220px'));

// ── The function row ─────────────────────────────────────────────────────────
const codes = () => [...page.drawn.get('hm_kc').keys.keys()];
const button = listeningNode();
let sfb = 0;
page.context._render_sfb_heatmap_with_toggle = () => sfb++;
page.setData({ kc_physical: { 0: { count: 3 }, 53: {} } });
run('render_kc_heatmap(physical_heatmap_presses())');
assert.ok(!codes().includes('53') && !codes().includes('122'), 'hidden at first');
assert.ok(codes().includes('18'), 'the digit row stays');
const without = run('heatmap_geometry().geometry.keys.length');
page.drawn.clear();
page.context.__button = button;
run('toggle_function_row(__button)');
assert.ok(codes().includes('53') && codes().includes('122'));
assert.equal(run('heatmap_geometry().geometry.keys.length'), codes().length);
assert.ok(codes().length > without);
assert.equal(button.classList.contains('active'), true);
assert.equal(button.getAttribute('aria-pressed'), 'true');
assert.equal(lines('hm_kc', 0)[1], 'Presses : 3');
assert.equal(sfb, 1, 'the other keyboard is redrawn too');
run('toggle_function_row(__button)');
assert.ok(!codes().includes('53'));
assert.equal(button.classList.contains('active'), false);
assert.equal(button.getAttribute('aria-pressed'), 'false');
assert.equal(run('heatmap_geometry().geometry.keys.length'), without);

// A label outside the basic plane is one letter: what follows it is listed.
{
	page.context.window.keycode_layout = { 0: '\u{1d54f}' };
	heatmap({ 0: 1 }, { bg: { '\u{1d54f}a': entry(4) } });
	assert.deepEqual(lines('hm_kc', 0).slice(3), ['Top lettres suivantes :', 'A : 4']);
}

// A capital whose small form is two code points still finds what follows it.
{
	page.context.window.keycode_layout = { 0: '\u0130' };
	heatmap({ 0: 1 }, { bg: { '\u0130a': entry(4) } });
	assert.deepEqual(lines('hm_kc', 0).slice(3), ['Top lettres suivantes :', 'A : 4']);
}

// A projection without presses has none to show.
page.setData({});
run('delete app_state.data.kc_physical');
assert.equal(run('physical_heatmap_presses().length'), 0);
page.elements.delete('kc_heatmap_container');
run('render_kc_heatmap([{ key: "0", count: 1 }])');

// ── In English ───────────────────────────────────────────────────────────────
{
	const english = loadHeatmapPage();
	english.context._i18n_strings = JSON.parse(
		fs.readFileSync(shared('core', 'i18n', 'data', 'locales', 'en.json'), 'utf8')
	);
	english.context.__presses = [{ key: '0', count: 4 }];
	english.run(`app_state.data = { kc: {}, bg: {} }; render_kc_heatmap(__presses)`);
	assert.deepEqual(english.lines('hm_kc', 0).slice(1), ['Presses: 4', 'Freq.: 100.00%']);
	assert.doesNotMatch(
		english.node('kc_heatmap_container').innerHTML,
		/Appuis|Combos modif|lettres/
	);
}

// Every closing bold tag of a popup closes one that was opened.
{
	heatmap({ 0: 3 });
	const tip = keyOf('hm_kc', 0).tip_html;
	assert.equal(tip.split('</b>').length, tip.split('<b>').length, tip);
	assert.ok(tip.includes('<b>100.00%</b>'), 'the frequency is bold like the other figures');
}

console.log('test-mutation-metrics-table-heatmap: PASS');
