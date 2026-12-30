// tools/test/test-mutation-metrics-table-tabs.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Table Tabs, Search and Sort
 * DESCRIPTION:
 * What a reader does on the dashboard's table: choosing a tab by mouse or by
 * keyboard, typing a search, and sorting by each column in both directions.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadTablePage, entry } = require('./support/metrics-table-mutation-page.cjs');

const page = loadTablePage();
const { run, tabs, tablist, node } = page;

for (const listener of page.listeners.filter((l) => l.name === 'DOMContentLoaded')) {
	try {
		listener.callback();
	} catch {
		// The other scripts' start-up asks for panels this fixture does not build.
	}
}

const byTab = (name) => tabs.find((tab) => tab.dataset.tab === name);
const current = () => run('app_state.current_tab');

/** A key pressed on a tab button; tells whether the page took it. */
function press(from, key) {
	let prevented = false;
	tablist.emit('keydown', {
		key,
		target: from,
		preventDefault() {
			prevented = true;
		}
	});
	page.paint();
	return prevented;
}

page.setData({
	c: {
		a: entry(30, { time: 3000, errors: 1 }),
		b: entry(20, { time: 8000, accuracy_errors: 10 }),
		c: entry(10, { time: 500, accuracy_errors: 1 })
	},
	bg: { ab: entry(2) }
});

// A click on a tab button shows its table and marks it, for eyes and readers.
node('metrics_table_panel').setAttribute('aria-labelledby', 'none');
byTab('bg').emit('click', {});
page.paint();
assert.equal(current(), 'bg');
assert.deepEqual(
	page.rows().map((row) => row.key),
	['ab'],
	'the bigram tab lists the bigrams'
);
for (const tab of tabs) {
	const shown = tab.dataset.tab === 'bg';
	assert.equal(tab.classList.contains('active'), shown, `${tab.dataset.tab}: active`);
	assert.equal(tab.getAttribute('aria-selected'), String(shown), `${tab.dataset.tab}: selected`);
	assert.equal(tab.tabIndex, shown ? 0 : -1, `${tab.dataset.tab}: one stop in the tab list`);
}
assert.equal(node('metrics_table_panel')['aria-labelledby'], 'tab_bg', 'the panel says its tab');

// Choosing a tab goes back to « most frequent first », with an empty search.
let renders = 0;
page.context.__render = () => renders++;
run('app_state.on_render = __render');
page.sortBy('key');
page.search('zzz');
node('search_input').value = 'zzz';
run("switch_tab('c')");
page.paint();
assert.equal(run('app_state.sort_col'), 'count');
assert.equal(run('app_state.sort_asc'), false);
assert.equal(run('app_state.search_query'), '');
assert.equal(node('search_input').value, '');
assert.equal(renders, 1, 'whoever watches the table is told');
assert.deepEqual(
	page.rows().map((row) => row.key),
	['a', 'b', 'c']
);
run('app_state.on_render = null');

// Arrows, Home and End move between the tabs and show the one reached at once.
const order = tabs.map((tab) => tab.dataset.tab);
assert.ok(order.length > 10, 'the page declares its tabs');
const moves = [
	['ArrowRight', 1],
	['ArrowDown', 1],
	['ArrowLeft', -1],
	['ArrowUp', -1]
];
for (const [key, step] of moves) {
	const from = 3;
	assert.equal(press(tabs[from], key), true, `${key} is taken`);
	assert.equal(current(), order[from + step], `${key} from ${order[from]}`);
}
press(tabs[0], 'ArrowLeft');
assert.equal(current(), order[order.length - 1], 'left of the first tab is the last');
press(tabs[order.length - 1], 'ArrowRight');
assert.equal(current(), order[0], 'right of the last tab is the first');
press(tabs[4], 'End');
assert.equal(current(), order[order.length - 1]);
const reached = tabs[0].focused;
press(tabs[4], 'Home');
assert.equal(current(), order[0]);
assert.equal(tabs[0].focused, reached + 1, 'the focus follows the tab reached');

