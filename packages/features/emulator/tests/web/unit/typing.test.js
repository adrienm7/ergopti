// packages/features/emulator/tests/web/unit/typing.test.js

/**
 * ==============================================================================
 * MODULE: Emulator Typing Tests
 * DESCRIPTION:
 * What one key does to the text, part by part: the operations a page applies,
 * the buffer the next key reads, what the recorder measures, and what the
 * undos and the typography rules are told. The order between the parts is the
 * drivers': hotstrings, then the repeat key, then typography, then the
 * character.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { keyboard, matcher, recorder, types, typist, typography, undo } from './parts.js';

const insert = (text) => ({ op: 'insert', text });
const erase = (count) => ({ op: 'delete', count });
const pass = (code) => ({ op: 'pass', code });

// ============================
// ======= 1/ Characters ======
// ============================

test('a character is inserted, kept in the buffer and measured with its key', () => {
	const seen = recorder();
	const k = keyboard({ recorder: seen });
	assert.deepEqual(k.type('ab'), [insert('a'), insert('b')]);
	assert.equal(k.emulator.buffer, 'ab');
	assert.deepEqual(seen.events, [
		{ kind: 'char', at: 100, code: 'KeyA', text: 'a' },
		{ kind: 'char', at: 110, code: 'KeyB', text: 'b' }
	]);
});

test('a key that types several characters types them one by one', () => {
	const k = keyboard({ typist: typist({ KeyA: types('œ𝕏') }) });
	assert.deepEqual(k.press('KeyA'), [insert('œ'), insert('𝕏')]);
});

test('a pending dead key is measured but types nothing', () => {
	const seen = recorder();
	const rules = typography();
	const k = keyboard({
		typist: typist({ BracketLeft: types('') }),
		recorder: seen,
		typography: rules
	});
	k.type('a');
	assert.deepEqual(k.press('BracketLeft'), []);
	assert.equal(k.emulator.buffer, 'a');
	assert.deepEqual(seen.events[1], { kind: 'char', at: 110, code: 'BracketLeft', text: '' });
	assert.equal(rules.engine.asked.length, 1, 'no rule reads a key that typed nothing');
});

// ============================
// ======= 2/ CapsWord ========
// ============================

/** A CapsWord session that capitalises until a space, which ends it. */
function capsWord(active = true) {
	return {
		active,
		asked: [],
		typeText(text, at) {
			this.asked.push([text, at]);
			const ended = text === ' ';
			if (ended) this.active = false;
			return { text: text.toUpperCase(), ended, reason: ended ? 'delimiter' : null };
		},
		pressKey(name, at) {
			this.asked.push([name, at]);
			const ended = name === 'enter';
			if (ended) this.active = false;
			return { ended, reason: ended ? 'key' : null };
		}
	};
}

test('CapsWord capitalises what is typed, and its end is told before the character', () => {
	const session = capsWord();
	const k = keyboard({ capsWord: session });
	assert.deepEqual(k.type('a b'), [
		insert('A'),
		{ op: 'caps_word', active: false, reason: 'delimiter' },
		insert(' '),
		insert('b')
	]);
	assert.deepEqual(session.asked, [
		['a', 100],
		[' ', 110]
	]);
});

test('CapsWord is not asked about a key that typed nothing', () => {
	const session = capsWord();
	keyboard({ capsWord: session, typist: typist({ KeyA: types('') }) }).press('KeyA');
	assert.deepEqual(session.asked, []);
});

test('CapsWord hears the keys it knows, by its names, while it is active', () => {
	const session = capsWord();
	const k = keyboard({ capsWord: session });
	assert.deepEqual(k.press('ArrowLeft'), [pass('ArrowLeft')]);
	assert.deepEqual(k.press('ContextMenu'), [pass('ContextMenu')]);
	assert.deepEqual(k.press('Enter'), [
		{ op: 'caps_word', active: false, reason: 'key' },
		pass('Enter')
	]);
	k.press('ArrowLeft');
	assert.deepEqual(session.asked, [
		['left', 100],
		['enter', 120]
	]);
});

