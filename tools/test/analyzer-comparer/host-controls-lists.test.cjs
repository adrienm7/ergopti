// tools/test/analyzer-comparer/host-controls-lists.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's list and table controls
 * DESCRIPTION:
 * The layout list's buttons and filters and the ranking table's own, with what
 * they show, save and download.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { own, open, tr, watch, names, item, input, tick } = require('./host-helpers.cjs');

const ticked = (page) =>
	page
		.all('.la-layout-item')
		.filter((item) => item.querySelector('.la-layout input').checked)
		.map((item) => item.querySelector('.la-layout-name').textContent)
		.sort();
const values = (select) => select.options.map((option) => option.value);
const rowNames = (page) =>
	page
		.all('#la-table tbody tr')
		.map((row) => row.querySelector('.la-name-col'))
		.filter(Boolean)
		.map((cell) => cell.textContent);

async function layoutList() {
	const page = await open({ saved: { selected: ['ergol'] } });
	const seen = watch(page);
	const all = names(page);
	await input(page, 'la-filter', own.name.toLowerCase());
	assert.deepEqual(names(page), [own.name, own.ansiName]);

	// « Select » and « Deselect all shown » follow the search.
	await page.press('la-all');
	assert.deepEqual(page.saved().selected.sort(), ['ergol', own.id, own.ansiId]);
	assert.deepEqual(ticked(page), [own.name, own.ansiName]);
	assert.equal(seen.results.length, 3);
	await input(page, 'la-filter', 'ergo-l');
	await page.press('la-none');
	assert.deepEqual(page.saved().selected.sort(), [own.id, own.ansiId]);
	assert.equal(seen.results.length, 2);
	assert.deepEqual(ticked(page), []);

	// « Every » and « Clear » take the whole list, whatever the search shows.
	await page.press('la-every');
	assert.equal(page.saved().selected.length, 5);
	assert.equal(seen.results.length, 5);
	assert.deepEqual(ticked(page), ['Ergo-L']);
	await page.press('la-clear');
	assert.deepEqual(page.saved().selected, []);
	assert.equal(page.text('la-status'), tr('layout_analysis.status.empty'));
	assert.deepEqual(ticked(page), []);
	await input(page, 'la-filter', '');
	assert.deepEqual(names(page), all);

	await page.choose('la-pick-origin', 'reference');
	assert.deepEqual(page.saved().pick, { origin: 'reference', language: '' });
	assert.deepEqual(names(page), ['QWERTY (US)']);
	await page.choose('la-pick-origin', '');
	await page.choose('la-pick-language', 'fr');
	assert.deepEqual(page.saved().pick, { origin: '', language: 'fr' });
	assert.deepEqual(
		names(page),
		all.filter((name) => name !== 'QWERTY (US)')
	);

	// A first choice by any of these buttons makes the selection the visitor's.
	for (const id of ['la-every', 'la-clear', 'la-all', 'la-none']) {
		const fresh = await open({ saved: { selectionChosen: false } });
		await fresh.press(id);
		assert.equal(fresh.saved().selectionChosen, true, id);
	}
}

async function tableControls() {
	const page = await open({ saved: { selected: ['bepo', 'ergol', own.id, 'qwerty'] } });
	await page.openView('table');
	const seen = watch(page);
	const count = () => page.text('la-table-count');
	const shown = (n) => tr('layout_analysis.table.count', { shown: n, total: 4 });
	assert.equal(count(), shown(4));

	await input(page, 'la-row-name', 'ergo');
	assert.equal(page.saved().table.name, 'ergo');
	assert.equal(count(), shown(2));
	assert.deepEqual(rowNames(page).length, 2);
	await input(page, 'la-row-name', '');

	const mark = (id) => seen.results.find((r) => r.layout.id === id).score.mark;
	const middle = (mark('qwerty') + Math.max(mark(own.id), mark('ergol'))) / 2;
	const above = seen.results.filter((r) => r.score.mark >= middle).length;
	await input(page, 'la-row-min', String(middle));
	assert.equal(page.saved().table.min, middle);
	assert.equal(count(), shown(above));
	await input(page, 'la-row-min', '');
	assert.equal(page.saved().table.min, null);
	assert.equal(count(), shown(4));
	await input(page, 'la-row-max', String(middle));
	assert.equal(page.saved().table.max, middle);
	assert.equal(count(), shown(4 - above));
	// An unreadable bound filters nothing; 0 is a bound.
	await input(page, 'la-row-max', 'abc');
	assert.equal(page.saved().table.max, null);
	assert.equal(count(), shown(4));
	await input(page, 'la-row-max', '0');
	assert.equal(page.saved().table.max, 0);
	assert.equal(count(), shown(0));
	await input(page, 'la-row-max', '');

	await input(page, 'la-row-query', 'nonsense <');
	assert.equal(page.saved().table.query, 'nonsense <');
	assert.notEqual(page.text('la-row-query-status'), '');
	await input(page, 'la-row-query', 'sfb >= 0');
	assert.equal(page.text('la-row-query-status'), '');

	for (const [id, key] of [
		['la-row-family', 'family'],
		['la-row-origin', 'origin'],
		['la-row-language', 'language'],
		['la-row-complete', 'complete']
	]) {
		const select = page.$(id);
		const before = select.value;
		const other = values(select).find((value) => value !== before && value !== 'yes');
		await page.choose(select, other);
		assert.equal(page.saved().table[key], other, id);
		await page.choose(select, before);
		assert.equal(page.saved().table[key], before, id);
	}
	await page.choose('la-row-family', own.id);
	assert.equal(count(), shown(1));
}

async function tableView() {
	const page = await open({ saved: { selected: ['bepo', 'ergol', own.id, 'qwerty'] } });
	await page.openView('table');
	const count = () => page.text('la-table-count');
	const shown = (n) => tr('layout_analysis.table.count', { shown: n, total: 4 });
	await page.choose('la-row-family', own.id);

	const absolute = page.$('la-table').textContent;
	await tick(page, 'la-table-relative', true);
	assert.equal(page.saved().table.relative, true);
	assert.notEqual(page.$('la-table').textContent, absolute, 'the table shows differences');
	await tick(page, 'la-table-relative', false);
	assert.equal(page.$('la-table').textContent, absolute);
	await tick(page, 'la-table-fold', true);
	assert.equal(page.saved().table.fold, true);
	page.all('#la-table button[data-pin]')[0].click();
	const pins = page.saved().table.pins;
	assert.equal(pins.length, 1);

	await page.press('la-table-csv');
	assert.equal(page.blobs.length, 1);
	const csv = await page.blobs[0].text();
	assert.ok(csv.includes(own.name), 'the CSV holds the rows');

	// « Reset » clears the filters and keeps the view: folding and pins.
	await input(page, 'la-row-name', 'x');
	await page.press('la-table-reset');
	const table = page.saved().table;
	assert.equal(table.name, '');
	assert.equal(table.family, '');
	assert.equal(table.fold, true);
	assert.deepEqual(table.pins, pins);
	assert.equal(page.$('la-row-name').value, '');
	assert.equal(page.$('la-row-family').value, '');
	assert.equal(count(), shown(4));
}

async function main() {
	// The first mount names the layouts the scenarios speak of.
	await open();
	await layoutList();
	await tableControls();
	await tableView();
	console.log("the comparer's list and table controls: OK");
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
