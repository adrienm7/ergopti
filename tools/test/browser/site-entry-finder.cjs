// tools/test/browser/site-entry-finder.cjs

/**
 * ==============================================================================
 * MODULE: Site Entry Finder Checks
 * DESCRIPTION:
 * The search over the abbreviation lists finds an entry by what is typed,
 * without its accents, with an asterisk for ★, and by what is written; it says
 * how many there are, and an emptied field gives the lists back as they were.
 * site-structure.playwright.cjs runs these.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const products = require('../../lib/products.cjs');

const LISTS = `/${products.name('app', 'route')}/text-expansion/french-magickey`;

/** The lists shown, their rows and those of the results. */
function shown(page) {
	return page.evaluate(() => {
		const rows = (root) =>
			[...root.querySelectorAll('tbody tr')].map((row) =>
				[...row.cells].map((cell) => cell.textContent)
			);
		const results = document.querySelector('.finder table');
		return {
			lists: [...document.querySelectorAll('main details')].filter((list) => !list.hidden).length,
			all: [...document.querySelectorAll('main details')].flatMap(rows),
			found: results.hidden ? [] : rows(results),
			status: document.querySelector('.finder [role=status]').textContent
		};
	});
}

async function exerciseEntryFinder(page, origin, basePath) {
	await page.goto(origin + basePath + LISTS, { waitUntil: 'networkidle' });
	const before = await shown(page);
	assert.ok(before.all.length > 0 && before.lists > 0, 'The lists are there without a search');
	const accented = before.all.find(([typed, written]) => /★$/.test(typed) && /[éèà]/.test(written));
	const [typed, written] = accented;
	const field = page.locator('.finder input');
	const plain = (text) => text.normalize('NFD').replace(/\p{M}/gu, '');
	for (const query of [typed.replace('★', '*'), plain(written).toUpperCase()]) {
		await field.fill(query);
		const { lists, found, status } = await shown(page);
		assert.equal(lists, 0, 'The matches take the place of the lists');
		assert.ok(
			found.some((row) => row[0] === typed && row[1] === written),
			`« ${query} » finds « ${typed} »`
		);
		assert.match(status, /\d/, 'The number of matches is announced');
	}
	await field.fill('a');
	const many = await shown(page);
	assert.equal(many.found.length, 20, 'A long result is cut');
	assert.ok(
		many.found[0][0].toLowerCase().startsWith('a'),
		'What starts with the search comes first'
	);
	await field.fill('zzzz');
	const none = await shown(page);
	assert.deepEqual(none.found, []);
	assert.notEqual(none.status, '', 'No match is said');
	await field.fill('');
	assert.deepEqual(await shown(page), before, 'An emptied field gives the lists back');
}

module.exports = { exerciseEntryFinder };