// ============================
// ======= 3/ Repeat key ======
// ============================

/** The repeat key on « j », doubling the last letter when there is one. */
function repeat() {
	return {
		magicKey: 'j',
		delimiterChars: [' '],
		asked: [],
		resolve(text, magicKey, options) {
			this.asked.push([text, magicKey, options]);
			const last = text.at(-2);
			return last ? { fires: true, replacement: last } : { fires: false, replacement: '?' };
		}
	};
}

test('the magic key types the letter its rule gives, else itself', () => {
	const rule = repeat();
	const resolve = rule.resolve.bind(rule);
	const seen = recorder();
	const k = keyboard({ repeat: { ...rule, resolve }, recorder: seen });
	assert.deepEqual(k.type('jaj'), [insert('j'), insert('a'), insert('a')]);
	assert.equal(k.emulator.buffer, 'jaa');
	assert.deepEqual(
		seen.events.map(({ kind, text }) => [kind, text]),
		[
			['char', 'j'],
			['char', 'a'],
			['repeat', 'a']
		]
	);
	assert.deepEqual(rule.asked, [
		['j', 'j', { delimiterChars: [' '] }],
		['jaj', 'j', { delimiterChars: [' '] }]
	]);
});

test('a repeat leaves the last expansion to take back and asks no typography', () => {
	const rule = repeat();
	const taken = undo();
	const rules = typography({ j: { erase: 'j', insert: 'J', undoable: false } });
	const k = keyboard({
		repeat: { ...rule, resolve: rule.resolve.bind(rule) },
		hotstrings: { matcher: matcher({}), undo: taken },
		typography: rules
	});
	k.type('a');
	assert.deepEqual([taken.cleared, rules.undo.cleared], [1, 1], 'a letter forgets it');
	assert.deepEqual(k.type('j'), [insert('a')]);
	assert.deepEqual([taken.cleared, rules.undo.cleared], [1, 1], 'a repeat does not');
});

test('a hotstring wins over the repeat key', () => {
	const rule = repeat();
	const k = keyboard({
		repeat: { ...rule, resolve: rule.resolve.bind(rule) },
		hotstrings: { matcher: matcher({ aj: { insert: 'été', deleteCount: 1, consumedKey: true } }) }
	});
	assert.deepEqual(k.type('aj'), [insert('a'), erase(1), insert('été')]);
});

// ============================
// ======= 4/ Hotstrings ======
// ============================

test('an expansion takes the trigger away and keeps the character that ended it', () => {
	const seen = recorder();
	const taken = undo();
	const rules = typography();
	const list = matcher({ 'teh ': { insert: 'the', deleteCount: 3, restore: 'teh ' } });
	const k = keyboard({
		hotstrings: { matcher: list, undo: taken },
		typography: rules,
		recorder: seen
	});
	assert.deepEqual(k.type('teh ').slice(3), [erase(3), insert('the ')]);
	assert.equal(k.emulator.buffer, 'the ');
	assert.deepEqual(list.asked, [
		['', 't'],
		['t', 'e'],
		['te', 'h'],
		['teh', ' ']
	]);
	assert.deepEqual(taken.recorded, [{ trigger: 'teh ', insert: 'the ', at: 130 }]);
	assert.equal(taken.cleared, 3, 'the expansion itself is not forgotten');
	assert.equal(rules.undo.cleared, 4, 'a correction before it is');
	assert.deepEqual(seen.events[3], {
		kind: 'hotstring',
		at: 130,
		code: null,
		text: 'the ',
		deletes: 3
	});
});

test('an expansion that takes the character leaves it out', () => {
	const k = keyboard({
		hotstrings: {
			matcher: matcher({ 'ab ': { insert: 'cd', deleteCount: 2, consumedKey: true } })
		}
	});
	assert.deepEqual(k.type('ab ').slice(2), [erase(2), insert('cd')]);
	assert.equal(k.emulator.buffer, 'cd');
});

