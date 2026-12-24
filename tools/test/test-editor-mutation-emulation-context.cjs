// tools/test/test-editor-mutation-emulation-context.cjs

/**
 * ==============================================================================
 * MODULE: Web Layout Emulation Dead Key And Context Tests
 * DESCRIPTION:
 * Types on source_emulation.js and checks dead, repeat and magic keys, as
 * layout-source-format.md, « Emulation of
 * what no .keylayout holds », describes them.
 *
 * FEATURES & RATIONALE:
 * 1. Small tables, one rule each: a wrong decision names the rule it breaks,
 *    which the shared corpus vectors (one large table) cannot do.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	Engine,
	test,
	NONE,
	text,
	key,
	took,
	left,
	table,
	layer,
	start,
	press,
	once,
	MAGIC,
	report
} = require('./lib/editor-mutation-emulation.cjs');

// ============================
// ======= 1/ Dead keys =======
// ============================

const DEAD = {
	layers: [
		layer('base', [], {
			KeyD: { dead_key: 'acute' },
			KeyQ: { dead_key: 'quiet' },
			KeyG: { dead_key: 'grave' },
			KeyA: { text: 'a' },
			KeyO: { text: 'o' },
			KeyX: { text: 'x' },
			KeyI: { text: 'ı', compose: 'i' },
			KeyF: { text: 'f', compose: '' },
			KeyK: { key: 'Escape', modifiers: [] }
		}),
		layer(
			'native',
			['shift'],
			{},
			{
				native: true,
				compose_keys: {
					KeyA: { text: 'a' },
					KeyD: { dead_key: 'acute' },
					KeyU: { dead_key: 'keylayout_only' },
					KeyX: { text: 'x' }
				}
			}
		),
		layer('plain', ['alt'], {}, { native: true })
	],
	shortcuts: [{ key: 'KeyS', modifiers: ['control'], send_key: 'KeyT', send_modifiers: [] }],
	remaps: [
		{ key: 'Home', to: 'End' },
		{ key: 'Pause', to: '' }
	],
	dead_keys: {
		acute: {
			terminator: '´',
			inputs: {
				a: { text: 'á' },
				o: { text: '1', next: 'grave' },
				i: { text: 'í' },
				'': { text: 'never' }
			},
			dead_inputs: { acute: { text: '˝' }, grave: { next: 'quiet' } }
		},
		grave: { terminator: '`', inputs: { a: { text: 'à' } }, dead_inputs: {} },
		quiet: { terminator: '', inputs: { a: { text: 'q' } }, dead_inputs: {} }
	}
};

/** The actions of the presses after a dead key, on one session. */
function after(dead, ...presses) {
	const session = start(DEAD);
	assert.deepEqual(press(session, dead), took(), `${dead} waits for the next key`);
	Engine.release(session, dead, 0);
	return presses.map(([code, held]) => press(session, code, held));
}

test('the key after a dead key composes, then the dead key is over', () => {
	assert.deepEqual(after('KeyD', ['KeyA'], ['KeyA']), [took(text('á')), took(text('a'))]);
});

test('a rule may type its text and lead to another dead key', () => {
	assert.deepEqual(after('KeyD', ['KeyO'], ['KeyA'], ['KeyA']), [
		took(text('1')),
		took(text('à')),
		took(text('a'))
	]);
});

test('a dead key may answer another: with a text, or by leading on in silence', () => {
	assert.deepEqual(after('KeyD', ['KeyD'], ['KeyA']), [took(text('˝')), took(text('a'))]);
	assert.deepEqual(after('KeyD', ['KeyG'], ['KeyA']), [took(), took(text('q'))]);
	assert.deepEqual(
		after('KeyG', ['KeyD'], ['KeyA']),
		[took(text('`')), took(text('á'))],
		'without a rule the first ends and the second waits'
	);
});

test('a key without a rule ends the dead key with its terminator, then types', () => {
	assert.deepEqual(after('KeyD', ['KeyX'], ['KeyX']), [
		took(text('´'), text('x')),
		took(text('x'))
	]);
	assert.deepEqual(after('KeyD', ['KeyK']), [took(text('´'), key('Escape'))]);
	assert.deepEqual(after('KeyQ', ['KeyX']), [took(text('x'))], 'an empty terminator types nothing');
});

test('a key answers rules with its compose identity, and an empty one answers none', () => {
	assert.deepEqual(after('KeyD', ['KeyI']), [took(text('í'))]);
	assert.deepEqual(after('KeyD', ['KeyF']), [took(text('´'), text('f'))]);
	assert.deepEqual(once(DEAD, 'KeyI'), took(text('ı')));
});

test('a shortcut, a remap, a key of no layer and an unmapped key end the dead key', () => {
	const ended = text('´');
	assert.deepEqual(after('KeyD', ['KeyS', ['control']]), [took(ended, key('KeyT'))]);
	assert.deepEqual(after('KeyD', ['Home']), [took(ended, key('End'))]);
	assert.deepEqual(after('KeyD', ['Pause']), [took(ended)]);
	assert.deepEqual(after('KeyD', ['KeyA', ['meta']], ['KeyA']), [left(ended), took(text('a'))]);
	assert.deepEqual(after('KeyD', ['KeyZ']), [took(ended)]);
});

