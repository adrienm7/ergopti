// packages/features/touch-keyboard/tests/common/unit/boards.test.js

/**
 * ==============================================================================
 * MODULE: Boards Of Big Keys
 * DESCRIPTION:
 * Holds the boards the phones draw: every letter has a place, no two keys overlap,
 * and the figures the documentation shows are those of the files, counted again by
 * the model. The search itself is only run by build-boards.cjs.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');

const { createRequire } = require('node:module');
const repoPaths = createRequire(path.join(process.cwd(), 'package.json'))('#paths');

const TOOLS = repoPaths.abs('tools.codegen', 'touch-keyboard');
const {
	BOARDS,
	FIGURES,
	chordsFile,
	loopsFile,
	FOLDER,
	placesOf,
	slidesOf,
	speeds,
	texts
} = require(path.join(TOOLS, 'build-boards.cjs'));
const { CHARACTERS, LOOPS } = require(path.join(TOOLS, 'board-designs.cjs'));
const loops = require(path.join(TOOLS, 'loops.cjs'));
const { trigrams } = require(path.join(TOOLS, 'language-counts.cjs'));
const { slotsOf } = require(path.join(TOOLS, 'board-slots.cjs'));
const model = require(path.join(TOOLS, 'thumb-model.cjs'));
const nine = require(path.join(TOOLS, 'nine-keys.cjs'));
const errors = require(path.join(TOOLS, 'slide-errors.cjs'));

const read = (name) => JSON.parse(fs.readFileSync(path.join(FOLDER, name), 'utf8'));
const figures = read(FIGURES);
const ALPHABET = [...'abcdefghijklmnopqrstuvwxyz'];

test('every board has its file, and no file is without a board', () => {
	const files = fs.readdirSync(FOLDER).filter((name) => name !== FIGURES);
	assert.deepEqual(
		files.sort(),
		Object.keys(BOARDS)
			.map((id) => `${id}.json`)
			.sort()
	);
	assert.deepEqual(Object.keys(figures.boards), Object.keys(BOARDS));
});

/** The boards whose keys write: the signals of the others are made letters of by the application. */
const WRITING = Object.keys(BOARDS).filter((id) => !BOARDS[id].design.way);

for (const id of WRITING) {
	const board = read(`${id}.json`);
	const writing = board.keys.filter(({ does }) => !does);

	test(`${id}: each letter is written by one gesture`, () => {
		const all = writing.flatMap(({ tap, slides }) => [tap, ...Object.values(slides)]);
		// The words tell the letters of a guessing board: each is in one group.
		const single = board.guess ? [...writing.map(({ tap }) => tap).join('')] : all;
		for (const letter of ALPHABET)
			assert.equal(single.filter((text) => text === letter).length, 1, letter);
		if (!board.guess) assert.equal(new Set(single).size, single.length, 'a character twice');
	});

	test(`${id}: digits and the keys every keyboard needs`, () => {
		const layer = writing.flatMap(({ numbers }) => Object.values(numbers));
		for (const digit of '0123456789') assert.ok(layer.includes(digit), `${digit} is missing`);
		for (const key of ['back', 'shift', 'alt', 'star', 'space', 'enter'])
			assert.ok(
				board.keys.some(({ does }) => does === key),
				key
			);
	});

	test(`${id}: no key is over another nor beyond the board`, () => {
		const flat = board.keys.filter(({ shape }) => !shape);
		for (const key of board.keys) {
			assert.ok(key.x >= 0 && key.x + key.w <= board.columns + 1e-9);
			assert.ok(key.y >= 0 && key.y + key.h <= board.rows + 1e-9);
		}
		for (const [i, a] of flat.entries())
			for (const b of flat.slice(i + 1))
				assert.ok(
					a.x + a.w <= b.x + 1e-9 ||
						b.x + b.w <= a.x + 1e-9 ||
						a.y + a.h <= b.y + 1e-9 ||
						b.y + b.h <= a.y + 1e-9,
					`${JSON.stringify(a)} over ${JSON.stringify(b)}`
				);
	});

	if (!board.guess)
		test(`${id}: its figures are those of its letters`, () => {
			const { design, screen } = BOARDS[id];
			const { slots, spaces } = slotsOf(design, screen ?? 390);
			const keys = new Map(
				board.keys.flatMap(({ does, tap, slides }, i) => (does ? [] : [[i, { tap, ...slides }]]))
			);
			const places = placesOf(keys, slots);
			const { speed, slid, missed } = figures.boards[id];
			for (const character of CHARACTERS) assert.ok(places.get(character), character);
			assert.deepEqual(
				speeds((c) => places.get(c), spaces),
				speed
			);
			assert.deepEqual(slidesOf(keys, texts(BOARDS[id].languages)), { slid, missed });
		});
}

