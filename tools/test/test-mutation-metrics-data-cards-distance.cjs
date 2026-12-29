// tools/test/test-mutation-metrics-data-cards-distance.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Finger Distance Card
 * DESCRIPTION:
 * Feeds key counts to the real page and reads the distance the fingers
 * traveled, the balance of the hands, the finger table and the word count.
 * The expected distances come from the key positions, in key units of
 * 19,05 mm, worked out by hand.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { typingPage, item, words } = require('./support/metrics-data-page.cjs');

let passed = 0;
let failed = 0;

function test(name, callback) {
	try {
		callback();
		passed++;
		console.log(`ok ${name}`);
	} catch (error) {
		failed++;
		console.error(`FAIL ${name}: ${error.message}`);
	}
}

// Left middle finger: e, x and its home d. Right index: u. Its home j.
const KEYS = { 14: item(100000), 7: item(50000), 2: item(30000), 32: item(60000) };
const PAIRS = { ex: item(20000), de: item(10000), ea: item(999), exa: item(5000) };

function shown(history = { kc: KEYS, bg: PAIRS }, missing = []) {
	const page = typingPage();
	for (const id of missing) page.page.elements.delete(id);
	page.publish({ '2026-09-02': { a: { chars: 1 } } }, { historical: history, today: {} });
	return page;
}

const t = (page, key) => page.context._t(['ui_typing', key].join('.'));
const rows = (page) => page.rows('dist_fingers_container');
const fingers = (page) => rows(page).map((row) => row[0]);
const heads = (page) =>
	[...page.html('dist_fingers_container').matchAll(/<th ([^>]*)>([\s\S]*?)<\/th>/g)].map(
		(match) => ({
			sort: /aria-sort="(\w+)"/.exec(match[1])?.[1],
			align: /text-align:(\w+)/.exec(match[1])[1],
			title: words(match[2].replace(/<\/?button[^>]*>/g, '')),
			click: /onclick="([^"]+)"/.exec(match[2])[1]
		})
	);
const click = (page, column) => page.run(heads(page)[column].click);

test('the distance adds each trip from home and each move between keys of a finger', () => {
	const page = shown();
	// e: 90 000 starts and 80 000 ends of 0,762 u; x: 30 000 and 50 000 of 0,877 u;
	// e to x 20 000 of 1,462 u, d to e 10 000 of 0,762 u: 4,5062 km. u: 1,7423 km.
	assert.equal(page.text('dist_val'), '6,249 km');
	assert.ok(page.html('dist_val').includes('<span class="stat-unit">km</span>'));
	assert.ok(page.html('dist_val').includes(page.run('finger_distance_tooltip_html()')));
	assert.equal(page.text('dist_top_finger'), 'Majeur gauche : 4,51 km');
	assert.equal(page.text('dist_hand_balance'), '75,0 % / 25,0 %');
	assert.deepEqual(rows(page), [
		['Majeur', 'G', '75,0 %', '4,5062 km'],
		['Index', 'D', '25,0 %', '1,7423 km']
	]);
	assert.equal(page.element('dist_loading').style.display, 'none');
	assert.equal(page.element('dist_details').style.display, 'flex');
});

test('each finger draws a bar against the busiest, in the color of its hand', () => {
	const html = shown().html('dist_fingers_container');
	const bars = [...html.matchAll(/<div style="width:(\d+)%;background:([^"]+)">/g)];
	assert.deepEqual(
		bars.map((bar) => [bar[1], bar[2]]),
		[
			['100', 'var(--subject-mark)'],
			['33', 'var(--subject-second)']
		]
	);
	assert.match(
		html,
		/<div class="bar-line"><div class="bar-track"><div [^>]*><\/div><\/div><span style="">75,0\s%<\/span><\/div>/
	);
});

test('more pairs than keystrokes never make a trip from home negative', () => {
	const page = shown({ kc: { 14: item(1000), 7: item(1000) }, bg: { ex: item(500000) } });
	// 500 000 moves of 1,462 u, then one start at e and one end at x, 1 000 each.
	assert.equal(page.text('dist_val'), '13,952 km');
});

