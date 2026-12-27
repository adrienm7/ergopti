// tools/test/test-mutation-metrics-table-projection.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Table Figures
 * DESCRIPTION:
 * What each row of the dashboard's table holds, from the projection of the
 * typing history: counts, speed, accuracy, repetitions, finger distance, the
 * column summaries, and which sequences a tab leaves out.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadTablePage, entry } = require('./support/metrics-table-mutation-page.cjs');

const page = loadTablePage();
const { run, node } = page;
const list = () => JSON.parse(run('JSON.stringify(app_state.rendered_list)'));
const listed = () => list().map((row) => row.key);
const item = (key) => list().find((row) => row.key === key);
const t = (key) => run(`_t(${JSON.stringify(key)})`);
node('pause_threshold').value = '2000';

/** Draws one tab of a projection. */
function draw(tab, data) {
	page.setData(data);
	page.show(tab);
}

// ── One row, every figure ────────────────────────────────────────────────
draw('bg', {
	bg: {
		ab: entry(1200, {
			time: 150000,
			accuracy_errors: 60,
			synth_hs: 100,
			synth_llm: 50,
			synth_other: 50
		}),
		cd: entry(800, { time: 400000, accuracy_errors: 800 })
	},
	qg: { abab: entry(240, { synth_hs: 40, synth_llm: 7, synth_other: 3 }) }
});
const { km, freq, ...ab } = item('ab');
assert.deepEqual(ab, {
	key: 'ab',
	count: 1200,
	synth_hs: 100,
	synth_llm: 50,
	synth_other: 50,
	manual_count: 1000,
	avg: 150,
	wpm: 160,
	acc: 95,
	rep: 240,
	rep_rate: 20,
	rep_star: 40,
	rep_manual: 190
});
assert.equal(freq, 60);
assert.ok(km > 0);
assert.deepEqual(
	[item('cd').rep, item('cd').rep_rate, item('cd').rep_star, item('cd').rep_manual],
	[0, 0, 0, 0],
	'a sequence never repeated says zero'
);
const row = page.rowOf('ab');
assert.equal(row.count, `1 200 (100 HS, 50 ${t('ui_typing.btn_toggle_llm')})`);
assert.equal(row.freq, '60,00 %');
assert.equal(row.avg, '150 ms');
assert.equal(row.wpm, `160 ${t('ui_typing.unit_mpm')}`);
assert.equal(row.acc, '95,0 %');
assert.equal(row.rep, '240 (20,0 %)');
assert.equal(page.rowOf('cd').rep, '0');
assert.equal(page.rowOf('cd').count, '800', 'no breakdown without synthesized text');
// The finger goes from its home key to the key and back, 19.05 mm a key unit:
// B for « ab », C for « cd », A and D being at rest.
const travel = (dx, dy, count) => ((Math.hypot(dx, dy) * 2 * 19.05) / 1e6) * count;
assert.ok(Math.abs(item('ab').km - travel(1.5, 0.72, 1200)) < 1e-12);
assert.ok(Math.abs(item('cd').km - travel(0.5, 0.72, 800)) < 1e-12);
assert.equal(row.km, '0,076 km');
assert.equal(page.text('total_occurrences'), '2 000');
assert.equal(page.text('col_global_avg'), '~ 305,6 ms');
assert.equal(page.text('col_global_wpm'), '~ 104 MPM');
assert.equal(page.text('col_global_acc'), '~ 57 %');
assert.equal(page.text('col_global_km'), '~ 0,1 km');

// Synthesized counts alone: one side only is named.
draw('bg', { bg: { ab: entry(3, { synth_llm: 3 }), cd: entry(2, { synth_hs: 1 }) } });
assert.equal(page.rowOf('ab').count, `3 (3 ${t('ui_typing.btn_toggle_llm')})`);
assert.equal(page.rowOf('cd').count, '2 (1 HS)');
assert.equal(item('ab').manual_count, 0);
assert.deepEqual([item('ab').avg, item('ab').wpm, page.rowOf('ab').avg], [0, 0, '-']);
assert.equal(page.rowOf('ab').wpm, '-');
assert.equal(page.text('col_global_avg'), '', 'no summary without a figure');
assert.equal(page.text('col_global_wpm'), '');

// More synthesized than counted never goes below zero; neither does accuracy.
draw('bg', { bg: { ab: entry(2, { synth_hs: 5, time: 100, accuracy_errors: 4 }), cd: entry(0) } });
assert.deepEqual([item('ab').manual_count, item('ab').avg, item('ab').acc], [0, 0, 0]);
assert.deepEqual([item('cd').acc, item('cd').freq, item('cd').rep_rate], [0, 0, 0]);
draw('bg', { bg: { cd: entry(0) } });
assert.equal(item('cd').freq, 0);
assert.equal(page.text('col_global_acc'), '');
assert.equal(page.text('col_global_km'), '');
assert.equal(page.text('total_occurrences'), '0');