test('a slide has a wide angle, and the frequent letters have none beside them', () => {
	for (const [id, { pairs }] of Object.entries(BOARDS)) {
		const { keys, guess, way } = read(`${id}.json`);
		if (guess || way) continue;
		for (const { does, tap, slides } of keys) {
			if (does) continue;
			for (const side of Object.keys(slides)) assert.ok('nesw'.includes(side), `${id}: ${side}`);
			assert.ok(Object.keys(slides).length <= 3, `${id}: « ${tap} » is crowded`);
			// Ergopti keeps its own order, two letters on each key.
			if (!pairs && 'esaitnr'.includes(tap)) assert.deepEqual(slides, {}, `${id}: « ${tap} »`);
		}
		if (!pairs) assert.ok(figures.boards[id].missed < 0.25, `${id}: too many mistakes of angle`);
	}
});

test('the mistakes of angle are those of the study it names', () => {
	const every = 0b11111111;
	const four = 0b01010101;
	assert.ok(Math.abs((1 - errors.chance(every, 0)) ** 2 - (0.904 + 0.935) / 2) < 1e-4);
	assert.ok(Math.abs((1 - errors.chance(four, 0)) ** 2 - (0.983 + 0.995) / 2) < 1e-3);
	assert.equal(errors.mistakes(1, [0, 0, 0, 0, 0, 0, 0, 0], 0), 0, 'a touch alone cannot slip');
});

test('one thumb writes faster on big keys than on the keyboards of today', () => {
	for (const today of Object.values(figures.today))
		assert.ok(figures.boards['board-thumb-fr'].speed.fr > today.one.fr);
});

test('the model is that of the studies it names', () => {
	const time = (distance, width) => model.INTERCEPT + model.SLOPE * Math.log2(distance / width + 1);
	assert.equal(Math.round(time(19.6, 3.6)), 271);
	assert.equal(Math.round(time(40, 3.8)), 337);
	assert.equal(Math.min(...model.EFFORT), model.EFFORT[model.DIRECTIONS.indexOf('sw')]);
});

test('words are told apart by their keys', () => {
	const words = nine.spellings([
		['bon', 3],
		['con', 1],
		['été', 2]
	]);
	const found = (among) => nine.found(['abc', 'mno', 'et'], words, among).toFixed(4);
	assert.equal(found(1), (5 / 6).toFixed(4));
	assert.equal(found(2), '1.0000');
});

test('the Morse code has every letter and digit, each code once and none lost', () => {
	const { signs, more } = JSON.parse(
		fs.readFileSync(path.join(FOLDER, '..', 'morse.json'), 'utf8')
	);
	const all = [...signs, ...more];
	assert.equal(new Set(all.map(({ code }) => code)).size, all.length);
	for (const character of [...ALPHABET, ...'0123456789éàçè'])
		assert.ok(
			all.some(({ text }) => text === character),
			character
		);
	for (const { code } of all) assert.match(code, /^[.-]{1,6}$/);
	const of = Object.fromEntries(all.map(({ text, code }) => [text, code]));
	assert.deepEqual([of.s, of.o, of.q, of['@']], ['...', '---', '--.-', '.--.-.']);
});

