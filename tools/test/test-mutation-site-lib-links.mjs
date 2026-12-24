// tools/test/test-mutation-site-lib-links.mjs

/**
 * ==============================================================================
 * MODULE: Site Library — Framed Page Links
 * DESCRIPTION:
 * The addresses and messages the site hands to the framed Lab pages
 * (comparerLink, tryLink, frameTheme) and the shared picture of a link.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

import { LIB, ROOT, load, run, test } from './support/site-lib-loader.mjs';

const comparer = await load('js/comparerLink.js');
const tryLink = await load('js/tryLink.js');
const theme = await load('js/frameTheme.js');

test('the comparer reads exactly these parameters, frozen', () => {
	assert.deepEqual(comparer.COMPARER_LINK_PARAMS, [
		'corpus',
		'keyboard',
		'format',
		'layouts',
		'details',
		'versus',
		'tab',
		'px',
		'py',
		'text',
		'blend'
	]);
	assert.ok(Object.isFrozen(comparer.COMPARER_LINK_PARAMS));
});

test('the comparer frame takes its defaults, the visited link over them, commas kept', () => {
	const src = comparer.comparerSrc(
		'/c/index.html',
		{ lang: 'fr', corpus: 'fr' },
		'?corpus=en&layouts=a%2Cb%2Cc&nope=1&text='
	);
	assert.equal(src, '/c/index.html?lang=fr&corpus=en&layouts=a,b,c&text=');
	assert.equal(comparer.comparerSrc('p', { a: '1' }, ''), 'p?a=1');
});

test('each comparer parameter is handed on', () => {
	for (const name of comparer.COMPARER_LINK_PARAMS)
		assert.equal(comparer.comparerSrc('p', {}, `?${name}=v`), `p?${name}=v`);
});

test('the try frame is French, with the visited layout and a known anchor', () => {
	assert.equal(tryLink.TRY_LAYOUT_MESSAGE, 'ergopti-studio:try-layout');
	assert.equal(tryLink.TRY_DEFAULT_LAYOUT, 'ergopti');
	assert.deepEqual(tryLink.TRY_ANCHORS, ['input-text', 'keyboard_emulation']);
	assert.ok(Object.isFrozen(tryLink.TRY_ANCHORS));
	assert.equal(tryLink.trySrc('p', '', ''), 'p?lang=fr');
	assert.equal(tryLink.trySrc('p', '?layout=', ''), 'p?lang=fr');
	assert.equal(tryLink.trySrc('p', '?layout=bepo&x=1', ''), 'p?lang=fr&layout=bepo');
	assert.equal(tryLink.trySrc('p', '', '#input-text'), 'p?lang=fr#input-text');
	assert.equal(tryLink.trySrc('p', '', 'keyboard_emulation'), 'p?lang=fr#keyboard_emulation');
	assert.equal(tryLink.trySrc('p', '', '#other'), 'p?lang=fr');
	// Only a leading « # » is the anchor's mark.
	assert.equal(tryLink.trySrc('p', '', 'input-#text'), 'p?lang=fr');
});

test('a saved theme is kept only when it is a choice', () => {
	assert.equal(theme.THEME_MESSAGE, 'ergopti-theme');
	assert.equal(theme.THEME_STORAGE_KEY, 'ergopti.studio.theme');
	assert.deepEqual(theme.THEME_CHOICES, ['system', 'light', 'dark']);
	assert.ok(Object.isFrozen(theme.THEME_CHOICES));
	for (const choice of theme.THEME_CHOICES) assert.equal(theme.readThemeChoice(choice), choice);
	for (const saved of [null, '', 'blue']) assert.equal(theme.readThemeChoice(saved), 'system');
});

test('the theme is posted to a loaded frame of the same origin', () => {
	globalThis.location = { origin: 'https://ergopti.example' };
	const sent = [];
	const frame = { contentWindow: { postMessage: (...args) => sent.push(args) } };
	theme.sendTheme(frame, 'dark');
	assert.deepEqual(sent, [[{ type: 'ergopti-theme', theme: 'dark' }, 'https://ergopti.example']]);
	theme.sendTheme({ contentWindow: null }, 'light');
	assert.equal(sent.length, 1);
	assert.throws(() => theme.sendTheme(frame, 'blue'), {
		message: 'frame theme: unknown theme blue'
	});
	assert.equal(sent.length, 1);
});

test('the shared picture is share-image.json with the products named', async () => {
	const { shareImage } = await load('js/shareImage.js');
	const picture = JSON.parse(fs.readFileSync(path.join(LIB, 'share-image.json'), 'utf8'));
	const products = JSON.parse(fs.readFileSync(path.join(ROOT, 'manifest/products.json'), 'utf8'));
	const { fillProducts, productNames } = await load('i18n/core.js');
	const alt = fillProducts(picture.alt, productNames(products));
	assert.deepEqual(shareImage, { ...picture, alt });
	assert.doesNotMatch(shareImage.alt, /\{@/);
	assert.ok(Object.isFrozen(shareImage));
});

await run('test-mutation-site-lib-links');
