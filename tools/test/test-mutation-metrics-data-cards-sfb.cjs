// tools/test/test-mutation-metrics-data-cards-sfb.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Same-Finger Card
 * DESCRIPTION:
 * Feeds bigrams to the real page and reads the same-finger card: its share,
 * the pairs hotstrings spared, the dates and applications it counts, the
 * same-key switches and the heat sent to the keyboard.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { TODAY, typingPage, item, runner } = require('./support/metrics-data-page.cjs');

const { test, report } = runner();

// d/e and f/g share a finger, a/s do not, space has no finger of its own.
const HISTORY = {
	de: item(8, { hs: 2 }),
	ed: item(2),
	aa: item(3),
	ll: item(2),
	fg: item(1),
	jn: item(5, { hs: 5 }),
	ju: item(4, { llm: 3 }),
	as: item(10),
	'a ': item(2),
	abc: item(50)
};

function shown({ history = HISTORY, today, toggles = {}, layout, missing = [] } = {}) {
	const page = typingPage();
	for (const [id, on] of Object.entries(toggles)) page.toggle(id, on);
	for (const id of missing) page.page.elements.delete(id);
	const heat = [];
	page.context.render_sfb_heatmap = (keys, pairs, strokes) =>
		heat.push(JSON.parse(JSON.stringify({ keys, pairs, strokes })));
	page.publish(
		{ '2026-09-02': { a: { chars: 1 } } },
		{ historical: { bg: history, c: {} }, today: today || {}, today_date: TODAY }
	);
	if (layout) {
		page.context.keycode_layout = layout;
		page.filter();
	}
	return Object.assign(page, { heat: () => heat.at(-1) });
}

const t = (page, key) => page.context._t(['ui_typing', key].join('.'));
const pairs = (page) =>
	Object.fromEntries(
		page.rows('sfb_pairs_container').map((row) => [row[0].replace(/ /g, ''), Number(row[1])])
	);
const raw = (page) => Number.parseInt(page.text('sfb_pct'), 10);

test('the card counts the pairs typed by hand with one finger on one key column', () => {
	const page = shown();
	// By hand: de 6, ed 2, aa 3, ll 2, fg 1, ju 1 = 15 of 27 two-character pairs.
	assert.deepEqual(pairs(page), { de: 6, ed: 2, aa: 3, ll: 2, fg: 1, ju: 1 });
	assert.equal(raw(page), 15);
	assert.equal(page.text('sfb_pct'), `15 ${t(page, 'sfb_raw_count')}`);
	assert.equal(page.text('sfb_val'), '55,6 %');
	assert.equal(page.state.sfb_share.toFixed(3), '55.556');
	assert.ok(page.html('sfb_val').includes('<span class="stat-unit">%</span>'));
	assert.ok(page.html('sfb_val').includes(t(page, 'tooltip_sfb_pct')));
	assert.equal(page.element('sfb_loading').style.display, 'none');
	assert.equal(page.element('sfb_details').style.display, 'flex');
});

test('the pairs written by a hotstring are told apart as spared', () => {
	// By hotstring: de 2 and jn 5 among the same 27 pairs.
	const page = shown();
	assert.equal(page.text('sfb_avoided'), `7 ${t(page, 'sfb_avoided')} (25,9 %)`);
	const none = shown({ history: { de: item(1), as: item(1, { hs: 1 }), de2: item(1) } });
	assert.equal(none.text('sfb_avoided'), t(none, 'sfb_avoided_none'));
});

test('a spared pair typed on a key of a Turkish layout keeps its two characters', () => {
	// The dotted capital I lowercases to two code points: it stays one character.
	const layout = { 2: '\u0130', 14: 'e' };
	const spared = item(5, { hs: 2 });
	for (const [history, today] of [
		[{ '\u0130e': spared }, undefined],
		[{ '\u0130e': item(3) }, { a: { bg: { '\u0130e': item(2, { hs: 2 }) } } }]
	]) {
		const page = shown({ history, today, layout });
		assert.ok(page.text('sfb_avoided').startsWith(`2 ${t(page, 'sfb_avoided')}`));
	}
});

