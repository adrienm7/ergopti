// tools/test/test-mutation-metrics-table-characters.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Characters and Modifiers Tabs
 * DESCRIPTION:
 * The characters tab counts every character typed, also those only met in a
 * sequence or only logged as a lone key. The modifiers tab adds the modifier
 * keys pressed, the capitals typed and the shortcuts.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadTablePage, entry } = require('./support/metrics-table-mutation-page.cjs');

const page = loadTablePage();
const { run, node } = page;
const list = () => JSON.parse(run('JSON.stringify(app_state.rendered_list)'));
const item = (key) => list().find((row) => row.key === key);
const counts = () => Object.fromEntries(list().map((row) => [row.key, row.count]));
const t = (key) => run(`_t(${JSON.stringify(key)})`);
node('pause_threshold').value = '2000';
node('btn_toggle_hs').classList.remove('active');
node('btn_toggle_llm').classList.remove('active');

function draw(tab, data) {
	page.setData(data);
	page.show(tab);
}

// ── Characters ───────────────────────────────────────────────────────────
const full = {
	count: 10,
	time: 1000,
	errors: 1,
	accuracy_errors: 2,
	synth_hs: 1,
	synth_llm: 2,
	synth_other: 3
};
draw('c', {
	c: {
		a: full,
		'a\u00a0?': entry(4, { time: 999, accuracy_errors: 4, synth_hs: 1, synth_llm: 1 }),
		'[bs]': entry(2, { time: 50 }),
		'[BS]x': entry(3),
		'\u001fz': entry(100),
		'\u007f': entry(100),
		'\ufeff': entry(100),
		'\u0000': entry(100),
		' ': entry(7)
	}
});
assert.deepEqual(counts(), { a: 14, '\u00a0': 4, '?': 4, '[BS]': 5, x: 3, ' ': 7 });
const a = item('a');
assert.deepEqual(
	[a.synth_hs, a.synth_llm, a.synth_other, a.manual_count, a.acc],
	[2, 3, 3, 6, (12 / 14) * 100]
);
assert.equal(a.avg, 1000 / 6, 'only the delays of the character typed alone');
assert.equal(item('\u00a0').avg, 0);
assert.equal(item('\u00a0').acc, 100, 'a sequence says nothing of one character');
assert.deepEqual([item('[BS]').avg, item('[BS]').count], [10, 5]);
assert.equal(page.text('total_occurrences'), `37 (${t('ui_typing.table_mode_raw')})`);

// The badge says which text the total counts, from the two source toggles.
const badge = (hs, llm) => {
	node('btn_toggle_hs').classList[hs ? 'add' : 'remove']('active');
	node('btn_toggle_llm').classList[llm ? 'add' : 'remove']('active');
	page.show('c');
	return page.text('total_occurrences').replace(/^\d+ /, '');
};
assert.equal(badge(true, true), `(${t('ui_typing.table_mode_output')})`);
assert.equal(badge(true, false), `(${t('ui_typing.table_mode_mixed')})`);
assert.equal(badge(false, true), `(${t('ui_typing.table_mode_mixed')})`);
assert.equal(badge(false, false), `(${t('ui_typing.table_mode_raw')})`);

// Keys logged only as a lone shortcut or a key code are characters too, once.
draw('c', {
	c: { ' ': entry(5), '[TAB]': entry(1) },
	sc: {
		left: entry(6, { time: 600 }),
		Backspace: entry(2),
		'[F1]': entry(3),
		space: entry(50),
		tab: entry(60),
		'[tab]': entry(61),
		'cmd+left': entry(70),
		f16: entry(80),
		'x[f1]': entry(81),
		'[f1]x': entry(82)
	},
	kc: {
		123: entry(90),
		124: entry(4, { time: 400 }),
		51: entry(91),
		0: entry(92),
		4000: entry(93)
	}
});
assert.deepEqual(counts(), {
	' ': 5,
	'[TAB]': 1,
	'[LEFT]': 6,
	'[BS]': 2,
	'[F1]': 3,
	'[RIGHT]': 4
});
assert.equal(item('[LEFT]').avg, 100, 'a lone key keeps its delays');
assert.equal(item('[RIGHT]').avg, 100);

