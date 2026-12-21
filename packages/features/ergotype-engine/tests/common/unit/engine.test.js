// packages/features/ergotype-engine/tests/common/unit/engine.test.js

/**
 * ==============================================================================
 * MODULE: Typing Trainer Engine Unit Tests
 * DESCRIPTION:
 * The engine on synthetic data, with Node only: the strict and insert
 * sessions, the statistics over an injected words-per-minute rule, the
 * drills' word sources, language mix and passages, and the entry's loader.
 * The real library, corpus and keyviz are replayed by the test-ergotype.cjs gate.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const engine = require('../../../src/common/index.js');

const { session, stats, drills, keys, board } = engine.load();
// The metrics canon's shape: words of five characters over minutes.
const WPM = {
	computeWpmFromEvents: (chars, ms) => (ms > 0 && chars > 0 ? chars / 5 / (ms / 60000) : 0)
};

test('the entry loads every script', () => {
	for (const part of [session, stats, drills, keys, board]) assert.equal(typeof part, 'object');
});

test('strict mode refuses a wrong key and keeps the expected one', () => {
	const run = session.create('ab');
	assert.equal(run.type('x', 0).accepted, false);
	const snap = run.snapshot();
	assert.equal(snap.done, 0);
	assert.equal(snap.expected, 'a');
	assert.equal(snap.errorsByChar.get('a'), 1);
	run.type('a', 10);
	assert.equal(run.type('b', 20).finished, true);
});

test('insert mode keeps a wrong key until it is erased', () => {
	const run = session.create('a', { mode: 'insert' });
	run.type('x', 0);
	assert.equal(run.snapshot().wrong, 'x');
	assert.equal(run.erase(500), true);
	assert.equal(run.snapshot().errors, 1, "the visitor's correction keeps the error");
	assert.equal(run.type('a', 600).finished, true);
	assert.throws(() => session.create('a').erase(), /Backspace needs its time/);
});

/**
 * Types what a driver sends into the field: characters, and « ⌫ » for a
 * Backspace, each with its time.
 */
function feed(run, events) {
	for (const [what, at] of events) {
		if (what === '⌫') run.erase(at);
		else run.type(what, at);
	}
	return run.snapshot();
}

for (const mode of session.MODES)
	test(`${mode}: the repeat key's Backspace and letter give the text without an error`, () => {
		// In the plus layer: e, l, then ★ repeats the l; the driver erases the ★ and types l.
		const snap = feed(session.create('elle', { mode }), [
			['e', 0],
			['l', 150],
			['★', 300],
			['⌫', 303],
			['l', 304],
			['e', 450]
		]);
		assert.equal(snap.finished, true, 'the text is typed');
		assert.equal(snap.errors, 0, 'the hotstring is no error');
		assert.equal(snap.correct, 4);
		assert.equal(snap.errorsByChar.size, 0);
	});

for (const mode of session.MODES)
	test(`${mode}: a hotstring that erases its abbreviation and types the words is no error`, () => {
		// « pk » then Space: the driver erases « pk » and the Space, types the words.
		const snap = feed(session.create('parce que x', { mode }), [
			['p', 0],
			['k', 120],
			[' ', 260],
			['⌫', 270],
			['⌫', 271],
			['⌫', 272],
			...Array.from('parce que ', (char, index) => [char, 290 + index]),
			['x', 500]
		]);
		assert.equal(snap.finished, true);
		assert.equal(snap.errors, 0);
	});

test('a hotstring that keeps the right prefix and types the rest is no error', () => {
	// « c' » then the driver types « est » after it, no Backspace.
	const snap = feed(session.create("c'est"), [
		['c', 0],
		["'", 100],
		['e', 104],
		['s', 105],
		['t', 106]
	]);
	assert.equal(snap.finished, true);
	assert.equal(snap.errors, 0);
});

test("a visitor's late Backspace is no replacement: the error stays, the text is kept", () => {
	const run = session.create('ab');
	run.type('a', 0);
	run.type('x', 200);
	assert.equal(run.standing(2), true, 'the wrong key stands');
	assert.equal(run.erase(500), true, 'its hidden character is erased');
	assert.equal(run.erase(700), false, 'the correct text is never erased by the visitor');
	assert.equal(run.erase(710, { repeat: true }), false, 'nor by a held Backspace');
	const snap = run.snapshot();
	assert.equal(snap.errors, 1);
	assert.equal(snap.done, 1);
});

test('a replacement takes the wrong key back: it no longer stands', () => {
	const run = session.create('ll');
	run.type('l', 0);
	const wrong = run.type('★', 100);
	assert.equal(wrong.accepted, false);
	assert.equal(run.standing(wrong.serial), true);
	run.erase(102);
	assert.equal(run.standing(wrong.serial), false, 'erased by the driver');
	assert.equal(run.snapshot().errors, 0);
	assert.equal(run.type('l', 103).finished, true);
});

