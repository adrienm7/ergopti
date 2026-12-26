// tools/test/mutation/tools/social-preview/data.test.js

/**
 * ==============================================================================
 * MODULE: Social Preview Data Mutation Suite
 * DESCRIPTION:
 * Pins the picture's words, colors and keys (by the digest of each export, the
 * product names set aside), its icons and the two text helpers.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import products from '../../../../lib/product/products.cjs';
import { digest, source } from './lib/fakes.js';

const content = source('content.cjs');
const icons = source('icons.cjs');
const { escape, rem } = source('markup.cjs');

test('every export of the content is what the picture was designed with', () => {
	const APP = products.name('app', 'display');
	const LAYOUT = products.name('layout', 'display');
	const made = Object.fromEntries(
		Object.entries(content).map(([name, value]) => [
			name,
			digest(JSON.stringify(value).replaceAll(APP, '{app}').replaceAll(LAYOUT, '{layout}'))
		])
	);
	assert.deepEqual(made, {
		BRAND: '972b9a52c7d1757e',
		TITLE: '1c959945155985e3',
		COLORS: '2f1f3ec8ef055f0d',
		GRADIENTS: '86ff23de1b9b0ab9',
		SPARKLES: '8f8f3fe3a05afa08',
		FINGERS: '6646ec14d68aebbf',
		BRIGHT_FINGERS: '09d14979b6724846',
		COLUMNS: 'd5cfcd7d7567de8b',
		OTHER_KEYS: '37e68a65beb8f067',
		OTHER_LIGHT: '9f8311b3b7572e8b',
		ROWS: 'dfa03b239c61e802',
		BOTTOM_ROW: '89f1608f769257a1',
		HOME: '13671a56e872c1f0',
		LETTER_SHARES: 'cb194854195eb108',
		CARDS: '2be272907113fbbc',
		FOOTER: '880f86c3243135a5'
	});
	assert.equal(content.BRAND, LAYOUT);
	assert.equal(content.CARDS[0].name, LAYOUT);
	assert.equal(content.CARDS[1].name, APP);
});

test('the icons are these drawings', () => {
	assert.equal(digest(JSON.stringify(icons)), '10e33850394f3e80');
});

test('escape handles the four specials everywhere', () => {
	assert.equal(escape('&&<<>>""\'a'), "&amp;&amp;&lt;&lt;&gt;&gt;&quot;&quot;'a");
	assert.equal(escape(12), '12');
});

test('rem is a sixteenth, without float noise', () => {
	assert.equal(rem(16), '1rem');
	assert.equal(rem(8), '0.5rem');
	assert.equal(rem(1), '0.0625rem');
	assert.equal(rem(0.1 + 0.2), '0.01875rem');
	assert.equal(rem(1 / 3), '0.02083rem');
});