// A lone marker key outside the named ones is a character; a lone letter logged
// as a shortcut is not typed text.
draw('c', { sc: { '[F16]': entry(2), q: entry(9) } });
assert.deepEqual(counts(), { '[F16]': 2 });

// A sequence holding a control character is left out whole, not character by one.
for (const control of ['\u0000', '\u001f', '\u007f', '\ufeff']) {
	draw('c', { c: { [`q${control}`]: entry(3), '\u0080': entry(1), ' ': entry(2) } });
	assert.deepEqual(counts(), { '\u0080': 1, ' ': 2 }, escape(control));
}

// Counters a source does not hold add nothing.
draw('c', { c: { '[bs]': { count: 2, time: 100 }, '[BS]': { count: 3 }, z: {} } });
assert.deepEqual([item('[BS]').avg, item('[BS]').count, item('z').count], [20, 5, 0]);

// A layout of a single named key is used too.
page.context.window.keycode_layout = { 9999: 'End' };
draw('c', { kc: { 9999: entry(3) } });
assert.deepEqual(counts(), { '[END]': 3 });
page.context.window.keycode_layout = {};

// The user's layout names the key codes first, the standard names the rest.
page.context.window.keycode_layout = { 0: 'Home', 9999: 'End' };
draw('c', { kc: { 0: entry(2), 9999: entry(3), 126: entry(4), 5000: entry(5) } });
assert.deepEqual(counts(), { '[HOME]': 2, '[END]': 3, '[UP]': 4 });
page.context.window.keycode_layout = {};
draw('c', { kc: { 0: entry(2), 126: entry(4) } });
assert.deepEqual(counts(), { '[UP]': 4 });
run('delete window.keycode_layout');
page.show('c');
assert.deepEqual(counts(), { '[UP]': 4 });
page.context.window.keycode_layout = {};
page.setData({ c: { a: entry(1) } });
run('delete app_state.data.sc; delete app_state.data.kc');
page.show('c');
assert.deepEqual(counts(), { a: 1 });

// ── Modifiers ────────────────────────────────────────────────────────────
run(`app_state.selected_apps = new Set(['Editor']);
	app_state.historical_cache = { c: {
		A: { c: 100, hs: 20, llm: 30, o: 10 },
		Z: { c: 1 }, '@': { c: 1000 }, '[': { c: 1000 }, a: { c: 1000 }, AB: { c: 1000 },
		B: {}, C: { c: 1, hs: 5 }
	} };
	app_state.today_live_data = {
		Editor: { c: { D: { c: 1000 } } },
		Unknown: { c: { E: { c: 2000 } } },
		Other: { c: { F: { c: 4000 } } },
		Empty: null
	};`);
const shift = (hs, llm) => {
	node('btn_toggle_hs').classList[hs ? 'add' : 'remove']('active');
	node('btn_toggle_llm').classList[llm ? 'add' : 'remove']('active');
	return run('count_uppercase_shift()');
};
// A: 10 of another source, 40 by hand, 20 expanded, 30 from the assistant.
assert.equal(shift(false, false), 3051);
assert.equal(shift(true, false), 3076);
assert.equal(shift(false, true), 3081);
assert.equal(shift(true, true), 3106);
assert.equal(shift(false, false), 3051);
draw('mods', {});
assert.deepEqual(counts(), { shift: 3051 });
run('app_state.historical_cache = null; app_state.today_live_data = null');
assert.equal(shift(false, false), 0);
run(`app_state.historical_cache = {}; app_state.today_live_data = { Editor: {} }`);
assert.equal(shift(false, false), 0);
page.show('mods');
assert.deepEqual(counts(), {}, 'no modifier, no row');

run(
	`app_state.historical_cache = { c: null }; app_state.today_live_data = { Editor: { c: null } }`
);
assert.equal(shift(false, false), 0, 'a source without characters counts nothing');