test('neither source button changes what the fingers really typed', () => {
	for (const on of [true, false]) {
		const page = shown({ toggles: { btn_toggle_hs: on, btn_toggle_llm: on } });
		assert.equal(raw(page), 15, String(on));
		assert.match(page.text('sfb_avoided'), /^7 /);
	}
});

test('capitals count on the same keys as small letters', () => {
	const page = shown({
		history: { DE: item(2), de: item(1), De: item(3, { hs: 3 }) },
		toggles: { btn_case_sensitive: true }
	});
	assert.deepEqual(pairs(page), { de: 3 });
	assert.match(page.text('sfb_avoided'), /^3 /);
});

test('only pairs of two keys of one finger are counted, thumbs and modifiers never', () => {
	const layout = { 2: 'd', 14: 'E', 12: 'long', 56: 'x', 57: 'y', 49: 'z', 54: 'w', 999: 'q' };
	const history = {
		de: item(2),
		dd: item(1, { hs: 1 }),
		xx: item(4),
		xy: item(4, { hs: 4 }),
		zz: item(4),
		zw: item(4, { hs: 4 }),
		ww: item(4),
		qq: item(4),
		dq: item(4, { hs: 4 }),
		qd: item(4),
		zd: item(4, { hs: 4 }),
		dz: item(4),
		dx: item(4, { hs: 4 }),
		xd: item(4),
		md: item(4, { hs: 4 }),
		dm: item(4)
	};
	const page = shown({ history, layout });
	assert.deepEqual(pairs(page), { de: 2 });
	assert.equal(page.text('sfb_avoided'), `1 ${t(page, 'sfb_avoided')} (2,9 %)`);
});

test('an empty layout falls back to the usual key names', () => {
	assert.equal(raw(shown({ layout: {} })), 15);
});

test('today and the applications chosen enter the card, hotstrings included', () => {
	const today = { b: { bg: { de: item(5, { hs: 1 }) } }, c: {} };
	const page = shown({ history: { ed: item(1) }, today });
	const read = () => [raw(page), Number.parseInt(page.text('sfb_avoided'), 10) || 0];
	const at = (start, end) => {
		page.period(start, end);
		page.filter();
		return read();
	};
	assert.deepEqual(at('', ''), [5, 1]);
	assert.deepEqual(at(TODAY, TODAY), [5, 1]);
	assert.deepEqual(at('', '2026-09-06'), [1, 0]);
	assert.deepEqual(at('2026-09-08', ''), [1, 0]);
	page.apps('c');
	assert.deepEqual(at('', ''), [1, 0]);
	page.apps();
	assert.deepEqual(at('', ''), [0, 0]);
});

test('today is read like the history: by hand, any case, spaces counted', () => {
	const today = { b: { bg: { DE: item(2), de: item(3, { llm: 1, hs: 1 }), 'a ': item(2) } } };
	const page = shown({ history: {}, today });
	assert.deepEqual(pairs(page), { de: 3 });
	assert.equal(page.text('sfb_val'), '60 %');
	assert.match(page.text('sfb_avoided'), /^1 /);
});

test('a single pair is already a share, spared or typed', () => {
	const one = shown({ history: { de: item(1) } });
	assert.equal(one.text('sfb_val'), '100 %');
	assert.equal(one.state.sfb_share, 100);
	const spared = shown({ history: { de: item(1, { hs: 1 }), dea: item(9, { hs: 9 }) } });
	assert.match(spared.text('sfb_avoided'), /^1 /);
	const alone = shown({ history: { de: item(1, { hs: 1 }), ed: item(1) } });
	assert.match(alone.text('sfb_avoided'), /\(100,0 %\)$/);
});

