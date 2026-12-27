// packages/features/touch-keyboard/tests/common/unit/emoji.test.js

/**
 * ==============================================================================
 * MODULE: Emoji List And Search Tests
 * DESCRIPTION:
 * What a program that installs @ergopti/touch-keyboard gets: every emoji with
 * its group and its skin tones, and the one it looks for first.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { LANGUAGES, listEmoji, searchEmoji } = require('../../../src/node/index.js');

const first = (text) => searchEmoji(text, 1)[0]?.emoji;

test('every emoji has a group, a title and names, once', () => {
	const all = listEmoji();
	assert.ok(all.length > 1900);
	assert.equal(new Set(all.map(({ emoji }) => emoji)).size, all.length);
	for (const { emoji, group, title, names } of all)
		assert.ok(group && title && names.length > 0 && names.length <= LANGUAGES.length, emoji);
	// The keycap « # » starts like the title of a group and is an emoji.
	assert.ok(all.some(({ emoji }) => emoji === '#️⃣'));
});

test('skin tones are given apart', () => {
	const wave = listEmoji().find(({ emoji }) => emoji === '👋');
	assert.equal(wave?.tones.length, 5);
	assert.deepEqual(listEmoji().find(({ emoji }) => emoji === '🐶')?.tones, []);
});

test('an emoji is found by its name in each language, accents and capitals aside', () => {
	for (const name of ['Cœur rouge', 'red heart', 'ROTES HERZ', 'corazón rojo', 'cuore rosso'])
		assert.equal(first(name), '❤️', name);
	assert.equal(first('Hundegesicht'), '🐶');
});

test('every word must match, and nothing matches nothing', () => {
	assert.ok(searchEmoji('drapeau france').some(({ emoji }) => emoji === '🇫🇷'));
	assert.deepEqual(searchEmoji('drapeau xqztk'), []);
	assert.deepEqual(searchEmoji('  '), []);
	assert.equal(searchEmoji('a', 3).length, 3);
});