// A modifier pressed alone and used in shortcuts sums the two.
draw('mods', {
	kc: { 55: entry(4) },
	sc: { 'cmd+a': entry(6, { time: 1000, accuracy_errors: 1 }) }
});
const cmd = item('cmd');
assert.deepEqual(
	[cmd.count, cmd.avg, cmd.acc, cmd.synth_hs, cmd.synth_llm, cmd.synth_other],
	[10, 100, 90, 0, 0, 0]
);
run(`app_state.historical_cache = { c: { A: { c: 1 } } }`);
draw('mods', { sc: { 'shift+a': entry(9, { time: 1000, accuracy_errors: 1 }) } });
const held = item('shift');
assert.deepEqual(
	[held.count, held.avg, held.acc, held.synth_hs, held.synth_llm, held.synth_other],
	[10, 100, 90, 0, 0, 0],
	'one capital and nine shortcuts'
);
run('app_state.historical_cache = null; app_state.today_live_data = null');

// Each modifier key pressed alone, then the capitals, then the shortcuts.
const CODES = { 54: 1, 55: 2, 56: 4, 60: 8, 58: 16, 61: 32, 59: 64, 62: 128, 57: 256, 63: 512 };
const kc = Object.fromEntries(Object.entries(CODES).map(([code, n]) => [code, entry(n)]));
draw('mods', { kc: { ...kc, 0: entry(5000), 53: {} } });
assert.deepEqual(counts(), {
	cmd: 3,
	shift: 12,
	alt: 48,
	ctrl: 192,
	capslock: 256,
	fn: 512
});
run(`app_state.historical_cache = { c: { A: { c: 1000 } } }`);
page.show('mods');
assert.equal(item('shift').count, 1012, 'capitals add to the Shift key');
run('app_state.historical_cache = null');
draw('mods', { kc: { 55: {} } });
assert.deepEqual(counts(), { cmd: 0 });

const combo = (n) => ({
	count: n,
	time: 100 * n,
	errors: n,
	accuracy_errors: n,
	synth_hs: n,
	synth_llm: 2 * n,
	synth_other: 3 * n
});
draw('mods', {
	sc: {
		'Shift + Cmd+a': combo(10),
		'cmd+shift+b': combo(1),
		'fn+alt+x': combo(2),
		'ctrl+': entry(3),
		tab: combo(500),
		'a+b': combo(600),
		'cmd+z': { accuracy_errors: 0 }
	},
	kc: { 59: entry(5) }
});
assert.deepEqual(counts(), { 'cmd+shift': 11, 'alt+fn': 2, ctrl: 8, cmd: 0 });
const both = item('cmd+shift');
assert.deepEqual([both.synth_hs, both.synth_llm, both.synth_other], [11, 22, 33]);
assert.equal(both.manual_count, 0);
assert.equal(item('ctrl').count, 8);
assert.equal(item('cmd+shift').km, 0, 'a combination has no single distance');
assert.equal(page.text('col_global_km'), '');
page.setData({});
run('delete app_state.data.kc');
page.show('mods');
assert.deepEqual(counts(), {});

// Shortcuts made by hand keep their timing and accuracy in the sum.
draw('mods', {
	sc: {
		'cmd+a': entry(8, { time: 800, errors: 2, accuracy_errors: 4 }),
		'cmd+b': entry(2, { time: 700, accuracy_errors: 1 }),
		'cmd+c': { count: 1, accuracy_errors: 0 }
	}
});
assert.deepEqual(
	[item('cmd').count, item('cmd').avg, item('cmd').acc],
	[11, 1500 / 11, (6 / 11) * 100]
);
assert.deepEqual([item('cmd').synth_hs, item('cmd').manual_count], [0, 11]);

// The sequences of two shortcuts have no distance either.
draw('sc_bg', { sc_bg: { 'a→b': entry(3) } });
assert.equal(item('a→b').km, 0);

// A control character in brackets is no character: only a marker's name is.
for (const control of ['\u0001', '\u007f', '\ufeff']) {
	draw('c', { c: {}, sc: { [`[${control}]`]: entry(2), '[BS]': entry(3) } });
	assert.deepEqual(counts(), { '[BS]': 3 }, escape(control));
}

// A layout may give a key a space of its own: it keeps its row, apart from the space bar's.
page.context.window.keycode_layout = { 10: '\u00A0', 49: 'space' };
draw('c', { c: {}, kc: { 10: entry(4), 49: entry(6) } });
assert.deepEqual(counts(), { '\u00A0': 4, ' ': 6 });

console.log('test-mutation-metrics-table-characters: PASS');