test('spared pairs with nothing typed by hand have no share to give', () => {
	const page = shown({ history: { de: item(2, { hs: 2 }) } });
	assert.match(page.text('sfb_avoided'), /^2 .*\(0,0 %\)$/);
});

test('the heatmap waits until the keyboard view is on screen', () => {
	const page = shown();
	let drawn = 0;
	page.context.render_sfb_heatmap = () => drawn++;
	page.context.draw_waiting('elsewhere');
	page.filter();
	assert.equal(drawn, 0);
	page.context.draw_waiting('keyboard');
	assert.equal(drawn, 1);
});

test('a reply without live data keeps the history', () => {
	const page = shown();
	page.state.today_live_data = null;
	page.context.render_sfb_kpi();
	assert.equal(raw(page), 15);
});

test('a layout of a single key still names it', () => {
	const page = shown({ history: { dd: item(2), de: item(2) }, layout: { 2: 'd' } });
	assert.deepEqual(pairs(page), { dd: 2 });
});

test('a page without date fields counts today', () => {
	const page = shown({
		history: {},
		today: { b: { bg: { de: item(5, { hs: 1 }) } } }
	});
	page.page.elements.delete('date_start');
	page.page.elements.delete('date_end');
	page.context.render_sfb_kpi();
	assert.equal(raw(page), 4);
	assert.match(page.text('sfb_avoided'), /^1 /);
});

test('before any pair the card shows a dash and no share', () => {
	const page = shown({ history: {} });
	assert.equal(page.text('sfb_val'), '—');
	assert.equal(page.state.sfb_share, null);
	assert.equal(raw(page), 0);
	assert.equal(page.text('sfb_avoided'), t(page, 'sfb_avoided_none'));
	assert.deepEqual(page.rows('sfb_pairs_container'), [[t(page, 'sfb_no_data')]]);
	assert.match(page.html('sfb_pairs_container'), /<td colspan="4" class="table-none">/);
});

test('leaving doublings out removes them from the card and the spared pairs', () => {
	const history = { de: item(4), aa: item(6), ll: item(3, { hs: 3 }), ed: item(2, { hs: 2 }) };
	const page = shown({ history });
	assert.equal(raw(page), 10);
	assert.match(page.text('sfb_avoided'), /^5 /);
	const button = page.element('sfb_same_key_btn');
	page.context.toggle_sfb_same_key();
	assert.deepEqual(pairs(page), { de: 4 });
	assert.equal(raw(page), 4);
	assert.match(page.text('sfb_avoided'), /^2 /);
	assert.equal(button.textContent, t(page, 'btn_doublings_excluded'));
	assert.equal(button.classList.contains('active'), false);
	page.context.toggle_sfb_same_key();
	assert.equal(raw(page), 10);
	assert.equal(button.textContent, t(page, 'btn_doublings_included'));
	assert.equal(button.classList.contains('active'), true);
});

const HEAT = { de: item(4), aa: item(6), ed: item(1) };

test('the keyboard heats both keys of a pair once and a doubled key once', () => {
	const page = shown({ history: HEAT });
	const { keys, pairs: partners } = page.heat();
	assert.deepEqual(keys, { 0: 6, 2: 5, 14: 5 });
	assert.deepEqual(partners[0], [{ partner_kc: '0', pair_label: 'aa', count: 6 }]);
	assert.deepEqual(partners[2], [
		{ partner_kc: '14', pair_label: 'de', count: 4 },
		{ partner_kc: '14', pair_label: 'ed', count: 1 }
	]);
	assert.deepEqual(partners[14], [
		{ partner_kc: '2', pair_label: 'de', count: 4 },
		{ partner_kc: '2', pair_label: 'ed', count: 1 }
	]);
});

