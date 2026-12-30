// tools/test/mutation/tools/social-preview/languages.test.js

/**
 * ==============================================================================
 * MODULE: Social Preview Languages Tests
 * DESCRIPTION:
 * Runs languages.cjs of the social preview: English is the content itself, another
 * language says every text its own way, and a text without words is refused.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { source } from './lib/fakes.js';

const content = source('content.cjs');
const { DEFAULT_LANGUAGE, LANGUAGES, contentIn } = source('languages.cjs');

test('English is the content, and the default', () => {
	assert.equal(DEFAULT_LANGUAGE, 'en');
	assert.deepEqual(LANGUAGES, ['en', 'fr']);
	const { TITLE, SPARKLES, CARDS, FOOTER } = content;
	assert.deepEqual(contentIn(), { TITLE, SPARKLES, CARDS, FOOTER, style: '' });
});

test('French changes words only: same cards, icons, names and systems', () => {
	const { TITLE, SPARKLES, CARDS, FOOTER } = contentIn('fr');
	assert.deepEqual(TITLE, { start: 'Écrire comme par ', magic: 'magie', end: '.' });
	SPARKLES.forEach(([left, ...rest], index) => {
		const [before, ...same] = content.SPARKLES[index];
		assert.equal(left - before, 120);
		assert.deepEqual(rest, same);
	});
	assert.deepEqual(FOOTER.systems, content.FOOTER.systems);
	assert.equal(FOOTER.address, content.FOOTER.address);
	assert.equal(FOOTER.promise, 'Gratuit, libre, sans télémétrie');
	CARDS.forEach((card, index) => {
		const english = content.CARDS[index];
		assert.deepEqual(Object.keys(card), Object.keys(english));
		assert.deepEqual([card.name, card.icon], [english.name, english.icon]);
		assert.notEqual(card.promise, english.promise);
		const icons = ({ groups }) => groups.map(({ features }) => features.map(([icon]) => icon));
		assert.deepEqual(icons(card), icons(english));
	});
});

test('an unknown language and a text without words are refused', (t) => {
	assert.throws(() => contentIn('xx'), { message: 'social preview: no words in « xx »' });
	const [card] = content.CARDS;
	const { promise } = card;
	t.after(() => (card.promise = promise));
	card.promise = 'A new promise';
	assert.throws(() => contentIn('fr'), {
		message: 'social preview: « A new promise » has no words in « fr »'
	});
});
