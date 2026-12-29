// tools/test/test-mutation-metrics-table-keyboard.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Heatmap Keyboard Shape and Caps
 * DESCRIPTION:
 * Where each key of the heatmap's keyboard sits and how wide it is, and what
 * its cap reads on a Mac and on a PC.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadHeatmapPage } = require('./support/metrics-table-mutation-heatmap.cjs');

const page = loadHeatmapPage('mac');
const { run } = page;

/** Each key's place on the board: left, top, width, height. */
const places = () =>
	Object.fromEntries(
		JSON.parse(run('JSON.stringify(heatmap_geometry().geometry.keys)')).map((key) => [
			key.id.slice(2),
			[key.x, key.y, key.w ?? 1, key.h ?? 1]
		])
	);

const board = places();
const expected = {
	10: [0, 0, 1, 1],
	18: [1, 0, 1, 1],
	51: [13, 0, 1.5, 1],
	48: [0, 1, 1.5, 1],
	12: [1.5, 1, 1, 1],
	57: [0, 2, 1.75, 1],
	0: [1.75, 2, 1, 1],
	56: [0, 3, 1.25, 1],
	50: [1.25, 3, 1, 1],
	60: [12.25, 3, 2.25, 1],
	63: [0, 4, 1, 1],
	55: [3, 4, 1.25, 1],
	49: [4.25, 4, 5, 1],
	54: [9.25, 4, 1.25, 1],
	126: [12.5, 4, 1, 0.5],
	125: [12.5, 4.5, 1, 0.5],
	123: [11.5, 4, 1, 1],
	36: [13.5, 1, 1, 2]
};
for (const [kc, place] of Object.entries(expected)) assert.deepEqual(board[kc], place, `key ${kc}`);
// The ISO Return is an L: its lower row starts after the key beside it.
const enter = JSON.parse(run('JSON.stringify(heatmap_geometry().geometry.keys)')).find(
	(key) => key.id === 'kc36'
);
assert.deepEqual(enter.bottom, { x: 13.75, w: 0.75 });
assert.equal(run('heatmap_geometry()'), run('heatmap_geometry()'), 'the board is built once');

// ── The words on the caps ────────────────────────────────────────────────────
const cap = (kc, names = {}) => {
	page.context.__names = names;
	return JSON.parse(run(`JSON.stringify(heatmap_key_label('${kc}', __names))`));
};
const t = (key) => run(`_t(${JSON.stringify(key)})`);
const MAC = { 53: '⎋', 36: '⏎', 48: '⇥', 51: '⌫', 56: '⇧', 60: '⇧', 57: '⇪', 49: '␣' };
Object.assign(MAC, { 59: '⌃', 55: '⌘', 54: '⌘', 58: '⌥', 61: '⌥', 63: 'Fn', 114: '?' });
Object.assign(MAC, { 123: '←', 124: '→', 125: '↓', 126: '↑', 76: '↵' });
for (const [kc, label] of Object.entries(MAC)) assert.equal(cap(kc).label_disp, label, `mac ${kc}`);

const PC = { 51: '←', 49: '␣', 63: 'Ctrl', 59: 'Fn', 58: 'Win', 55: 'Alt', 54: 'AltGr' };
Object.assign(PC, { 61: 'Menu', 114: '?', 123: '←', 124: '→', 125: '↓', 126: '↑', 76: '↵' });
const translated = { 53: 'esc', 36: 'enter', 48: 'tab', 56: 'shift', 60: 'shift', 57: 'caps' };
for (const [kc, name] of Object.entries(translated)) PC[kc] = t(`ui_typing.key_${name}`);
for (const os of ['win', 'linux']) {
	page.context.window.driver_meta = { os };
	for (const [kc, label] of Object.entries(PC))
		assert.equal(cap(kc).label_disp, label, `${os} ${kc}`);
}
page.context.window.driver_meta = { os: 'mac' };

