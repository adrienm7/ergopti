// tools/test/browser/site-entry-finder.cjs

/**
 * ==============================================================================
 * MODULE: Site Entry Finder Checks
 * DESCRIPTION:
 * The abbreviation lists hold every entry of the files the drivers load. Their
 * search finds an entry by what is typed,
 * without its accents, with an asterisk for ★, and by what is written; it says
 * how many there are, and an emptied field gives the lists back as they were.
 * site-structure.playwright.cjs runs these.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { parse } = require('smol-toml');
const repoPaths = require('../../lib/repo-paths.cjs');
const products = require('../../lib/products.cjs');

const LISTS = `/${products.name('app', 'route')}/text-expansion`;
const SEARCHED = 'french-magickey';
const CATALOGUE = repoPaths.abs('ergoptia.shared', 'hotstrings/data/catalogue');

/**
 * Every list the pages must show, read straight from the files the drivers
 * load: a category's own file, then the one of each language pack.
 * @returns {Array<{page: string, sections: string[][][]}>} The rows, section by section.
 */
function catalogueLists() {
	const read = (file) => parse(fs.readFileSync(path.join(CATALOGUE, file), 'utf8'));
	const { languages } = read('_index.toml');
	return ['autocorrection', 'magickey'].flatMap((category) => {
		const packs = languages.order.filter((pack) =>
			languages[pack].categories_order.includes(category)
		);
		return [
			{ page: category, file: `${category}.toml` },
			...packs.map((pack) => ({ page: `${pack}-${category}`, file: `${pack}/${category}.toml` }))
		].map(({ page, file }) => {
			const doc = read(file);
			const tables = Object.keys(doc).filter((key) => key !== '_meta');
			const ordered = doc._meta.sections_order.filter((name) => tables.includes(name));
			assert.deepEqual([...ordered].sort(), [...tables].sort(), `${file}: every table is ordered`);
			const rows = (section) =>
				doc[section].flatMap((table) =>
					Object.entries(table).map(([typed, { output }]) => [typed, output])
				);
			return { page, sections: ordered.map(rows) };
		});
	});
}

/** Each page lists its file in full, section by section, and a section opens from the keyboard. */
async function exerciseLists(page, address) {
	const lists = catalogueLists();
	assert.ok(lists.length > 0 && lists.every(({ sections }) => sections.length > 0));
	for (const { page: name, sections } of lists) {
		await page.goto(`${address}/${name}`, { waitUntil: 'networkidle' });
		const drawn = await page
			.locator('main details')
			.evaluateAll((parts) =>
				parts.map((part) =>
					[...part.querySelectorAll('tbody tr')].map((row) =>
						[...row.cells].map((cell) => cell.textContent)
					)
				)
			);
		assert.deepEqual(drawn, sections, `${name}: every entry of the catalogue is listed`);
		if (sections.length === 1) continue;
		const first = page.locator('main details').first();
		await first.locator('summary').focus();
		await page.keyboard.press('Enter');
		assert.equal(await first.evaluate((part) => part.open), true, `${name}: Enter opens a part`);
	}
}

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
	const address = origin + basePath + LISTS;
	await exerciseLists(page, address);
	await page.goto(`${address}/${SEARCHED}`, { waitUntil: 'networkidle' });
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
