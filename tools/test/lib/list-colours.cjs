// tools/test/lib/list-colours.cjs

/**
 * ==============================================================================
 * MODULE: Drop-Down List Colours
 * DESCRIPTION:
 * Which shared pages show a drop-down list and the colours their stylesheets
 * give it, read from the files. A list a page leaves to the browser is grey in
 * the dark appearance, its text at 5.3:1 (test-app-colour-contrast.cjs).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const postcss = require('postcss');

/** Whether a page shows a list: in its markup, or created by its scripts. */
const LIST = /<select\b|createElement\('select'\)|\bel\('select'/;
/** A list keyviz draws, which its own stylesheet colours, is not the page's. */
const KEYVIZ_RULE = /\.keyviz/;

/**
 * The colours a page's stylesheets give its lists.
 * @param {string[]} sheets - The text of the page's stylesheets.
 * @returns {{background: string|null, color: string|null}} The last value of each, or null.
 */
function listColours(sheets) {
	const found = { background: null, color: null };
	for (const sheet of sheets)
		postcss.parse(sheet).walkRules(/\bselect\b/, (rule) => {
			if (KEYVIZ_RULE.test(rule.selector)) return;
			rule.walkDecls(/^(background|background-color|color)$/, (declaration) => {
				found[declaration.prop === 'color' ? 'color' : 'background'] = declaration.value;
			});
		});
	return found;
}

/** The pages of a folder that show a list, by folder name. */
function pagesWithLists(ui) {
	return fs
		.readdirSync(ui, { withFileTypes: true })
		.filter(
			(entry) => entry.isDirectory() && fs.existsSync(path.join(ui, entry.name, 'index.html'))
		)
		.map((entry) => entry.name)
		.filter((id) =>
			fs
				.readdirSync(path.join(ui, id))
				.filter((name) => name === 'index.html' || name.endsWith('.js'))
				.some((name) => LIST.test(fs.readFileSync(path.join(ui, id, name), 'utf8')))
		);
}

/** The text of every stylesheet a page links, in order. */
function pageSheets(folder) {
	const html = fs.readFileSync(path.join(folder, 'index.html'), 'utf8');
	return (
		[...html.matchAll(/<link rel="stylesheet" href="([^"]+)"/g)]
			// A version after « ? » makes a browser read the file again.
			.map((link) => path.join(folder, link[1].split('?')[0]))
			.filter((file) => fs.existsSync(file))
			.map((file) => fs.readFileSync(file, 'utf8'))
	);
}

/** The theme token a value is, or undefined for a page's own name. */
const themeToken = (value) => value.match(/^var\(--((?:theme|scale)-[a-z0-9-]+)\)$/)?.[1];

/**
 * Every page that shows a list gives it both its colours.
 * @param {string} ui - The folder of the shared pages.
 * @param {(text: string, back: string, dark: boolean, what: string) => void} measure - Refuses a
 *   pair of theme tokens too close to each other. A pair a page names itself is left to its scan.
 */
function checkLists(ui, measure) {
	assert.deepEqual(
		listColours(['select { font: inherit } .keyviz-root select { color: red; background: red }']),
		{ background: null, color: null },
		'a list left to the browser must be seen'
	);
	const pages = pagesWithLists(ui);
	for (const known of ['ergotype', 'layout_try', 'onboarding'])
		assert.ok(pages.includes(known), `${known} shows lists`);
	for (const id of pages) {
		const { color, background } = listColours(pageSheets(path.join(ui, id)));
		assert.ok(
			color !== null && background !== null,
			`${id}: its lists keep the browser's colours, 5.3:1 in the dark appearance`
		);
		const [text, back] = [color, background].map(themeToken);
		if (!text || !back) continue;
		for (const dark of [false, true])
			measure(text, back, dark, `${dark ? 'dark' : 'light'} ${id} list`);
	}
}

module.exports = { checkLists };