// ── A delay is plausible from 10 ms, and counted up to the pause threshold ──
const speeds = (threshold, time) => {
	node('pause_threshold').value = threshold;
	draw('bg', { bg: { ab: entry(10, { time }) } });
	return [item('ab').avg, item('ab').wpm > 0];
};
assert.deepEqual(speeds('2000', 100), [10, true]);
assert.deepEqual(speeds('2000', 99), [0, false]);
assert.deepEqual(speeds('2000', 20000), [2000, true]);
assert.deepEqual(speeds('2000', 20010), [2001, false]);
assert.deepEqual(speeds('500', 5010), [501, false]);
assert.deepEqual(speeds('unreadable', 20000), [2000, true], 'an unreadable choice means 2 s');
assert.deepEqual(speeds('unreadable', 20010), [2001, false]);
page.elements.delete('pause_threshold');
draw('bg', { bg: { ab: entry(10, { time: 20000 }), cd: entry(10, { time: 20010 }) } });
assert.deepEqual([item('ab').wpm > 0, item('cd').wpm], [true, 0]);
node('pause_threshold').value = '2000';

// ── Which sequences a tab lists ──────────────────────────────────────────
const CONTROLS = ['\u0000x', '\u001fx', '\u007fx', '\ufeffx'];
const kept = [' x', '~x', '\u0080x'];
const words = Object.fromEntries([...CONTROLS, ...kept].map((key) => [key, entry(1)]));
draw('w', { w: words });
assert.deepEqual(listed(), kept, 'a text tab hides control characters');
for (const tab of ['sc', 'sc_bg', 'sc_tg', 'sc_qg', 'sc_pg', 'kc']) {
	draw(tab, { [tab]: { '\u0001': entry(1) } });
	assert.deepEqual(listed(), ['\u0001'], `${tab} keeps raw codes`);
	assert.equal(item('\u0001').wpm, 0);
}
for (const tab of ['w_bg', 'w_tg', 'w_qg', 'w_pg'])
	for (const control of CONTROLS) {
		draw(tab, { [tab]: { [control]: entry(1), ok: entry(1) } });
		assert.deepEqual(listed(), ['ok'], `${tab} hides ${escape(control)}`);
	}
const SIZES = { bg: 2, tg: 3, qg: 4, pg: 5, hx: 6, hp: 7 };
for (const [tab, size] of Object.entries(SIZES)) {
	const exact = 'e'.repeat(size - 1) + '[BS]';
	draw(tab, {
		[tab]: { [exact]: entry(1), ['e'.repeat(size + 1)]: entry(1), ['e'.repeat(size - 1)]: entry(1) }
	});
	assert.deepEqual(listed(), [exact], `${tab} lists sequences of ${size} keys only`);
}
// A shortcut has no speed, whatever its delays; a word does.
for (const tab of ['sc', 'sc_bg', 'sc_tg', 'sc_qg', 'sc_pg']) {
	draw(tab, { [tab]: { 'cmd+c': entry(1, { time: 100 }) } });
	assert.deepEqual([item('cmd+c').avg, item('cmd+c').wpm], [100, 0], tab);
}
draw('mods', { sc: { 'cmd+c': entry(1, { time: 100 }) } });
assert.deepEqual([item('cmd').avg, item('cmd').wpm], [100, 0]);
draw('w', { w: { hello: entry(1, { time: 120 }) } });
assert.equal(item('hello').wpm, 5 / 5 / (120 / 60000));
// A physical key is one key, whatever its number of digits.
draw('kc', { kc: { 123: entry(1, { time: 120 }) } });
assert.equal(item('123').wpm, 1 / 5 / (120 / 60000));
draw('nothing', {});
assert.deepEqual(listed(), [], 'a tab the history does not hold yet is empty');

