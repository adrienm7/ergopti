// tools/test/outside_lots/pages/emoji_entry.test.cjs

/**
 * ==============================================================================
 * MODULE: What The Installed Entry Of The Emojis Answers
 * DESCRIPTION:
 * The entry of the touch keyboard that reads the emojis and finds one by a word,
 * over a short list of its own: each expectation holds whatever Unicode adds.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { withFiles } = require('../support/package_files.cjs');

const EMOJI = 'catalog/common/emoji';
const USUAL = `${EMOJI}.json`;

const LIST = `versions
# People
😀\tgrin
👍\tthumb\t👍🏻 👍🏿
# Animals
🐱\tcat
🐈\tcat two
🐶\tdog
`;

const NAMES = `sourire;grand sourire|joie rire
pouce|oeil bien
chat;tete de chat|felin
grand chat|animal
chaton|chien animaux
`;

const emoji = (files, act) =>
	withFiles(
		'features/touch-keyboard',
		'node/index.js',
		{
			[`${EMOJI}/list.txt`]: LIST,
			[`${EMOJI}/words.txt`]: NAMES,
			[USUAL]: { usual: '' },
			...files
		},
		act
	);

test('the emojis keep their group, their tones and their names', () =>
	emoji({}, ({ listEmoji, LANGUAGES }, reads) => {
		assert.deepEqual([...LANGUAGES], ['fr', 'en', 'de', 'es', 'it', 'pt', 'nl']);
		const list = listEmoji();
		assert.deepEqual(list.slice(0, 3), [
			{
				emoji: '😀',
				group: 'People',
				title: 'grin',
				tones: [],
				names: ['sourire', 'grand sourire']
			},
			{ emoji: '👍', group: 'People', title: 'thumb', tones: ['👍🏻', '👍🏿'], names: ['pouce'] },
			{ emoji: '🐱', group: 'Animals', title: 'cat', tones: [], names: ['chat', 'tete de chat'] }
		]);
		listEmoji();
		assert.equal(reads.length, 3, 'they are read once');
	}));

test('an emoji is found by its whole words, then by their starts', () =>
	emoji({}, ({ searchEmoji }) => {
		const found = (...given) => searchEmoji(...given).map((one) => one.emoji);
		assert.deepEqual(found(' CHAT '), ['🐱', '🐈', '🐶']);
		assert.deepEqual(found('grand'), ['😀', '🐈']);
		assert.deepEqual(found('grand sourire'), ['😀']);
		assert.deepEqual(found('chat animal'), ['🐈']);
		assert.deepEqual(found('rire'), ['😀']);
		assert.deepEqual(found('ani'), ['🐈', '🐶']);
		assert.deepEqual(found('chien  an'), ['🐶']);
		assert.deepEqual([found(''), found(' ! '), found('none')], [[], [], []]);
		assert.deepEqual(found('chat', 1), ['🐱']);
		assert.deepEqual(found('pou'), ['👍']);
	}));

test('twenty emojis are found at most, and a missing word is told', () => {
	const many = Array.from({ length: 25 }, (_, index) => index);
	emoji(
		{
			[`${EMOJI}/list.txt`]: `v\n${many.map((index) => `e${index}\tt`).join('\n')}\n`,
			[`${EMOJI}/words.txt`]: `${many.map(() => 'same|').join('\n')}\n`
		},
		({ searchEmoji, listEmoji }) => {
			assert.equal(searchEmoji('same').length, 20);
			assert.equal(searchEmoji('same', 100).length, 25);
			assert.deepEqual([listEmoji()[0].group, searchEmoji('same')[0].emoji], ['', 'e0']);
		}
	);
	for (const [words, count] of [
		[`${NAMES}more|\n`, 6],
		[NAMES.split('\n').slice(1).join('\n'), 4]
	])
		emoji({ [`${EMOJI}/words.txt`]: words }, ({ listEmoji }) =>
			assert.throws(() => listEmoji(), {
				message: `emoji catalogue: ${count} lines of words for 5 emojis`
			})
		);
});

test('a letter of another script is folded the way it is typed', () =>
	emoji(
		{ [`${EMOJI}/words.txt`]: NAMES.replace('pouce', 'oeil strasse aether') },
		({ searchEmoji }) => {
			const found = (text) => searchEmoji(text).map((one) => one.emoji);
			for (const typed of ['Œil', 'Straße', 'Æther']) assert.deepEqual(found(typed), ['👍'], typed);
			assert.equal(found('chÂt')[0], '🐱');
		}
	));

test('the better an emoji answers, the sooner it comes, wherever the list has it', () => {
	const found = (names, text, usual = '') => {
		const list = names.map((_, index) => `e${index}\tt`).join('\n');
		let answer;
		emoji(
			{
				[`${EMOJI}/list.txt`]: `v\n${list}\n`,
				[`${EMOJI}/words.txt`]: `${names.join('\n')}\n`,
				[USUAL]: { usual }
			},
			({ searchEmoji }) => (answer = searchEmoji(text).map((one) => one.emoji))
		);
		return answer;
	};
	// Whole words come before starts, and in each the shortest name before a keyword.
	assert.deepEqual(found(['a|chaton', 'b|chat', 'chaton|', 'grand chat|', 'chat|'], 'chat'), [
		'e4',
		'e3',
		'e1',
		'e2',
		'e0'
	]);
	// A name counts only when it holds every word typed.
	assert.deepEqual(found(['petit grand chat|', 'grand chat|'], 'grand chat'), ['e1', 'e0']);
	assert.deepEqual(found(['chat;grand|', 'grand chat|'], 'chat grand'), ['e1', 'e0']);
	// The usual emojis pass the shortest names, in their own order, and never a whole word.
	assert.deepEqual(found(['chat|', 'chat|', 'gros chat|'], 'chat', 'e2 e1'), ['e2', 'e1', 'e0']);
	assert.deepEqual(found(['chaton|', 'chat|'], 'chat', 'e0'), ['e1', 'e0']);
	assert.deepEqual(found(['chat|', 'chien|'], 'mutated'), []);
});
