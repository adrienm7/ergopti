// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-tools-palette.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Palette and Code Points
 * DESCRIPTION:
 * The Unicode palette of the key inspector: its blocks, what a clicked or
 * dragged glyph puts in the key, a code point typed by hand, and « Locate »,
 * which names the keys typing a character.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');

const DRAG_TYPE = 'application/x-ergopti-character';
const INVALID =
	'Not a valid Unicode code point. Type a hexadecimal value up to 10FFFF, such as U+00E9.';

async function inspected() {
	const page = await boot();
	await page.selectKey('KeyA');
	return page;
}

const glyphs = (page) => page.$$('#le-palette button');
const insertButton = (page) => page.$$('.le-palette > button')[0];

function insert(page, value) {
	page.type('#le-text', '');
	page.type('#le-codepoint', value);
	page.click(insertButton(page));
	return page.get('#le-text').value;
}

// ============================
// ======= 1/ Glyphs ==========
// ============================

test('the palette shows every character of the chosen block, with its code point', async () => {
	const page = await inspected();
	const latin = glyphs(page);
	assert.equal(latin.length, 95);
	assert.equal(latin[0].textContent, '¡');
	assert.equal(latin[0].title, 'U+00A1');
	assert.equal(latin[94].textContent, 'ÿ');
	assert.equal(latin[94].title, 'U+00FF');
	assert.equal(latin[0].getAttribute('draggable'), 'true');
	assert.equal(page.text('.le-palette > summary'), 'Unicode palette');
	assert.equal(page.get('#le-codepoint').getAttribute('placeholder'), 'U+00E9');
	assert.equal(page.get('#le-codepoint').getAttribute('size'), '8');
	assert.equal(insertButton(page).textContent, 'Insert');
});

test('choosing a block redraws its glyphs and keeps the palette open', async () => {
	const page = await inspected();
	const details = page.get('.le-palette');
	assert.equal(details.hasAttribute('open'), false);
	details.open = true;
	page.fire(details, 'toggle');
	page.choose('#le-palette-block', 'greek');
	await page.settle();
	assert.equal(glyphs(page)[0].textContent, 'Α');
	assert.equal(glyphs(page).length, 0x03c9 - 0x0391 + 1);
	assert.equal(page.get('#le-palette-block').value, 'greek');
	assert.equal(page.get('.le-palette').open, true);
	const names = Array.from(page.get('#le-palette-block').options, (o) => o.textContent);
	assert.deepEqual(names, [
		'Latin-1',
		'Extended Latin',
		'Combining accents',
		'Greek',
		'Punctuation',
		'Currencies',
		'Arrows',
		'Mathematics'
	]);
});

test('every block starts and ends on its own characters', async () => {
	const page = await inspected();
	const bounds = {
		latin1: ['U+00A1', 'U+00FF'],
		latin_extended_a: ['U+0100', 'U+017F'],
		combining: ['U+0300', 'U+036F'],
		greek: ['U+0391', 'U+03C9'],
		punctuation: ['U+2010', 'U+205E'],
		currency: ['U+20A0', 'U+20C0'],
		arrows: ['U+2190', 'U+21FF'],
		math: ['U+2200', 'U+22FF']
	};
	for (const [block, expected] of Object.entries(bounds)) {
		page.choose('#le-palette-block', block);
		await page.settle();
		const shown = glyphs(page);
		assert.deepEqual([shown[0].title, shown[shown.length - 1].title], expected, block);
	}
});

test('a clicked glyph is added to the text of the key, which keeps the focus', async () => {
	const page = await inspected();
	page.click(glyphs(page)[0]);
	assert.equal(page.get('#le-text').value, 'a¡');
	assert.equal(page.active, page.get('#le-text'));
});

test('a dragged glyph carries its character', async () => {
	const page = await inspected();
	const carried = [];
	page.fire(glyphs(page)[1], 'dragstart', {
		dataTransfer: { setData: (type, value) => carried.push([type, value]) }
	});
	assert.deepEqual(carried, [[DRAG_TYPE, '¢']]);
});

// ================================
// ======= 2/ Code points =========
// ================================

test('a code point typed by hand is added, with or without U+', async () => {
	const page = await inspected();
	assert.equal(insert(page, 'U+00E9'), 'é');
	assert.equal(insert(page, 'u+e9'), 'é');
	assert.equal(insert(page, '41'), 'A');
	for (const [value, point] of [
		['0', 0],
		['D7FF', 0xd7ff],
		['E000', 0xe000],
		['10FFFF', 0x10ffff]
	])
		assert.equal(insert(page, value), String.fromCodePoint(point), value);
	assert.equal(page.message(), null);
	insert(page, 'U+00E9');
	page.click(insertButton(page));
	assert.equal(page.get('#le-text').value, 'éé');
});

test('what is not a code point is refused and adds nothing', async () => {
	const page = await inspected();
	for (const value of ['', 'zz', '110000', 'D800', 'DFFF', '-1', 'xU+41']) {
		insert(page, value);
		// The refusal redraws the key editor: the field stays as emptied, nothing added.
		assert.equal(page.get('#le-text').value, '', value);
		const text = value ? `${INVALID} (${value})` : INVALID;
		assert.deepEqual(page.message(), { kind: 'error', text }, value);
	}
});

// ============================
// ======= 3/ Locate ==========
// ============================

function located(page, value) {
	page.type('#le-locate', value);
	page.click('#le-locate-run');
	return page.$$('#le-locate-results li').map((item) => item.textContent);
}

test('Locate names every layer and key that types the character', async () => {
	const page = await inspected();
	const every = ['base · a', 'shift_caps_lock · a', 'control · a'];
	assert.deepEqual(located(page, 'a'), every);
	assert.deepEqual(located(page, '  a  '), every);
	assert.deepEqual(located(page, 'U+0061'), every);
	assert.deepEqual(located(page, 'U+000061'), every);
	assert.deepEqual(located(page, '☃'), ['This character is typed by no key.']);
	const input = page.get('#le-locate');
	assert.equal(input.getAttribute('placeholder'), 'é or U+00E9');
	assert.equal(input.getAttribute('aria-label'), 'é or U+00E9');
	assert.equal(input.getAttribute('size'), '8');
	assert.equal(page.text('#le-locate-run'), 'Locate');
	assert.equal(page.get('.le-locate').getAttribute('aria-label'), 'Locate');
});

test('Locate refuses an empty search and a code point that is none', async () => {
	const page = await inspected();
	for (const value of ['', '   ', 'U+110000', 'U+D800', 'U+DFFF']) {
		assert.deepEqual(located(page, value), [], value);
		const raw = value.trim();
		const text = raw ? `${INVALID} (${raw})` : INVALID;
		assert.deepEqual(page.message(), { kind: 'error', text }, value);
	}
});

test('Locate takes the code points around the surrogates and the last one', async () => {
	const page = await inspected();
	for (const value of ['U+D7FF', 'U+E000', 'U+10FFFF'])
		assert.deepEqual(located(page, value), ['This character is typed by no key.'], value);
	assert.equal(page.message(), null);
});

test('a text that only starts or ends like a code point is searched as it is', async () => {
	const page = await inspected();
	assert.deepEqual(located(page, 'xU+0061'), ['This character is typed by no key.']);
	assert.deepEqual(located(page, 'U+0061x'), ['This character is typed by no key.']);
});
