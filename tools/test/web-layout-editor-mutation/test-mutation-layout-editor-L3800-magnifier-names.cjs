// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-L3800-magnifier-names.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — Magnifier and Name Search Panels
 * DESCRIPTION:
 * What the character magnifier and the search by name are made of, what they
 * show while the Unicode names load and once they are there, and the hidden
 * field a copy goes through without a clipboard.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { onKey } = require('../lib/mutation-layout-editor-keys.cjs');
const { layer, openSource } = require('../lib/mutation-layout-editor-tools.cjs');
const { outline } = require('../lib/mutation-l3800-outline.cjs');

const HINT =
	'Hover a key, a palette character or a search result to see it enlarged with its code and name.';
const HEAD = [
	'section class=le-magnifier id=le-magnifier aria-labelledby=le-magnifier-title',
	'  h3 id=le-magnifier-title "Character magnifier"'
];
const EMPTY = [...HEAD, `  p class=le-note "${HINT}"`];

const magnifier = (page) => outline(page.get('#le-magnifier'));
const hover = (page, code) =>
	page.fire(page.get(`#le-board [data-code="${code}"] .keyviz-button`), 'pointerover');

async function search(page, query) {
	page.type('#le-name-search', query);
	page.click('#le-name-search-run');
}

test('the magnifier keeps what it shows until the names are there', async () => {
	const page = await onKey('KeyB');
	assert.deepEqual(magnifier(page), EMPTY);
	hover(page, 'KeyA');
	assert.deepEqual(magnifier(page), EMPTY);
	await page.settle();
	assert.deepEqual(magnifier(page), [
		...HEAD,
		'  p class=le-magnifier-glyph id=le-magnifier-glyph "a"',
		'  ul class=le-list id=le-magnifier-rows',
		'    li class=le-magnifier-row " "',
		'      code "U+0061"',
		'      small class=le-magnifier-name "LATIN SMALL LETTER A"',
		'      small class=le-magnifier-block " · Basic Latin"',
		'  button type=button id=le-magnifier-copy "Copy"'
	]);
	// With the names loaded, the next key is shown at once.
	hover(page, 'KeyB');
	assert.equal(page.text('#le-magnifier-glyph'), 'k');
});

test('the search is a landmark of two labeled fields, a button, help and results', async () => {
	const page = await onKey('KeyA');
	assert.deepEqual(outline(page.get('.le-name-search')), [
		'search class=le-name-search aria-label=Search',
		'  label class=le-inline "Search by name:"',
		'    input type=search id=le-name-search placeholder=e*acute, arrow, U+00E9',
		'  label class=le-inline "At most:"',
		'    input type=number id=le-name-limit min=1 max=20000',
		'  button type=button id=le-name-search-run "Search"',
		'  p class=le-note "Several words must all match; * stands for any text and ? for ' +
			'one character. A single character or U+00E9 finds that character."',
		'  div class=le-name-results id=le-name-results'
	]);
});

test('results are a counted grid; loaded names answer at once', async () => {
	const page = await onKey('KeyA');
	await search(page, 'U+00E9');
	assert.deepEqual(outline(page.get('#le-name-results')), [
		'div class=le-name-results id=le-name-results',
		'  p class=le-note "Loading the Unicode names…"'
	]);
	await page.settle();
	const answered = [
		'div class=le-name-results id=le-name-results',
		'  p class=le-note id=le-name-count "1\u00a0character(s) found."',
		'  ul class=le-palette-grid',
		'    li',
		'      button type=button class=le-glyph data-point=U+00E9 ' +
			'title=U+00E9 LATIN SMALL LETTER E WITH ACUTE draggable=true "é"'
	];
	assert.deepEqual(outline(page.get('#le-name-results')), answered);
	page.click('#le-name-search-run');
	assert.deepEqual(outline(page.get('#le-name-results')), answered);
});

test('without a clipboard the copy goes through a field hidden from readers', async () => {
	const page = await onKey('KeyB', { clipboard: 'none' });
	hover(page, 'KeyA');
	await page.settle();
	const copy = page.document.execCommand;
	let through = null;
	let attached = false;
	page.document.execCommand = (command) => {
		through = outline(page.active);
		// A browser copies only the selection of a field that is in the page.
		attached = page.active.parentNode === page.document.body;
		return copy(command);
	};
	page.click('#le-magnifier-copy');
	await page.settle();
	assert.deepEqual(through, ['textarea class=le-copy-buffer aria-hidden=true']);
	assert.equal(attached, true);
	assert.equal(page.env.clipboard, 'a');
});

test('with a clipboard no hidden field is used', async () => {
	const page = await onKey('KeyB');
	hover(page, 'KeyA');
	await page.settle();
	const commands = [];
	page.document.execCommand = (command) => commands.push(command) > 0;
	page.click('#le-magnifier-copy');
	await page.settle();
	assert.deepEqual(commands, []);
	assert.equal(page.env.clipboard, 'a');
});

const KEYS =
	'KeyA = { text = "a" }, KeyS = { text = " " }, KeyD = { dead_key = "acute" }, ' +
	'KeyF = { disabled = true }';
const DEAD = '[[dead_keys]]\nid = "acute"\nterminator = "\\u0301"\nrules = []\n';

test('a space is shown by its symbol, a dead key by its spacing accent', async () => {
	const page = await openSource(layer('base', [], KEYS) + DEAD);
	hover(page, 'KeyS');
	await page.settle();
	assert.equal(page.text('#le-magnifier-glyph'), '␣');
	hover(page, 'KeyD');
	assert.equal(page.text('#le-magnifier-glyph'), '´');
});

test('a key that types nothing shows the hint at once, names loaded or not', async () => {
	const page = await openSource(layer('base', [], KEYS) + DEAD);
	hover(page, 'KeyA');
	page.editor.render();
	assert.equal(page.text('#le-magnifier-glyph'), 'a');
	hover(page, 'KeyF');
	assert.deepEqual(magnifier(page), EMPTY);
});

test('once the names failed to load, the next key is shown at once', async () => {
	const page = await onKey('KeyB', { failScripts: ['unicode_names.js'] });
	hover(page, 'KeyA');
	await page.settle();
	hover(page, 'KeyB');
	assert.equal(page.text('#le-magnifier-glyph'), 'k');
});