test('a dead key composes with the keys the keylayout types', () => {
	const shift = ['shift'];
	assert.deepEqual(after('KeyD', ['KeyA', shift], ['KeyA', shift]), [took(text('á')), left()]);
	assert.deepEqual(after('KeyD', ['KeyX', shift]), [left(text('´'))], 'the keylayout types it');
	assert.deepEqual(after('KeyD', ['KeyU', shift]), [left(text('´'))]);
	assert.deepEqual(after('KeyD', ['KeyZ', shift]), [left(text('´'))], 'a key nothing describes');
	assert.deepEqual(after('KeyD', ['KeyA', ['alt']]), [left(text('´'))], 'a layer without them');
});

test('the auto-repeat and release of a dead key type nothing', () => {
	const session = start(DEAD);
	press(session, 'KeyD');
	assert.deepEqual(press(session, 'KeyD'), took());
	assert.deepEqual(Engine.release(session, 'KeyD', 0), took());
	assert.deepEqual(press(session, 'KeyD', ['shift']), took(text('˝')), 'a native dead key');
	assert.deepEqual(press(session, 'KeyD', ['shift']), took(), 'its auto-repeat');
	assert.deepEqual(Engine.release(session, 'KeyD', 0), took());
	press(session, 'KeyD');
	assert.deepEqual(press(session, 'KeyA', ['shift']), took(text('á')));
	assert.deepEqual(Engine.release(session, 'KeyA', 0), left(), 'a text key keeps its release');
	assert.deepEqual(press(session, 'KeyA', ['shift']), left());
});

// ========================================
// ======= 2/ Repeat and magic keys =======
// ========================================

const CONTEXT = {
	...MAGIC,
	layers: [
		layer('base', [], {
			KeyR: { repeat: 1 },
			KeyS: { repeat: 2 },
			KeyT: { repeat: 1, text: 'r' },
			KeyM: { magic: 'star' },
			KeyN: { magic: 'silent' },
			KeyO: { magic: 'star', text: 'own' },
			KeyD: { dead_key: 'acute' },
			KeyA: { text: 'a' }
		})
	],
	dead_keys: { acute: { terminator: '´', inputs: { a: { text: 'á' } }, dead_inputs: {} } }
};

test('a repeat key types the character one or two places back', () => {
	const typed = (code, before) => once(CONTEXT, code, NONE, before);
	assert.deepEqual(typed('KeyR', 'abc'), took(text('c')));
	assert.deepEqual(typed('KeyS', 'abc'), took(text('b')));
	assert.deepEqual(typed('KeyR', 'c'), took(text('c')));
	assert.deepEqual(typed('KeyS', 'ab'), took(text('a')));
	assert.deepEqual(typed('KeyR', 'a😀'), took(text('😀')), 'a character of two code units');
	assert.deepEqual(typed('KeyS', '🙂😀'), took(text('🙂')));
	assert.deepEqual(typed('KeyR', ''), took(), 'nothing to repeat');
	assert.deepEqual(typed('KeyS', 'a'), took());
	assert.deepEqual(typed('KeyT', ''), took(text('r')), 'its own text then');
	assert.deepEqual(typed('KeyT', 'xy'), took(text('y')));
});

test('a magic key types by the longest context, else its text or the fallback', () => {
	const typed = (code, before) => once(CONTEXT, code, NONE, before);
	assert.deepEqual(typed('KeyM', 'bon'), took(text('long')));
	assert.deepEqual(typed('KeyM', 'in'), took(text('short')));
	assert.deepEqual(typed('KeyM', 'qu'), took(text('i')));
	assert.deepEqual(typed('KeyM', 'ou'), took(text('u1')));
	assert.deepEqual(typed('KeyM', 'nope'), took(text('😀😀😀😀😀')));
	assert.deepEqual(typed('KeyM', 'one '), took(text('★')), 'the context ends the text');
	assert.deepEqual(typed('KeyN', 'on'), took(), 'an empty fallback types nothing');
	assert.deepEqual(typed('KeyO', 'on'), took(text('long')));
	assert.deepEqual(typed('KeyO', 'z'), took(text('own')), 'its own text before the fallback');
});

test('the longest context wins whatever the order of the rules, the first of two equal ones', () => {
	const typed = (rules, before) => {
		const model = Engine.compile(
			table({ magic_types_max: 9, magic: { m: { rules, fallback: '' } } })
		);
		return Engine.contextText(model, { magic: 'm' }, before);
	};
	const long = { after: 'on', types: 'long' };
	const short = { after: 'n', types: 'short' };
	assert.equal(typed([long, short], 'on'), 'long');
	assert.equal(typed([short, long], 'on'), 'long');
	// The Lua engine of macOS and Linux keeps the first too.
	assert.equal(typed([short, { after: 'n', types: 'again' }], 'on'), 'short');
	assert.equal(typed([], 'on'), '');
});

test('what a key types from its context composes with a pending dead key', () => {
	const session = start(CONTEXT);
	press(session, 'KeyD');
	Engine.release(session, 'KeyD', 0);
	assert.deepEqual(press(session, 'KeyR', NONE, 0, ''), took(), 'typing nothing leaves it pending');
	assert.deepEqual(press(session, 'KeyR', NONE, 0, 'a'), took(text('á')));
	assert.deepEqual(press(session, 'KeyR', NONE, 0, 'a'), took(text('a')));
});

test('a repeat or magic key without the text typed before it throws', () => {
	const message = 'A repeat or magic key needs the text typed before it.';
	for (const code of ['KeyR', 'KeyM'])
		assert.throws(() => once(CONTEXT, code), { name: 'Error', message });
	assert.deepEqual(once(CONTEXT, 'KeyA'), took(text('a')), 'another key does not read it');
});

report('dead, repeat and magic keys');