// Any other key: the layout's name in capitals, a long one cut to five letters.
assert.deepEqual(cap('12'), { label_raw: 'q', label_disp: 'Q' });
assert.deepEqual(cap('12', { 12: 'é' }), { label_raw: 'é', label_disp: 'É' });
assert.deepEqual(cap('115', { 115: 'sixsix' }), { label_raw: 'sixsix', label_disp: 'SIXSIX' });
assert.equal(cap('115', { 115: 'sevenxx' }).label_disp, 'SEVEN…');
assert.deepEqual(cap('9999'), { label_raw: '', label_disp: '' });
// A key without a cap label is still drawn and named by its code.
page.context.window.keycode_layout = { 12: '' };
page.setData({ kc_physical: { 12: { count: 2 } } });
run('render_kc_heatmap(physical_heatmap_presses())');
assert.equal(page.keyOf('hm_kc', 12).label, '');
assert.equal(page.keyOf('hm_kc', 12).name, '12');
assert.equal(page.keyOf('hm_kc', 0).name, 'a', 'the standard names fill the gaps');

// ── The drawn figure ─────────────────────────────────────────────────────────
page.context.window.keycode_layout = { 12: 'q', 2: '' };
page.setData({ kc_physical: { 12: { count: 1 } } });
run('render_kc_heatmap(physical_heatmap_presses())');
const figure = page.node('kc_heatmap_container').innerHTML;
const key = (kc) =>
	figure.split('<g class="keyviz-key').find((part) => part.includes(`data-key-id="kc${kc}"`));
assert.match(key(12), />Q<\/text>/, 'the cap reads the label');
assert.match(key(12), /<text class="[^"]*keyviz-slot-single[^"]*" x="27" /, 'alone in its middle');
assert.ok(!key(12).includes('keyviz-blank'));
assert.ok(key(2).includes('keyviz-blank'), 'a key without a label types nothing');
for (const style of [
	'--keyviz-key-bg: var(--subject-accent)',
	'--keyviz-text: var(--scale-card)',
	'--keyviz-key-top: transparent',
	'--keyviz-key-hover: transparent',
	'--keyviz-key-border: var(--scale-border)'
])
	assert.ok(key(12).includes(style), style);
assert.match(
	figure,
	/^<figure class="hm-figure keyviz-root"><figcaption id="kc_heatmap_caption">[^<]+<\/figcaption><div class="hm-drawing keyviz-board"><svg /
);
assert.match(figure, /<\/svg><\/div><div id="hm_kc_\d+"/, 'the popups follow the board');
assert.ok(figure.includes('id="hm_kc_board'));
assert.match(figure, /<\/div><\/figure>$/);
const popup = /<div id="hm_kc_12"([^>]*)>(.*?)<\/div>/.exec(figure);
assert.ok(popup[2].startsWith('<b>q</b> (kc 12)'), 'nothing precedes the popup words');
for (const part of [
	'class="hm-tooltip" role="tooltip" aria-hidden="true"',
	'display:none;position:fixed;',
	'background:var(--tooltip-bg);',
	'max-width:220px;'
])
	assert.ok(popup[1].includes(part), part);
page.context.window.keycode_layout = {};

// The popup's words as a screen reader hears them.
const heard = (html) => {
	page.context.__html = html;
	return run('heatmap_tip_text(__html)');
};
assert.equal(
	heard('<b>a</b><br>two<hr style="x">three</td><td>four</td><td>five</td></tr>'),
	'a two three four five'
);
assert.equal(heard('x<br/>y</td>z'), 'x y z');
assert.equal(
	heard(' &nbsp;a&nbsp;b &amp; &lt;i&gt; &quot;q&quot; &#39;s&#39; '),
	'a b & <i> "q" \'s\''
);
assert.equal(heard('&amp;lt;'), '<', 'entities are read one after the other');
assert.equal(heard('a  \n b'), 'a b', 'runs of spaces read as one');

console.log('test-mutation-metrics-table-keyboard: PASS');
