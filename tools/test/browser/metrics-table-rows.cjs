// tools/test/browser/metrics-table-rows.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Rows Drawn in Batches
 * DESCRIPTION:
 * Fills the typing metrics window with a tab of 5,000 sequences and reads its
 * table as a user does. Run by metrics-card-colours.playwright.cjs.
 *
 * ROOT CAUSE:
 * A year of typing holds tens of thousands of distinct sequences in a tab and
 * each was a row of eight cells, laid out whole at every tab, sort or search:
 * near seven seconds without an answer for 20,000 (2026-12-22).
 *
 * WHAT IT PROVES, without a clock:
 * 1. a tab draws its first rows only, and says how many there are in all;
 * 2. scrolling near the end, and « Show more » from the keyboard, draw the next
 *    ones after them, in order, none removed or drawn twice;
 * 3. the search finds a sequence whose row was never drawn;
 * 4. a tab whose rows are all drawn shows no button.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

const SEQUENCES = 5000;
const FEW = 12;

/** The range's tables: many trigrams, a few characters. Run in the page. */
function publish([many, few]) {
	const letters = 'abcdefghijklmnopqrstuvwxyz';
	const trigram = (i) =>
		letters[Math.floor(i / 676) % 26] + letters[Math.floor(i / 26) % 26] + letters[i % 26];
	const table = (count, key) =>
		Object.fromEntries(
			Array.from({ length: count }, (_, i) => [key(i), { c: count + 1 - i, e: 0, hs: 0, t: 100 }])
		);
	window.publishTypingMetricsData(
		{
			manifest: {
				'2026-11-10': {
					Code: { category: 'Work', chars: many, time: 3600000, app_time_ms: 7200000 }
				}
			},
			initial_data: {
				historical: { c: table(few, (i) => letters[i]), tg: table(many, trigram) },
				today: {}
			},
			app_icons: {},
			kc_layout: {}
		},
		{ manifest_revision: 1, assets_revision: 1 }
	);
}

/** The drawn rows' numbers, the button's state and the announced count. */
function tableState() {
	const table = document.getElementById('metrics_table');
	const button = document.getElementById('metrics_table_more');
	return {
		numbers: [...table.querySelectorAll('tbody .row-num')].map((node) => Number(node.textContent)),
		indexes: [...table.tBodies[0].rows].map((row) => Number(row.getAttribute('aria-rowindex'))),
		rowCount: Number(table.getAttribute('aria-rowcount')),
		headers: table.tHead.rows.length,
		more: button.hidden ? null : button.textContent
	};
}

/**
 * @param {import('playwright').Page} page - The window, its strings loaded.
 */
async function exerciseTableRows(page) {
	// A window reads its first range once: it opens again on this one.
	await page.reload();
	await page.evaluate(() => window.show_typing_view('tables'));
	await page.evaluate(publish, [SEQUENCES, FEW]);
	await page.waitForFunction(
		(few) => document.querySelectorAll('#metrics_table tbody .row-num').length === few,
		FEW
	);
	assert.equal((await page.evaluate(tableState)).more, null, 'every character is drawn');

	await page.evaluate(() => window.switch_tab('tg'));
	await page.waitForFunction(() => !document.getElementById('metrics_table_more').hidden);
	const first = await page.evaluate(tableState);
	assert.ok(first.numbers.length < SEQUENCES / 5, `${first.numbers.length} rows drawn at once`);
	assert.equal(first.rowCount, first.headers + SEQUENCES, 'the table says how many rows it has');
	assert.match(first.more, /\d/, 'the button says how many are left');

	const grown = async (before, how) => {
		await page.waitForFunction(
			(count) => document.querySelectorAll('#metrics_table tbody .row-num').length > count,
			before.numbers.length
		);
		const after = await page.evaluate(tableState);
		assert.deepEqual(
			after.numbers,
			after.numbers.map((_, i) => i + 1),
			`${how}: the next rows follow, each once`
		);
		assert.deepEqual(
			after.indexes,
			after.numbers.map((number) => after.headers + number),
			`${how}: each row says its place`
		);
		return after;
	};
	await page.focus('#metrics_table_more');
	await page.keyboard.press('Enter');
	const pressed = await grown(first, 'the button');
	assert.equal(
		await page.evaluate(() => document.activeElement.id),
		'metrics_table_more',
		'the button keeps the focus'
	);
	await page.evaluate(() => {
		document.activeElement.blur();
		document.getElementById('metrics_table_more').scrollIntoView();
	});
	const scrolled = await grown(pressed, 'scrolling');
	await page.evaluate(() => {
		window.render_table();
		return new Promise((resolve) => requestAnimationFrame(() => setTimeout(resolve, 0)));
	});
	assert.ok(
		(await page.evaluate(tableState)).numbers.length >= scrolled.numbers.length,
		'fresh counts keep the rows the reader scrolled to'
	);

	// Sorted by count, the last trigram is the last row, which is not drawn.
	const hidden = await page.evaluate(
		() =>
			window
				.eval('app_state')
				.rendered_list.slice()
				.sort((a, b) => a.count - b.count)[0].key
	);
	await page.evaluate((query) => {
		const input = document.getElementById('search_input');
		input.value = query;
		window.handle_search();
	}, hidden);
	await page.waitForFunction(
		() => document.querySelectorAll('#metrics_table tbody .row-num').length === 1
	);
	assert.equal((await page.evaluate(tableState)).more, null, 'a single result, no button');
	console.log(`metrics table: ${SEQUENCES} sequences drawn in batches, searched whole`);
}

module.exports = { exerciseTableRows };