test('keys without a finger or a count and pairs without a key change nothing', () => {
	const kc = { ...KEYS, 999: item(7000), 8: {}, 3: item(0) };
	const bg = { ...PAIRS, 'e€': item(5000), '€e': item(5000), eu: {}, ue: item(9000) };
	const page = shown({ kc, bg });
	assert.equal(page.text('dist_val'), '6,249 km');
	assert.equal(rows(page).length, 2);
	assert.equal(page.text('dist_hand_balance'), '75,0 % / 25,0 %');
});

test('a key pressed once counts and a key without any count does not', () => {
	const once = shown({ kc: { 14: item(1) }, bg: {} });
	assert.deepEqual(fingers(once), ['Majeur']);
	assert.equal(rows(once)[0][2], '100,0 %');
	const none = shown({ bg: {} });
	none.state.data.kc = { 14: {}, 38: { count: 1 } };
	none.context.render_distance_kpi();
	assert.deepEqual(rows(none), [[t(none, 'no_data')]]);
	assert.equal(none.text('dist_hand_balance'), '0,0 % / 100,0 %');
});

test('moves between keys without any key count show a load of nothing', () => {
	const page = shown({ kc: {}, bg: { ex: item(100000) } });
	assert.deepEqual(rows(page), [['Majeur', 'G', '0,0 %', '2,7842 km']]);
	const other = shown({ kc: { 38: item(10) }, bg: { ex: item(100000) } });
	assert.equal(rows(other)[0][2], '0,0 %');
});

test('the table body holds its rows and nothing between them', () => {
	const body = /<tbody>([\s\S]*)<\/tbody>/.exec(shown().html('dist_fingers_container'))[1];
	assert.equal(body.replace(/<tr>[\s\S]*?<\/tr>/g, '').trim(), '');
});

test('a finger resting on its home key shows in the balance and not in the table', () => {
	const page = shown({ kc: { 38: item(10) }, bg: {} });
	assert.equal(page.text('dist_val'), '0 km');
	assert.equal(page.text('dist_hand_balance'), '0,0 % / 100,0 %');
	assert.deepEqual(rows(page), [[t(page, 'no_data')]]);
	assert.match(page.html('dist_fingers_container'), /<td colspan="4" class="table-none">/);
	assert.equal(page.html('dist_top_finger'), '');
});

test('without any key the balance is a dash', () => {
	const page = shown({ bg: {} });
	assert.equal(page.text('dist_hand_balance'), '—');
	assert.equal(page.text('dist_val'), '0 km');
	page.state.data = {};
	page.context.render_distance_kpi();
	assert.equal(page.text('dist_val'), '0 km');
});

// Listed by the card in an order that no column sorts to.
const THREE = { 12: item(100000), 14: item(400000), 32: item(10000) };

test('the titles are those of the language and start on the longest distance', () => {
	const page = shown({ kc: THREE, bg: {} });
	assert.deepEqual(
		heads(page).map((head) => [head.title, head.align, head.sort]),
		[
			[`${t(page, 'sfb_table_finger')} ↕`, 'start', undefined],
			[`${t(page, 'sfb_table_hand')} ↕`, 'center', undefined],
			[`${t(page, 'page_load')} ↕`, 'start', undefined],
			[`${t(page, 'unit_km')} ↓`, 'end', 'descending']
		]
	);
	assert.deepEqual(fingers(page), ['Majeur', 'Auriculaire', 'Index']);
});