test('an output is written by the page before it is typed', () => {
	const k = keyboard({
		hotstrings: {
			matcher: matcher({ 'd ': { insert: '{date}', deleteCount: 1 } }),
			expand: (text) => ({ text: `<${text}>` })
		}
	});
	assert.deepEqual(k.type('d ').slice(1), [erase(1), insert('<{date}> ')]);
});

test('an expansion that takes nothing away deletes nothing', () => {
	const k = keyboard({ hotstrings: { matcher: matcher({ a: { insert: 'à', deleteCount: 0 } }) } });
	assert.deepEqual(k.type('a'), [insert('àa')]);
});

test('an expansion may take more than the buffer holds', () => {
	const k = keyboard({
		hotstrings: { matcher: matcher({ abc: { insert: 'x', deleteCount: 5, consumedKey: true } }) }
	});
	assert.deepEqual(k.type('abc').slice(2), [erase(5), insert('x')]);
	assert.equal(k.emulator.buffer, 'x');
});

test('an end key completes a hotstring, then goes through unless it is taken', () => {
	const rules = typography();
	const taken = undo();
	const k = keyboard({
		hotstrings: {
			matcher: matcher({
				abEnter: { insert: 'cd', deleteCount: 2, restore: 'ab' },
				abTab: { insert: 'ef', deleteCount: 2, restore: 'ab', consumedKey: true }
			}),
			undo: taken
		},
		typography: rules
	});
	assert.deepEqual(k.type('ab').length, 2);
	assert.deepEqual(k.press('Enter'), [erase(2), insert('cd'), pass('Enter')]);
	assert.equal(k.emulator.buffer, '');
	k.type('ab');
	assert.deepEqual(k.press('Tab'), [erase(2), insert('ef')]);
	assert.deepEqual(rules.engine.held, ['cd\n', 'ef'], 'the rules still read what precedes');
	assert.equal(taken.cleared, 6, 'four letters and two end keys');
});

test('an end key without a hotstring goes through and opens a word', () => {
	const rules = typography();
	const list = matcher({});
	const k = keyboard({ hotstrings: { matcher: list }, typography: rules });
	k.press('ArrowLeft');
	k.type('a');
	assert.deepEqual(k.press('Tab'), [pass('Tab')]);
	assert.deepEqual(list.asked.at(-1), ['a', 'Tab']);
	assert.deepEqual(rules.engine.held, ['a\t']);
	k.type('b');
	assert.deepEqual(rules.engine.asked, [
		['a', '', false],
		['b', '', true]
	]);
});

// ============================
// ======= 5/ Typography ======
// ============================

test('a correction takes the place of the character and can be taken back', () => {
	const seen = recorder();
	const rules = typography({ t: { erase: "l't", insert: 'l’t', undoable: true } });
	const k = keyboard({ typography: rules, recorder: seen });
	assert.deepEqual(k.type('lat'), [insert('l'), insert('a'), erase(2), insert('l’t')]);
	assert.equal(k.emulator.buffer, 'l’t');
	assert.deepEqual(rules.engine.asked, [
		['l', '', true],
		['a', 'l', true],
		['t', 'la', true]
	]);
	assert.deepEqual(rules.undo.recorded, [{ trigger: "l't", insert: 'l’t', at: 120 }]);
	assert.deepEqual(seen.events.at(-1), {
		kind: 'hotstring',
		at: 120,
		code: null,
		text: 'l’t',
		deletes: 2
	});
	assert.deepEqual(rules.engine.held, []);
});

test('a correction that cannot be taken back is not kept for Backspace', () => {
	const rules = typography({ a: { erase: 'a', insert: 'à', undoable: false } });
	keyboard({ typography: rules }).type('a');
	assert.deepEqual(rules.undo.recorded, []);
});

test('a correction that ends with a no-break space opens a word', () => {
	for (const space of ['\u00a0', '\u202f']) {
		const rules = typography({ q: { erase: 'q', insert: `«${space}`, undoable: true } });
		const k = keyboard({ typography: rules });
		k.type('aq');
		assert.equal(k.emulator.buffer, '');
		assert.deepEqual(rules.engine.held, [`a«${space}`]);
		k.type('b');
		assert.deepEqual(rules.engine.asked.at(-1), ['b', '', true]);
	}
});

