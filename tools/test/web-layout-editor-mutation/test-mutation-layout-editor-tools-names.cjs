// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-tools-names.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Search by Unicode Name
 * DESCRIPTION:
 * The name search under the palette: how it is started, what it lists and says,
 * the cap on the number of results, and what a result puts in the key.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');

const ALPHA = 'greek small letter alpha';

async function inspected() {
	const page = await boot();
	await page.selectKey('KeyA');
	return page;
}

const results = (page) => page.$$('#le-name-results button');
const count = (page) => page.text('#le-name-count');
const counted = (page, id, value) => page.t(`layout_editor.names.${id}`, { count: value });

async function search(page, query, limit = '') {
	page.type('#le-name-search', query);
	page.type('#le-name-limit', limit);
	page.click('#le-name-search-run');
	await page.settle();
}

test('the search is labeled, empty at first, and capped at 1000', async () => {
	const page = await inspected();
	const field = page.get('#le-name-search');
	assert.equal(field.getAttribute('placeholder'), 'e*acute, arrow, U+00E9');
	assert.equal(field.value, '');
	assert.equal(page.get('.le-name-search').getAttribute('aria-label'), 'Search');
	const limit = page.get('#le-name-limit');
	assert.equal(limit.value, '1000');
	assert.equal(limit.getAttribute('min'), '1');
	assert.equal(limit.getAttribute('max'), '20000');
	assert.equal(page.text('#le-name-search-run'), 'Search');
	assert.deepEqual(
		page.$$('.le-name-search > label').map((label) => label.textContent),
		['Search by name:', 'At most:']
	);
	assert.equal(
		page.text('.le-name-search > p'),
		'Several words must all match; * stands for any text and ? for one character. ' +
			'A single character or U+00E9 finds that character.'
	);
	assert.equal(page.get('#le-name-results').childNodes.length, 0);
});

test('the first search says it is loading, then lists each character with its name', async () => {
	const page = await inspected();
	page.type('#le-name-search', ALPHA);
	page.click('#le-name-search-run');
	assert.equal(page.text('#le-name-results .le-note'), 'Loading the Unicode names…');
	await page.settle();
	const found = results(page);
	assert.equal(found.length, 27);
	assert.equal(count(page), counted(page, 'count', 27));
	assert.equal(found[1].textContent, 'α');
	assert.equal(found[1].title, 'U+03B1 GREEK SMALL LETTER ALPHA');
	assert.equal(found[1].getAttribute('data-point'), 'U+03B1');
	assert.equal(found[1].getAttribute('draggable'), 'true');
});

test('a list cut at the cap says so, and a search with no match says that', async () => {
	const page = await inspected();
	await search(page, ALPHA, '2');
	assert.equal(results(page).length, 2);
	assert.equal(count(page), counted(page, 'truncated', 2));
	await search(page, 'zzzzqq');
	assert.equal(results(page).length, 0);
	assert.equal(count(page), 'No character matches.');
});

test('the cap typed is brought back between 1 and 20000, whole', async () => {
	const page = await inspected();
	for (const [typed, kept] of [
		['', '1000'],
		['0', '1000'],
		['-5', '1'],
		['2.7', '2'],
		['20000', '20000'],
		['999999', '20000']
	]) {
		await search(page, 'U+00E9', typed);
		assert.equal(page.get('#le-name-limit').value, kept, typed);
	}
});

test('Enter searches and is kept from the form; other keys do nothing', async () => {
	const page = await inspected();
	page.type('#le-name-search', 'U+00E9');
	assert.equal(page.press('#le-name-search', 'e').defaultPrevented, false);
	await page.settle();
	assert.equal(results(page).length, 0);
	assert.equal(page.press('#le-name-search', 'Enter').defaultPrevented, true);
	await page.settle();
	assert.equal(count(page), counted(page, 'count', 1));
});

test('a redraw keeps the query, the cap and the answer', async () => {
	const page = await inspected();
	await search(page, ALPHA, '3');
	page.editor.render();
	assert.equal(page.get('#le-name-search').value, ALPHA);
	assert.equal(page.get('#le-name-limit').value, '3');
	assert.equal(results(page).length, 3);
});

test('a result is added to the text of the key, dragged or magnified', async () => {
	const page = await inspected();
	await search(page, 'U+00E9');
	const [result] = results(page);
	page.click(result);
	assert.equal(page.get('#le-text').value, 'aé');
	assert.equal(page.active, page.get('#le-text'));
	const carried = [];
	page.fire(result, 'dragstart', {
		dataTransfer: { setData: (type, value) => carried.push([type, value]) }
	});
	assert.deepEqual(carried, [['application/x-ergopti-character', 'é']]);
	for (const type of ['mouseenter', 'focus']) {
		page.fire(result, type);
		assert.equal(page.text('#le-magnifier-glyph'), 'é', type);
	}
});