// Any other key, or a key pressed elsewhere in the list, is left to the browser.
assert.equal(press(tabs[4], 'Enter'), false);
assert.equal(press(tabs[4], 'toString'), false);
assert.equal(press(node('search_input'), 'ArrowRight'), false);
assert.equal(current(), order[0]);

// Sorting: each column ascends and descends; a new column starts descending,
// except the sequence itself, which starts at A.
run("switch_tab('c')");
page.paint();
const keys = () => page.rows().map((row) => row.key);
const sorted = (column) => {
	page.sortBy(column);
	const first = keys();
	page.sortBy(column);
	return [first, keys()];
};
assert.deepEqual(sorted('key'), [
	['a', 'b', 'c'],
	['c', 'b', 'a']
]);
assert.deepEqual(sorted('avg'), [
	['b', 'a', 'c'],
	['c', 'a', 'b']
]);
assert.deepEqual(sorted('wpm'), [
	['c', 'a', 'b'],
	['b', 'a', 'c']
]);
assert.deepEqual(sorted('acc'), [
	['a', 'c', 'b'],
	['b', 'c', 'a']
]);
assert.deepEqual(sorted('count'), [
	['a', 'b', 'c'],
	['c', 'b', 'a']
]);
assert.equal(run('app_state.sort_asc'), true);
page.sortBy('freq');
assert.equal(run('app_state.sort_asc'), false, 'a new column starts descending again');
assert.deepEqual(keys(), ['a', 'b', 'c']);

// A key whose distance is unknown sorts with the keys at rest, as zero.
page.setData({ kc: { 999: entry(7), 12: entry(6), 0: entry(5) } });
page.show('kc');
const codes = () => page.rows().map((row) => row.key.split(' ')[1]);
run("app_state.sort_col = 'count'");
page.sortBy('km');
assert.equal(codes()[0], '12', 'the key that travels is first');
page.sortBy('km');
assert.equal(codes()[2], '12');

// Search keeps the rows that hold the text, the earliest match first. The page
// opens with the case toggle on: « the » does not find « Theo ».
page.setData({
	w: {
		the: entry(5),
		Theo: entry(3),
		other: entry(50),
		cat: entry(40),
		bathe: entry(9),
		lathe: entry(7)
	}
});
run("switch_tab('w')");
page.paint();
assert.equal(node('btn_case_sensitive').classList.contains('active'), true);
page.search('the');
assert.deepEqual(keys(), ['the', 'other', 'bathe', 'lathe']);
page.search('The');
assert.deepEqual(keys(), ['Theo'], 'the capitals typed are kept');
node('btn_case_sensitive').classList.remove('active');
page.search('tHE');
assert.equal(keys().length, 5, 'without the toggle, capitals do not matter');
page.search('the');
assert.deepEqual(keys(), ['the', 'Theo', 'other', 'bathe', 'lathe']);
assert.equal(page.text('total_rows'), '5 lignes');
// The column still sorts rows that match at the same place.
page.sortBy('count');
assert.deepEqual(keys(), ['Theo', 'the', 'other', 'lathe', 'bathe']);
page.search('cat');
assert.equal(page.text('total_rows'), '1 ligne');
page.search('qqq');
assert.equal(page.text('total_rows'), '');
assert.match(page.body.innerHTML, /<tr><td colspan="8" class="middle">/);
assert.ok(
	page.body.innerHTML.includes(run("_t('ui_typing.no_data')")),
	'an empty table says there is no data'
);
page.search('');
assert.equal(keys().length, 6);

// Two searches typed before the next frame draw only the last one.
node('search_input').value = 'cat';
run('handle_search()');
node('search_input').value = 'bathe';
run('handle_search()');
assert.equal(page.frames.size, 1, 'the drawing not yet painted is canceled');
page.paint();
assert.deepEqual(keys(), ['bathe']);

// A page without a search field searches nothing.
const search = page.elements.get('search_input');
page.elements.delete('search_input');
run("app_state.search_query = 'cat'; handle_search()");
assert.equal(run('app_state.search_query'), '');
run("switch_tab('w')");
page.paint();
page.elements.set('search_input', search);

console.log('test-mutation-metrics-table-tabs: PASS');
