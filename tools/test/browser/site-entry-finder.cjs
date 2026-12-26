// tools/test/browser/site-entry-finder.cjs

/**
 * ==============================================================================
 * MODULE: Site Entry Finder Checks
 * DESCRIPTION:
 * The abbreviation lists hold every entry of the files the drivers load. Their
 * search finds an entry by what is typed,
 * without its accents, with an asterisk for ★, and by what is written; it says
 * how many there are, and an emptied field gives the lists back as they were.
 * The same field on the home page and over every family, and the variables page,
 * whose field runs the app's own template engine.
 * site-structure.playwright.cjs runs these.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { parse } = require('smol-toml');
const repoPaths = require('../../lib/repo-paths.cjs');
const products = require('../../lib/product/products.cjs');

const LISTS = `/${products.name('app', 'route')}/text-expansion`;
const ACTIONS = `/${products.name('app', 'route')}/actions`;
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

/** Wait until the status says something. */
function said(page, words) {
	return page.waitForFunction(
		({ source }) =>
			new RegExp(source).test(document.querySelector('.finder [role=status]').textContent),
		{ source: words.source }
	);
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

/** The field over every family: its own examples find something, and any entry is found. */
async function exerciseWholeFinder(page, origin, address) {
	const [{ sections }] = catalogueLists().slice(-1);
	const [[typed, written]] = sections[0];
	for (const place of [origin, address]) {
		await page.goto(place, { waitUntil: 'networkidle' });
		const status = page.locator('.finder [role=status]');
		for (const example of await page.locator('.finder button').all()) {
			await example.click();
			await status.filter({ hasText: /\d/ }).waitFor();
			await page.locator('.finder input').fill('');
			await page.waitForFunction(
				() => document.querySelector('.finder [role=status]').textContent === ''
			);
		}
		await page.locator('.finder input').fill(typed);
		await page.locator('.finder td', { hasText: written }).first().waitFor();
	}
}

/** The variables page: its list is the registry's, and its field runs the app's engine. */
async function exerciseVariables(page, address) {
	await page.goto(`${address}/variables`, { waitUntil: 'networkidle' });
	const registry = JSON.parse(
		fs.readFileSync(
			repoPaths.abs('ergoptia.shared', 'hotstrings/data/template_variables.json'),
			'utf8'
		)
	);
	assert.deepEqual(
		(await page.locator('.matrix tbody th').allTextContents()).sort(),
		[...registry.variables, ...registry.filters].map(({ syntax }) => syntax).sort(),
		'Every variable and filter is listed'
	);
	const output = page.locator('.template output');
	await output.filter({ hasText: /\S/ }).waitFor();
	await page.locator('.template textarea').fill('{year}|{calc:6*7}');
	assert.equal(await output.textContent(), `${new Date().getFullYear()}|42`);
	await page.locator('.template textarea').fill('{nothing}');
	assert.match(await output.textContent(), /nothing/, 'A refusal names what is wrong');
}

/**
 * The actions page: every picker heading that holds actions is a list, an action no system
 * shares is found by its system, and a name is plain text, without the picker's picture.
 */
async function exerciseActions(page, address) {
	const catalogue = parse(
		fs
			.readFileSync(repoPaths.abs('ergoptia.shared', 'shortcuts/data/actions/actions.toml'), 'utf8')
			.replace(/^\uFEFF+/, '')
	);
	await page.goto(address, { waitUntil: 'networkidle' });
	const { all, lists } = await shown(page);
	const headings = catalogue.sg_order.items.filter((item) => item.startsWith('##'));
	// One more list than the headings: the swipes that follow the finger.
	assert.equal(lists, headings.length + 1, 'Each heading of the pickers is a list');
	for (const [name, systems] of all) {
		assert.match(name, /^(?:\p{L}|⌘)/u, `« ${name} » starts with its first word`);
		assert.notEqual(systems, '', `« ${name} » says where it runs`);
	}
	await page.locator('.finder input').fill('macos');
	await said(page, /\d/);
	const { found } = await shown(page);
	assert.ok(found.length > 0 && found.every((row) => /macOS/.test(row[1])), 'A system is a search');
	assert.equal(await page.locator('.finder td code').count(), 0, 'A name is no code');
}

async function exerciseEntryFinder(page, origin, basePath) {
	const address = origin + basePath + LISTS;
	await exerciseLists(page, address);
	await exerciseWholeFinder(page, `${origin}${basePath}/`, address);
	await exerciseVariables(page, address);
	await exerciseActions(page, `${origin}${basePath}${ACTIONS}`);
	await page.goto(`${address}/${SEARCHED}`, { waitUntil: 'networkidle' });
	const before = await shown(page);
	assert.ok(before.all.length > 0 && before.lists > 0, 'The lists are there without a search');
	const accented = before.all.find(([typed, written]) => /★$/.test(typed) && /[éèà]/.test(written));
	const [typed, written] = accented;
	const field = page.locator('.finder input');
	const plain = (text) => text.normalize('NFD').replace(/\p{M}/gu, '');
	for (const query of [typed.replace('★', '*'), plain(written).toUpperCase()]) {
		await field.fill(query);
		await said(page, /\d/);
		const { lists, found, status } = await shown(page);
		assert.equal(lists, 0, 'The matches take the place of the lists');
		assert.ok(
			found.some((row) => row[0] === typed && row[1] === written),
			`« ${query} » finds « ${typed} »`
		);
		assert.match(status, /\d/, 'The number of matches is announced');
	}
	await field.fill('a');
	await said(page, /20/);
	const many = await shown(page);
	assert.equal(many.found.length, 20, 'A long result is cut');
	assert.ok(
		many.found[0][0].toLowerCase().startsWith('a'),
		'What starts with the search comes first'
	);
	await field.fill('zzzz');
	await said(page, /^\D+$/);
	const none = await shown(page);
	assert.deepEqual(none.found, []);
	assert.notEqual(none.status, '', 'No match is said');
	await field.fill('');
	await said(page, /^$/);
	assert.deepEqual(await shown(page), before, 'An emptied field gives the lists back');
}

module.exports = { exerciseEntryFinder };