test('each title sorts its column, a second press reverses it', () => {
	const page = shown({ kc: THREE, bg: {} });
	const after = (column) => {
		click(page, column);
		return fingers(page);
	};
	const least = ['Index', 'Auriculaire', 'Majeur'];
	const most = ['Majeur', 'Auriculaire', 'Index'];
	assert.deepEqual(after(3), least);
	assert.deepEqual(after(3), most);
	assert.deepEqual(after(0), ['Auriculaire', 'Index', 'Majeur'], 'names start from the first');
	assert.deepEqual(after(0), ['Majeur', 'Index', 'Auriculaire']);
	click(page, 1);
	assert.equal(rows(page)[0][1], 'D', 'hands start from the first letter');
	assert.deepEqual(after(2), least);
	assert.deepEqual(after(2), most);
	assert.deepEqual(after(2), least);
	assert.deepEqual(after(3), most, 'distance starts longest');
});

test('a page without one of the distance parts still draws the others', () => {
	for (const id of [
		'dist_loading',
		'dist_details',
		'dist_val',
		'dist_hand_balance',
		'dist_top_finger',
		'dist_fingers_container'
	]) {
		const page = shown(undefined, [id]);
		if (id !== 'dist_val') assert.equal(page.text('dist_val'), '6,249 km', id);
		if (id !== 'dist_hand_balance') assert.equal(page.text('dist_hand_balance'), '75,0 % / 25,0 %');
	}
});

test('the speed card states how many words were typed, corrected ones included', () => {
	const page = shown({ w: { mot: item(5, { e: 1 }), autre: item(2000) } });
	assert.equal(page.text('wpm_words_sub'), `2 006 ${t(page, 'unit_words_typed')}`);
	assert.ok(page.html('wpm_words_sub').includes('data-figure-of="same: #lexical_total"'));
});

test('without any word the line is emptied', () => {
	const page = shown({ w: { mot: item(1) } });
	page.state.data.w = { vide: {} };
	page.context.render_avg_words_kpi();
	assert.equal(page.html('wpm_words_sub'), '');
	page.element('wpm_words_sub').innerHTML = 'old';
	delete page.state.data.w;
	page.context.render_avg_words_kpi();
	assert.equal(page.html('wpm_words_sub'), '');
	page.page.elements.delete('wpm_words_sub');
	assert.doesNotThrow(() => page.context.render_avg_words_kpi());
});

// e and u rest as far from their home keys, so these two fingers travel as much.
test('two fingers traveling as much keep the order they were met in', () => {
	const kc = { 14: item(2000), 32: item(1000) };
	// e twice over, half from another e; u once, each time from its own home.
	for (const bg of [
		{ ee: item(1000), ju: item(1000) },
		{ ee: item(1000), ju: item(1000), da: item(1) },
		{ ee: item(1000), uj: item(1000) }
	]) {
		const page = shown({ kc, bg });
		assert.deepEqual(fingers(page), ['Majeur', 'Index'], Object.keys(bg).join(' '));
		assert.equal(rows(page)[0][3], rows(page)[1][3]);
		assert.match(page.text('dist_top_finger'), /^Majeur gauche/);
	}
});

test('the distance rounds the millimeters traveled and nothing more', () => {
	// 2 137 moves of 1,462 u: 59 499,09 mm, under the half meter.
	const page = shown({ kc: {}, bg: { ex: item(2137) } });
	assert.equal(page.text('dist_val'), '0,059 km');
});

test('a long distance is told to the meter on the card and in the table', () => {
	// 32 325 047 moves of 1,462 u: 900,005027 km.
	const page = shown({ kc: {}, bg: { ex: item(32325047) } });
	assert.equal(page.text('dist_val'), '900,005 km');
	assert.equal(rows(page)[0][3], '900,005 km');
	assert.equal(page.text('dist_top_finger'), 'Majeur gauche : 900,01 km');
});

test('a finger used less than one time in a hundred still fills the longest bar', () => {
	const html = shown({ kc: { 14: item(1), 38: item(1000) }, bg: {} }).html(
		'dist_fingers_container'
	);
	assert.match(html, /<div style="width:100%;background:/);
});

console.log(`typing metrics finger distance card: ${passed} passed, ${failed} failed`);
process.exitCode = failed ? 1 : 0;