test('the heatmap leaves doublings out on its own, without touching the card', () => {
	const page = shown({ history: { ...HEAT, dd: item(2) } });
	const button = page.element('sfb_heatmap_same_key_btn');
	page.context.toggle_sfb_heatmap_same_key();
	const { keys, pairs: partners } = page.heat();
	assert.deepEqual(keys, { 2: 5, 14: 5 });
	assert.deepEqual(Object.keys(partners), ['2', '14']);
	assert.deepEqual(
		partners[2].map((pair) => pair.pair_label),
		['de', 'ed']
	);
	assert.equal(raw(page), 13);
	assert.equal(button.textContent, t(page, 'btn_doublings_excluded'));
	assert.equal(button.classList.contains('active'), false);
	page.filter();
	page.filter();
	assert.deepEqual(page.heat().keys, { 2: 5, 14: 5 }, 'a redraw subtracts them only once');
	page.context.toggle_sfb_heatmap_same_key();
	assert.deepEqual(page.heat().keys, { 0: 6, 2: 7, 14: 5 });
	assert.equal(button.textContent, t(page, 'btn_doublings_included'));
	assert.equal(button.classList.contains('active'), true);
});

test('a key met in a single pair keeps its heat without doublings', () => {
	const page = shown({ history: { de: item(1) } });
	page.context.toggle_sfb_heatmap_same_key();
	assert.deepEqual(page.heat().keys, { 2: 1, 14: 1 });
	assert.deepEqual(Object.keys(page.heat().pairs), ['2', '14']);
});

test('the heatmap receives the strokes of each key, and nothing before any', () => {
	for (const include of [true, false]) {
		const page = shown({ history: HEAT });
		if (!include) page.context.toggle_sfb_heatmap_same_key();
		assert.deepEqual(page.heat().strokes, {});
		page.state.data.kc = { 2: { count: 9 } };
		page.context.toggle_sfb_heatmap_same_key();
		page.context.toggle_sfb_heatmap_same_key();
		assert.deepEqual(page.heat().strokes, { 2: { count: 9 } });
		delete page.state.data.kc;
		page.context.toggle_sfb_heatmap_same_key();
		assert.deepEqual(page.heat().strokes, {});
	}
});

test('a window without the heatmap or its button keeps the card', () => {
	const page = shown({ missing: ['sfb_heatmap_same_key_btn', 'sfb_same_key_btn'] });
	page.context.toggle_sfb_heatmap_same_key();
	page.context.toggle_sfb_same_key();
	assert.equal(raw(page), 10);
	page.context.render_sfb_heatmap = undefined;
	assert.doesNotThrow(() => page.context.toggle_sfb_heatmap_same_key());
});

test('a page without one of the card parts still draws the others', () => {
	for (const id of [
		'sfb_loading',
		'sfb_details',
		'sfb_val',
		'sfb_pct',
		'sfb_avoided',
		'sfb_pairs_container'
	]) {
		const page = shown({ missing: [id] });
		assert.equal(page.state.sfb_share.toFixed(3), '55.556', id);
		if (id !== 'sfb_pct') assert.equal(raw(page), 15, id);
	}
});

test('a key whose layout name is missing or longer than a character is no letter key', () => {
	const decomposed = 'e\u0301';
	const layout = { 2: 'd', 14: decomposed, 5: null };
	const page = shown({ history: { [`d${decomposed}`]: item(2) }, layout });
	assert.equal(raw(page), 0);
	assert.deepEqual(page.rows('sfb_pairs_container'), [[t(page, 'sfb_no_data')]]);
});

test('a capital of two lowercase characters stays one key, typed or typed today', () => {
	const layout = { 2: 'İ', 14: 'e' };
	const past = shown({ history: { İe: item(2) }, layout });
	assert.deepEqual(pairs(past), { İe: 2 });
	const live = shown({ history: {}, today: { b: { bg: { İe: item(3) } } }, layout });
	assert.deepEqual(pairs(live), { İe: 3 });
});

test('a key labeled outside the basic plane counts like any letter', () => {
	const page = shown({ history: { '\u{1d521}e': item(5) }, layout: { 2: '\u{1d521}', 14: 'e' } });
	assert.equal(page.text('sfb_val'), '100 %');
});

report('typing metrics same-finger card');
