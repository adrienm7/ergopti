// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-tools-magnifier.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Character Magnifier
 * DESCRIPTION:
 * The magnifier beside the board: what hovering or focusing a key or a glyph
 * shows (code point, Unicode name, block, dead key), the states of the names
 * table it loads, and its « Copy » button with and without a clipboard.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const { layer, openSource } = require('../lib/mutation-layout-editor-tools.cjs');

const HINT =
	'Hover a key, a palette character or a search result to see it enlarged with its code and name.';
const UNNAMED = 'No Unicode name (unassigned or private use)';
const TABLE = 'unicode_names.js';

const rows = (page) =>
	page.$$('#le-magnifier-rows li').map((row) => ({
		code: row.querySelector('code').textContent,
		name: row.querySelector('.le-magnifier-name').textContent,
		block: row.querySelector('.le-magnifier-block')
			? row.querySelector('.le-magnifier-block').textContent
			: null
	}));

const keyButton = (page, code) => page.get(`#le-board [data-code="${code}"] .keyviz-button`);

async function hovered(page, code) {
	page.fire(keyButton(page, code), 'pointerover');
	await page.settle();
	return page.get('#le-magnifier-glyph');
}

const A_ROW = { code: 'U+0061', name: 'LATIN SMALL LETTER A', block: ' · Basic Latin' };

// ==============================
// ======= 1/ The glyph =========
// ==============================

test('the magnifier says what to do until something is pointed at', async () => {
	const page = await boot();
	assert.equal(page.text('#le-magnifier-title'), 'Character magnifier');
	assert.equal(page.text('#le-magnifier .le-note'), HINT);
	assert.equal(page.get('#le-magnifier').getAttribute('aria-labelledby'), 'le-magnifier-title');
});

test('a hovered or focused key is shown large with its code, name and block', async () => {
	for (const type of ['pointerover', 'focusin']) {
		const page = await boot();
		page.fire(keyButton(page, 'KeyA'), type);
		await page.settle();
		assert.equal(page.text('#le-magnifier-glyph'), 'a', type);
		assert.equal(page.get('#le-magnifier-glyph').getAttribute('class'), 'le-magnifier-glyph');
		assert.deepEqual(rows(page), [A_ROW], type);
		assert.equal(page.text('#le-magnifier-title'), 'Character magnifier');
	}
});

test('a hovered or focused palette glyph is magnified too', async () => {
	const page = await boot();
	await page.selectKey('KeyB');
	for (const [index, type, char] of [
		[0, 'mouseenter', '¡'],
		[1, 'focus', '¢']
	]) {
		page.fire(page.$$('#le-palette button')[index], type);
		await page.settle();
		assert.equal(page.text('#le-magnifier-glyph'), char);
	}
});

test('a dead key is shown as its bare accent, marked as dead', async () => {
	const page = await boot();
	const glyph = await hovered(page, 'Backslash');
	assert.equal(glyph.textContent, '^');
	assert.equal(glyph.getAttribute('class'), 'le-magnifier-glyph key-legend-dead');
	const plain = await hovered(page, 'KeyA');
	assert.equal(plain.getAttribute('class'), 'le-magnifier-glyph');
});

test('each character has its row, with a word when Unicode names none or has no block', async () => {
	const text = 'KeyA = { text = "a\\uE000\\u2FE0" }';
	const page = await openSource(layer('base', [], text));
	await hovered(page, 'KeyA');
	assert.deepEqual(rows(page), [
		A_ROW,
		{ code: 'U+E000', name: UNNAMED, block: ' · Private Use Area' },
		{ code: 'U+2FE0', name: UNNAMED, block: null }
	]);
});

// ====================================
// ======= 2/ The names table =========
// ====================================

test('while the names load, a redraw says so; then they appear', async () => {
	const page = await boot();
	page.fire(keyButton(page, 'KeyA'), 'pointerover');
	page.editor.render();
	assert.deepEqual(rows(page), [
		{ code: 'U+0061', name: 'Loading the Unicode names…', block: null }
	]);
	await page.settle();
	assert.deepEqual(rows(page), [A_ROW]);
});

test('a names table that cannot be loaded is said, and not asked again', async () => {
	const page = await boot({ failScripts: [TABLE] });
	const unavailable = 'The Unicode names table could not be loaded.';
	await hovered(page, 'KeyA');
	assert.deepEqual(rows(page), [{ code: 'U+0061', name: unavailable, block: null }]);
	await hovered(page, 'KeyB');
	assert.equal(rows(page)[0].name, unavailable);
	await page.selectKey('KeyA');
	page.click('#le-name-search-run');
	await page.settle();
	assert.deepEqual(
		page.$$('#le-name-results p').map((p) => [p.getAttribute('class'), p.textContent]),
		[['le-message error', unavailable]]
	);
});

// ============================
// ======= 3/ Copying =========
// ============================

async function copied(options) {
	const page = await boot(options);
	await hovered(page, 'KeyA');
	assert.equal(page.text('#le-magnifier-copy'), 'Copy');
	page.click('#le-magnifier-copy');
	await page.settle();
	return page;
}

test('Copy puts the character in the clipboard and says so', async () => {
	const page = await copied();
	assert.equal(page.env.clipboard, 'a');
	assert.deepEqual(page.message(), { kind: 'ok', text: 'Copied: a' });
});

test('without a clipboard the page copies through a hidden field it removes', async () => {
	const page = await copied({ clipboard: 'none' });
	assert.equal(page.env.clipboard, 'a');
	assert.deepEqual(page.message(), { kind: 'ok', text: 'Copied: a' });
	assert.equal(page.$('.le-copy-buffer'), null);
});

test('a clipboard that refuses everything is said', async () => {
	const page = await copied({ clipboard: 'refuse' });
	assert.equal(page.message().kind, 'error');
	assert.equal(
		page.message().text,
		'The text could not be copied to the clipboard. Another program may be holding the ' +
			'clipboard: try again.'
	);
	assert.equal(page.$('.le-copy-buffer'), null);
});
