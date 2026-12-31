// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-tools-stickers.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Key Stickers
 * DESCRIPTION:
 * The « Stickers » tool and the printable sheet it drives: which levels each
 * sticker prints, the capitals it leaves out, the exact size in millimeters and
 * the print button.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot, plain } = require('../lib/mutation-layout-editor-page.cjs');
const { layer, openSource } = require('../lib/mutation-layout-editor-tools.cjs');

const SOURCE = [
	`
[[dead_keys]]
id = "circ"
terminator = "^"
rules = [{ input = "a", text = "â" }]
`,
	layer('shift_altgr', ['shift', 'alt'], 'KeyA = { text = "Æ" }, KeyB = { text = "ß" }'),
	layer(
		'base',
		[],
		'KeyA = { text = "a" }, KeyB = { text = "b" }, KeyC = { dead_key = "circ" }, KeyE = { text = "e" }'
	),
	layer(
		'shift',
		['shift'],
		'KeyA = { text = "A" }, KeyB = { text = "!" }, KeyC = { text = "C" }, KeyD = { text = "D" }, ' +
			'KeyE = { dead_key = "circ" }'
	),
	layer('altgr', ['alt'], 'KeyA = { text = "æ" }, KeyB = { text = "ß" }'),
	layer('extra', ['control'], 'KeyA = { text = "x" }')
].join('');

async function stickering() {
	const page = await openSource(SOURCE);
	await page.openTool('stickers');
	return page;
}

/** The printed legends of one key, level by level. */
function sticker(page, code) {
	const keys = plain(
		page.run(
			'LAYER_EDITOR_DATA.keys.filter((k) => k.kind === "key" && k.character).map((k) => k.code)'
		)
	);
	const spans = page.$$('.le-sticker')[keys.indexOf(code)].querySelectorAll('span');
	return Array.from(spans, (span) => [span.getAttribute('class'), span.textContent]);
}

const levels = (page, code) => sticker(page, code).map(([name]) => name.replace('le-sticker-', ''));
const printed = (page, code) => sticker(page, code).map(([, text]) => text);
const box = (page, id) => page.get(`#le-sticker-layer-${id}`);

// ============================
// ======= 1/ The sheet =======
// ============================

test('one sticker per character key prints the four usual levels, in layer order', async () => {
	const page = await stickering();
	const keys = page.run(
		'LAYER_EDITOR_DATA.keys.filter((k) => k.kind === "key" && k.character).length'
	);
	assert.equal(page.$$('.le-sticker').length, keys);
	assert.equal(page.get('#le-stickers').getAttribute('aria-hidden'), 'true');
	assert.deepEqual(levels(page, 'KeyA'), ['base', 'shift', 'altgr', 'shift_altgr']);
	assert.deepEqual(printed(page, 'KeyA'), ['a', 'A', 'æ', 'Æ']);
	assert.deepEqual(printed(page, 'KeyD'), ['', 'D', '', '']);
	assert.equal(printed(page, 'KeyC')[0], '^');
});

test('a layer can be added to the stickers and taken off them', async () => {
	const page = await stickering();
	const ids = page.doc().layers.map((entry) => `le-sticker-layer-${entry.id}`);
	assert.deepEqual(
		page.$$('#le-sticker-levels input[type="checkbox"]').map((input) => input.id),
		[...ids, 'le-sticker-hide-case']
	);
	assert.equal(box(page, 'base').checked, true);
	assert.equal(box(page, 'extra').checked, false);
	page.check(box(page, 'extra'), true);
	assert.equal(box(page, 'extra').checked, true);
	assert.deepEqual(printed(page, 'KeyA'), ['Æ', 'a', 'A', 'æ', 'x']);
	page.check(box(page, 'shift_altgr'), false);
	page.check(box(page, 'base'), false);
	assert.deepEqual(levels(page, 'KeyA'), ['shift', 'altgr', 'extra']);
	assert.equal(box(page, 'base').checked, false);
	assert.equal(page.text('#le-sticker-levels h3'), 'Levels on the stickers');
});

test('a Shift legend that is only the capital of the base can be left out', async () => {
	const page = await stickering();
	const hide = () => page.get('#le-sticker-hide-case');
	assert.equal(hide().checked, false);
	page.check(hide(), true);
	assert.equal(hide().checked, true);
	// KeyA: A repeats a, and Æ repeats æ on AltGr. KeyB: « ! » is not the capital of b. KeyC and KeyE hold
	// a dead key on one level, KeyD has no base: all kept.
	assert.deepEqual(printed(page, 'KeyA'), ['a', '', 'æ', '']);
	assert.deepEqual(printed(page, 'KeyB'), ['b', '!', 'ß', 'ß']);
	assert.deepEqual(printed(page, 'KeyC').slice(0, 2), ['^', 'C']);
	assert.deepEqual(printed(page, 'KeyE').slice(0, 2), ['e', '^']);
	assert.deepEqual(printed(page, 'KeyD'), ['', 'D', '', '']);
	page.check(hide(), false);
	assert.deepEqual(printed(page, 'KeyA'), ['a', 'A', 'æ', 'Æ']);
});

// =======================================
// ======= 2/ Size and printing ==========
// =======================================

test('the size is left to the page until a size in range is typed', async () => {
	const page = await stickering();
	const sheet = () => page.get('#le-stickers');
	const field = () => page.get('#le-sticker-mm');
	assert.equal(field().value, '');
	assert.equal(field().getAttribute('min'), '8');
	assert.equal(field().getAttribute('max'), '30');
	assert.equal(field().getAttribute('placeholder'), 'fit');
	assert.equal(sheet().getAttribute('class'), 'le-stickers');
	assert.equal(sheet().getAttribute('style'), null);
	for (const [typed, kept] of [
		['8', '8'],
		['30', '30'],
		['18.5', '18.5'],
		['7.9', ''],
		['31', ''],
		['18', '18'],
		['', '']
	]) {
		page.type('#le-sticker-mm', typed);
		assert.equal(field().value, kept, typed);
		assert.equal(sheet().getAttribute('class'), kept ? 'le-stickers exact' : 'le-stickers', typed);
		assert.equal(sheet().getAttribute('style'), kept ? `--le-sticker-size:${kept}mm` : null, typed);
	}
});

test('« Print stickers » opens the print dialog', async () => {
	const page = await stickering();
	assert.equal(page.env.prints, 0);
	assert.equal(page.text('#le-print'), 'Print stickers');
	page.click('#le-print');
	assert.equal(page.env.prints, 1);
	assert.equal(page.text('#le-sticker-tool h2'), 'Stickers');
	assert.equal(
		page.text('#le-sticker-tool .le-note'),
		'Print one sticker per key with its characters, to stick on your keycaps.'
	);
});

// ====================================
// ======= 3/ Imported layouts ========
// ====================================

test('an imported .keylayout has no stickers and no levels to choose', async () => {
	const source = await boot();
	await source.openTool('export');
	source.choose('#le-export-format', 'macos_iso');
	source.click('#le-export-download');
	await source.settle();
	const page = await boot();
	await page.openFile('mine.keylayout', await source.downloads[0].text());
	await page.openTool('stickers');
	assert.equal(page.$$('.le-sticker').length, 0);
	assert.equal(page.$('#le-sticker-levels'), null);
	assert.ok(page.$('#le-print'));
});