test('a board of signals has them, and the keys that end a word', () => {
	for (const id of Object.keys(BOARDS).filter((name) => !WRITING.includes(name))) {
		const { keys } = read(`${id}.json`);
		assert.ok(keys.some(({ signal, tap }) => signal || tap));
		for (const key of ['back', 'shift', 'star', 'space', 'enter'])
			assert.ok(
				keys.some(({ does }) => does === key),
				`${id}: ${key}`
			);
	}
});

test('with one button, the frequent keys wait the least', () => {
	const { keys } = read('board-scan.json');
	const steps = (text) => {
		const { x, y } = keys.find(({ tap, does }) => (tap ?? does) === text);
		return x + y;
	};
	assert.equal(steps('space'), 0);
	assert.ok(steps('e') < steps('l') && steps('l') < steps('k'));
	for (const character of CHARACTERS) assert.ok(steps(character) >= 1, character);
	const digits = keys.flatMap(({ numbers }) => (numbers?.tap ? [numbers.tap] : []));
	for (const digit of '0123456789') assert.ok(digits.includes(digit), digit);
});

test('each chord writes one character, and each hand can make it', () => {
	const { signs } = JSON.parse(fs.readFileSync(path.join(FOLDER, '..', 'chords.json'), 'utf8'));
	assert.deepEqual(chordsFile().signs, signs, 'the file is that of its rules');
	assert.equal(new Set(signs.map(({ fingers }) => fingers)).size, signs.length);
	assert.deepEqual(signs.map(({ text }) => text).sort(), [...CHARACTERS].sort());
	for (const { fingers } of signs) assert.match(fingers, /^(?:[1-8]{1,2}|123|234|567|678)$/);
	assert.equal(signs.find(({ text }) => text === 'e').fingers.length, 1);
});

test('each loop writes one character, and the frequent letters go straight out and back', () => {
	const file = JSON.parse(fs.readFileSync(path.join(FOLDER, '..', 'loops.json'), 'utf8'));
	const { _comment, ...rules } = loopsFile();
	for (const [key, value] of Object.entries(rules)) assert.deepEqual(file[key], value, key);
	const all = loops.loopsOf(file.sides, file.most);
	assert.deepEqual([...file.letters].sort(), [...CHARACTERS, ...LOOPS.more].sort());
	assert.equal(new Set(file.signs).size, all.length, 'a sign twice, or a loop without one');
	const turnOf = (list, text) => Math.abs(all[list.indexOf(text)].turn);
	for (const letter of 'aeinst') assert.equal(turnOf(file.letters, letter), 0, letter);
	for (const digit of '0123456789') assert.ok(turnOf(file.signs, digit) <= 1, digit);
});

test('six sides cost less than four, and make fewer mistakes than seven or eight', () => {
	const characters = [...CHARACTERS, ...LOOPS.more];
	const texts = trigrams(['fr', 'en'], new Set([...characters, ' ']));
	const [four, , six, seven, eight] = loops.compare(texts, characters);
	assert.equal(six.sides, loops.SIDES);
	assert.ok(six.cost < four.cost && six.cost < eight.cost);
	assert.ok(six.cost < 1.01 * seven.cost && 3 * six.missed < seven.missed);
});

test('the braille cells are those of the French code, each once', () => {
	const { letters, digits, pairs } = JSON.parse(
		fs.readFileSync(path.join(FOLDER, '..', 'braille.json'), 'utf8')
	);
	for (const list of [letters, digits, pairs]) {
		assert.equal(new Set(list.map(({ dots }) => dots)).size, list.length);
		for (const { dots } of list) assert.match(dots, /^1?2?3?4?5?6?(?: 1?2?3?4?5?6?)?$/);
	}
	const of = Object.fromEntries(letters.map(({ text, dots }) => [text, dots]));
	for (const letter of ALPHABET) assert.ok(of[letter], letter);
	// A primer: the second line of ten letters adds the dot 3 to the first one.
	for (const [i, letter] of [...'abcdefghij'].entries())
		assert.equal(of['klmnopqrst'[i]], [...of[letter], '3'].sort().join(''));
	assert.equal(
		new Set([...'123456789', '0'].map((d) => digits.find(({ text }) => text === d).dots)).size,
		10
	);
});
