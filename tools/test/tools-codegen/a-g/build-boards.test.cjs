// tools/test/tools-codegen/a-g/build-boards.test.cjs

/**
 * ==============================================================================
 * MODULE: Boards Of Big Keys Tests
 * DESCRIPTION:
 * build-boards.cjs gives back the committed boards and their figures once the
 * places of their letters are known, and writes them where the phones read them.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { board, committed, generator, placesIn, tool } = require('../helpers/touch-boards.cjs');

const { CHARACTERS } = tool('board-designs.cjs');
const { MM_PER_DP } = tool('thumb-model.cjs');
const { answers, build } = generator();
const figures = committed('boards', 'figures.json').boards;

/** Builds a board with the letters of its committed file, and keeps what its search was asked. */
function rebuilt(id) {
	const asked = [];
	answers.arrange = (problem) => {
		asked.push(problem);
		return { places: placesIn(id, problem.slots) };
	};
	answers.alphabetical = (count, languages) => {
		asked.push({ count, languages });
		return board(id)
			.keys.filter(({ does }) => !does)
			.map(({ tap }) => tap);
	};
	return { ...build(id), asked };
}

for (const id of Object.keys(figures).filter((name) => figures[name].size))
	test(`${id} and its figures are those of its letters`, () => {
		const { file, figures: found } = rebuilt(id);
		// The order of the fields and of the slides is part of the file.
		assert.equal(JSON.stringify(file), JSON.stringify(board(id)));
		assert.deepEqual(found, figures[id]);
	});

test('the search is given every character and what is written in the languages of the board', () => {
	const [problem] = rebuilt('board-thumb-fr').asked;
	assert.deepEqual(problem.characters, CHARACTERS);
	const both = rebuilt('board-thumb').asked[0];
	const share = ({ trigrams }, text) => trigrams.find(([three]) => three === text)?.[1] ?? 0;
	assert.ok(share(problem, 'the') < share(both, 'the'));
	assert.equal(problem.spaces.length, 1);
});

test('the right half of a board for two thumbs ends at the edge of an open screen', () => {
	const [{ slots }] = rebuilt('board-thumbs').asked;
	const farthest = Math.max(...slots.map(({ x }) => x));
	// 700 dp of screen, and half a key of 84 dp from its middle to the edge.
	assert.ok(Math.abs(farthest - (700 - 42) * MM_PER_DP) < 1e-9);
});

test('a sign is seldom under fifteen in ten thousand, a letter never', () => {
	answers.arrange = ({ slots }) => ({
		places: new Map(CHARACTERS.map((character, i) => [character, slots[i + 5]]))
	});
	const { trigrams } = answers;
	answers.trigrams = () => [
		['aae', 0.9971],
		['aaé', 0.0015],
		['aaè', 0.0014]
	];
	try {
		const { keys } = build('board-thumb').file;
		const accents = keys.find(({ tap }) => tap === 'z');
		assert.deepEqual(accents.slides, { n: 'é', e: 'è', s: 'ê', w: 'à' });
		assert.deepEqual(accents.seldom, ['e', 's', 'w']);
		assert.equal(keys.find(({ tap }) => tap === 'a').seldom, undefined);
	} finally {
		answers.trigrams = trigrams;
	}
});

test('a guessing board shares its letters between its keys on the words of both languages', () => {
	const [{ count, languages }] = rebuilt('board-nine').asked;
	assert.equal(count, 9);
	const has = (words, text) => words.some(([word]) => word === text);
	assert.equal(languages.length, 2);
	assert.ok(has(languages[0], 'bonjour') && has(languages[1], 'morning'));
	assert.equal(rebuilt('board-twelve').asked[0].count, 12);
});

test('a key the search leaves empty is drawn without a letter', () => {
	answers.arrange = ({ slots }) => ({
		places: new Map(CHARACTERS.map((character, i) => [character, slots[i + 5]]))
	});
	const [first, second] = build('board-thumb').file.keys;
	assert.deepEqual(first, { x: 0, y: 0, w: 1, h: 1, slides: {}, numbers: { tap: '1', n: '°' } });
	assert.equal(second.tap, 'a');
	assert.deepEqual(second.slides, { n: 'b', e: 'c', s: 'd', w: 'e' });
});