test('a no-break space inside a correction opens nothing', () => {
	const rules = typography({ q: { erase: 'q', insert: '\u00a0:', undoable: true } });
	const k = keyboard({ typography: rules });
	k.type('q');
	assert.equal(k.emulator.buffer, '\u00a0:');
});

// ============================
// ======= 6/ Backspace =======
// ============================

test('Backspace tells the typography rules what it took and whether it emptied the buffer', () => {
	const rules = typography({ q: { erase: 'q', insert: 'a😀', undoable: false } });
	const k = keyboard({ typography: rules });
	k.type('q');
	for (let count = 0; count < 3; count += 1) k.press('Backspace');
	assert.deepEqual(rules.engine.erasures, [
		['😀', false],
		['a', true],
		[null, true]
	]);
	assert.equal(k.emulator.buffer, '');
});

test('Backspace erases a character, of the buffer too', () => {
	const seen = recorder();
	const k = keyboard({ recorder: seen });
	k.type('abc');
	assert.deepEqual(k.press('Backspace'), [pass('Backspace')]);
	assert.equal(k.emulator.buffer, 'ab');
	assert.deepEqual(seen.events.at(-1), { kind: 'backspace', at: 130, code: 'Backspace' });
});

test('Backspace takes the last expansion back before a correction', () => {
	const taken = undo({ deleteCount: 2, insert: 'xy' });
	const rules = typography({}, undo({ deleteCount: 1, insert: 'z' }));
	const k = keyboard({ hotstrings: { matcher: matcher({}), undo: taken }, typography: rules });
	assert.deepEqual(k.press('Backspace'), [erase(2), insert('xy')]);
	assert.deepEqual([taken.asked, rules.undo.asked], [[100], []]);
	assert.deepEqual(rules.engine.undoneWith, []);
});

test('Backspace takes a correction back and tells the rules', () => {
	for (const hotstrings of [
		undefined,
		{ matcher: matcher({}) },
		{ matcher: matcher({}), undo: undo() }
	]) {
		const rules = typography({}, undo({ deleteCount: 1, insert: 'z' }));
		const k = keyboard({ hotstrings, typography: rules });
		assert.deepEqual(k.press('Backspace'), [erase(1), insert('z')]);
		assert.deepEqual(rules.undo.asked, [100]);
		assert.deepEqual(rules.engine.undoneWith, ['z']);
		assert.deepEqual(k.press('Backspace'), [pass('Backspace')]);
		assert.deepEqual(rules.engine.undoneWith, ['z'], 'nothing more to take back');
	}
});

// ============================
// ======= 7/ Caret keys ======
// ============================

test('every key that moves the caret forgets the buffer, whose start is no word start', () => {
	const keys = ['ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown'];
	for (const code of [...keys, 'Home', 'End', 'PageUp', 'PageDown', 'Escape']) {
		const taken = undo();
		const rules = typography();
		const k = keyboard({ hotstrings: { matcher: matcher({}), undo: taken }, typography: rules });
		k.type('a');
		assert.deepEqual(k.press(code), [pass(code)]);
		assert.equal(k.emulator.buffer, '', code);
		assert.deepEqual([rules.engine.forgets, rules.undo.cleared, taken.cleared], [1, 2, 2]);
		k.type('b');
		assert.deepEqual(rules.engine.asked.at(-1), ['b', '', false]);
	}
});

test('another key goes through and forgets nothing', () => {
	const list = matcher({});
	const taken = undo();
	const k = keyboard({ hotstrings: { matcher: list, undo: taken } });
	k.type('a');
	assert.deepEqual(k.press('F5'), [pass('F5')]);
	assert.equal(k.emulator.buffer, 'a');
	assert.deepEqual([list.asked.length, taken.cleared], [1, 1], 'no hotstring is asked for it');
});