// ── Repetitions ──────────────────────────────────────────────────────────
const repeated = (tab, key, data) => {
	draw(tab, data);
	const each = item(key);
	return [each.rep, each.rep_rate, each.rep_star, each.rep_manual];
};
assert.deepEqual(
	repeated('tg', 'abc', { tg: { abc: entry(100) }, hx: { abcabc: entry(10) } }),
	[10, 10, 0, 10]
);
assert.deepEqual(
	repeated('c', 'a', { c: { a: entry(100) }, bg: { aa: entry(5, { synth_hs: 9 }) } }),
	[5, 5, 9, 0]
);
assert.deepEqual(
	repeated('c', 'A', { c: { A: entry(10) }, bg: { aa: entry(1) } }),
	[1, 10, 0, 1],
	'the repetition of a capital may be stored in small letters'
);
assert.deepEqual(
	repeated('c', '[', { c: { '[[': entry(10) }, bg: { '[[[[': entry(2) } }),
	[2, 20, 0, 2],
	'the bracket is looked up as it is stored'
);
assert.deepEqual(repeated('c', 'a', { c: { a: entry(0) }, bg: { aa: entry(0) } }), [0, 0, 0, 0]);
assert.deepEqual(
	repeated('w', 'No', { w: { No: entry(8) }, w_bg: { 'no no': entry(2, { synth_hs: 1 }) } }),
	[2, 25, 0, 2]
);
assert.deepEqual(
	repeated('w', 'No', { w: { No: entry(8) }, w_bg: { 'No No': entry(1) } }),
	[1, 12.5, 0, 1]
);
assert.deepEqual(repeated('w', 'no', { w: { no: entry(8) }, w_bg: { 'no no': {} } }), [0, 0, 0, 0]);
assert.deepEqual(repeated('w', 'no', { w: { no: entry(0) }, w_bg: {} }), [0, 0, 0, 0]);
const sc_twice = entry(5, { synth_hs: 1, synth_llm: 1, synth_other: 1 });
assert.deepEqual(
	repeated('sc', 'Cmd+C', { sc: { 'Cmd+C': entry(20) }, sc_bg: { 'cmd+c→cmd+c': sc_twice } }),
	[5, 25, 1, 2]
);
assert.deepEqual(repeated('sc', 'cmd+v', { sc: { 'cmd+v': entry(20) }, sc_bg: {} }), [0, 0, 0, 0]);
assert.deepEqual(
	repeated('sc', 'cmd+v', { sc: { 'cmd+v': entry(0) }, sc_bg: { 'cmd+v→cmd+v': {} } }),
	[0, 0, 0, 0]
);
assert.deepEqual(
	repeated('sc', 'cmd+x', {
		sc: { 'cmd+x': entry(10) },
		sc_bg: { 'cmd+x→cmd+x': entry(1, { synth_hs: 3 }) }
	}),
	[1, 10, 3, 0]
);
for (const tab of ['qg', 'w_bg'])
	assert.deepEqual(repeated(tab, 'abcd', { [tab]: { abcd: entry(1) } }), [null, 0, null, null]);

// A projection missing its next level counts no repetition.
for (const [tab, key] of [
	['c', 'a'],
	['w', 'no'],
	['sc', 'cmd+c']
]) {
	page.setData({ [tab]: { [key]: entry(3) } });
	run('delete app_state.data.bg; delete app_state.data.w_bg; delete app_state.data.sc_bg');
	page.show(tab);
	assert.equal(item(key).rep, 0, tab);
}

// ── A single keystroke is a figure like any other ────────────────────────────
draw('w', { w: { a: entry(1, { time: 120 }) } });
assert.deepEqual([item('a').acc, item('a').freq, item('a').wpm], [100, 100, 1 / 5 / (120 / 60000)]);
assert.equal(page.text('col_global_avg'), '~ 120 ms');
assert.equal(page.text('col_global_wpm'), '~ 100 MPM');
assert.equal(page.text('col_global_acc'), '~ 100 %');
for (const [tab, key, next, pair] of [
	['c', 'a', 'bg', 'aa'],
	['w', 'a', 'w_bg', 'a a'],
	['sc', 'cmd+a', 'sc_bg', 'cmd+a→cmd+a']
]) {
	draw(tab, { [tab]: { [key]: entry(1) }, [next]: { [pair]: { count: 1 } } });
	const each = item(key);
	assert.deepEqual([each.rep, each.rep_rate, each.rep_manual], [1, 100, 1], tab);
}
// The average delay leaves out sequences without a plausible one.
draw('bg', { bg: { ab: entry(10, { time: 1000 }), cd: entry(30) } });
assert.equal(page.text('col_global_avg'), '~ 100 ms');
assert.equal(page.text('col_global_wpm'), '~ 240 MPM');
// Summaries under 1 still show.
draw('bg', { bg: { ab: entry(200, { accuracy_errors: 199, synth_hs: 200 }) } });
assert.equal(page.text('col_global_acc'), '~ 0,5 %');

// ── A view drawn only once on screen ─────────────────────────────────────────
page.setData({ w: { now: entry(1) }, kc_physical: { 0: { count: 1 } } });
const container = page.node('kc_heatmap_container');
container.html = '';
page.body.html = '';
run("draw_waiting('tables')");
page.show('w');
assert.equal(page.rows().length, 1, 'the table is on screen');
assert.equal(container.innerHTML, '', 'the keyboard waits for its view');
run("draw_waiting('keyboard')");
assert.ok(container.innerHTML.includes('hm_kc'));
page.body.html = '';
page.show('w');
assert.equal(page.rows().length, 0, 'the table waits for its view');
run("draw_waiting('tables')");
page.paint();
assert.equal(page.rows().length, 1);

// ── A very slow sequence keeps its speed, under one word a minute ────────────
node('pause_threshold').value = '60000';
draw('bg', { bg: { ab: entry(10, { time: 300000 }) } });
const slow = page.rowOf('ab');
assert.equal(slow.wpm, `0,8 ${t('ui_typing.unit_mpm')}`);
assert.match(slow.html, /<strong style="color:color-mix\([^"]*">0,8 /, 'and its speed color');
assert.equal(page.text('col_global_wpm'), '~ 0,8 MPM');
node('pause_threshold').value = '2000';

// A record without a count leaves the accuracy of the others on the column.
draw('bg', { bg: { ab: entry(10), cd: {} } });
assert.equal(page.text('col_global_acc'), '~ 100 %');

console.log('test-mutation-metrics-table-projection: PASS');