test('statistics use the injected words per minute', () => {
	const result = stats.measure(
		{
			startedAt: 0,
			endedAt: 60000,
			correct: 50,
			errors: 10,
			keystrokes: 60,
			errorsByChar: new Map()
		},
		0,
		WPM
	);
	assert.equal(result.wpm, 10);
	assert.equal(result.raw, 12);
	assert.throws(() => stats.measure(session.create('a').snapshot(), 0), /metrics words per minute/);
});

test('word drills draw from the N most frequent words and follow the mix', () => {
	const words = Array.from({ length: 200 }, (_, i) => [`w${i}`, 200 - i]);
	const text = drills.words({
		drill: 'words_100',
		languages: [{ id: 'aa', weight: 1, words }],
		typable: () => true,
		random: drills.seeded(3),
		count: 300
	});
	for (const word of text.split(' ')) assert.ok(Number(word.slice(1)) < 100, word);
	assert.throws(
		() =>
			drills.words({
				drill: 'words_100',
				languages: [{ id: 'aa', weight: 1, words }],
				typable: () => false,
				random: drills.seeded(1),
				count: 1
			}),
		(error) => error.code === 'no_typable_word'
	);
});

test('a passage keeps only typable sentences', () => {
	const out = drills.passage('Bon. Mauvais @. Bien !', {
		typable: (text) => !text.includes('@'),
		random: drills.seeded(2),
		length: 100
	});
	assert.ok(!out.includes('@'));
});

test('equivalences accept what the settings allow, and nothing else', () => {
	assert.deepEqual([...session.accepted('e', {})], ['e']);
	assert.ok(
		session.accepted('\u00a0', {}).includes(' '),
		'a space types a no-break space by default'
	);
	assert.ok(!session.accepted('\u00a0', { nbspAsSpace: false }).includes(' '));
	assert.ok(session.accepted('\u2019', {}).includes("'"), "' types ’ by default");
	assert.ok(session.accepted('É', { ignoreCase: true }).includes('é'));
	assert.ok(session.accepted('é', { ignoreAccents: true }).includes('e'));
	assert.ok(session.accepted('É', { ignoreCase: true, ignoreAccents: true }).includes('e'));
	assert.ok(!session.accepted('é', {}).includes('e'), 'accents count by default');
	assert.throws(() => session.accepted('a', { ignoreSpaces: true }), /no equivalence/);
	const run = session.create('É', { equivalences: { ignoreAccents: true, ignoreCase: true } });
	assert.equal(run.type('e', 0).finished, true, 'the session follows its equivalences');
});

test('a character is typable through its equivalents', () => {
	const index = new Map([[' ', [{ code: 'Space', level: 'base' }]]]);
	assert.equal(keys.typableBy(index)('\u00a0'), false);
	assert.equal(
		keys.typableBy(index, undefined, (char) => session.accepted(char, {}))('\u00a0'),
		true
	);
});

test('the board lights the key just pressed and keeps the next one', () => {
	const ids = new Set(['KeyD', 'KeyF', 'ShiftLeft']);
	const marks = board.marks({ code: 'KeyD', level: 'base' }, ids, { code: 'KeyF', right: false });
	assert.deepEqual([...marks.KeyF.classes], [board.HIT_CLASSES.wrong]);
	assert.deepEqual([...marks.KeyD.classes], [board.NEXT_CLASS]);
	const same = board.marks({ code: 'KeyD', level: 'base' }, ids, { code: 'KeyD', right: true });
	assert.deepEqual([...same.KeyD.classes], [board.HIT_CLASSES.right, board.NEXT_CLASS]);
});

test('the board shows keycaps, the AltGr layer of an AltGr key and a waiting dead key', () => {
	const ids = new Set(['KeyD', 'ShiftLeft', 'ShiftRight', 'AltRight', 'Space']);
	const keycaps = board.drawing({
		stroke: { code: 'KeyD', level: 'shift' },
		pending: null,
		name: 'Sample layout',
		ids
	});
	assert.deepEqual([...keycaps.slots], ['base', 'shift']);
	assert.equal(keycaps.keycap, true);
	assert.equal(keycaps.single, undefined);
	assert.equal(keycaps.deadKey, null);
	assert.equal(keycaps.keys.Space.caption, 'Sample layout', 'the space bar names the layout');
	assert.deepEqual([...keycaps.keys.KeyD.classes], [board.NEXT_CLASS]);
	for (const [level, layer] of [
		['altgr', 'option'],
		['shift_altgr', 'shift_option']
	]) {
		const alone = board.drawing({
			stroke: { code: 'KeyD', level },
			pending: 'circumflex',
			name: 'Sample layout',
			ids
		});
		assert.equal(alone.single, layer, `${level} shows its layer alone`);
		assert.equal(alone.slots, undefined);
		assert.equal(alone.keycap, false);
		assert.equal(alone.deadKey, 'circumflex', 'the waiting dead key shows its outputs');
	}
	const idle = board.drawing({ stroke: null, pending: null, name: 'Sample layout', ids });
	assert.deepEqual([...idle.slots], ['base', 'shift'], 'no stroke: the keycaps');
	assert.throws(() => board.drawing({ stroke: null, pending: null, name: '', ids }), /its name/);
});
