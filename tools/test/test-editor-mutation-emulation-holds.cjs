// tools/test/test-editor-mutation-emulation-holds.cjs

/**
 * ==============================================================================
 * MODULE: Web Layout Emulation Hold Tests
 * DESCRIPTION:
 * Types on source_emulation.js and checks custom modifiers and tap-holds, as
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
	hold,
	took,
	left,
	table,
	layer,
	start,
	press,
	report
} = require('./lib/editor-mutation-emulation.cjs');

// ===================================
// ======= 1/ Custom modifiers =======
// ===================================

const CUSTOM = {
	modifiers: [
		{ id: 'nav', mode: 'held', keys: ['AltRight', 'KeyN'] },
		{ id: 'kana_lock', mode: 'locked', keys: ['Insert'] }
	],
	layers: [
		layer('base', [], { KeyA: { text: 'a' } }),
		layer('nav', ['nav'], { KeyA: { text: 'n' } }),
		layer('kana', ['kana_lock'], { KeyA: { text: 'あ' } }),
		layer('both', ['nav', 'kana_lock'], { KeyA: { text: '2' } }),
		layer('altgr', ['alt_right'], { KeyA: { text: 'æ' } })
	]
};

test('a held modifier selects its layer until its key is released', () => {
	const session = start(CUSTOM);
	assert.deepEqual(press(session, 'KeyN'), took());
	assert.deepEqual(press(session, 'KeyA'), took(text('n')));
	assert.deepEqual(press(session, 'KeyN'), took(), 'auto-repeat');
	assert.deepEqual(press(session, 'KeyA'), took(text('n')));
	assert.deepEqual(Engine.release(session, 'KeyN', 1), took());
	assert.deepEqual(press(session, 'KeyA'), took(text('a')));
	assert.deepEqual(Engine.release(session, 'KeyN', 2), left(), 'the key is already up');
	press(session, 'KeyN');
	assert.deepEqual(press(session, 'KeyA'), took(text('n')), 'the key can be held again');
});

test('a second key of a held modifier keeps it held', () => {
	const session = start(CUSTOM);
	press(session, 'KeyN');
	assert.deepEqual(press(session, 'AltRight'), took());
	assert.deepEqual(press(session, 'KeyA'), took(text('n')));
});

test('a locked modifier toggles on each press, not on its auto-repeat or release', () => {
	const session = start(CUSTOM);
	assert.deepEqual(press(session, 'Insert'), took());
	assert.deepEqual(press(session, 'Insert'), took());
	assert.deepEqual(press(session, 'KeyA'), took(text('あ')));
	assert.deepEqual(Engine.release(session, 'Insert', 1), took());
	assert.deepEqual(press(session, 'KeyA'), took(text('あ')));
	press(session, 'KeyN');
	assert.deepEqual(press(session, 'KeyA'), took(text('2')), 'with a held one');
	Engine.release(session, 'KeyN', 2);
	assert.deepEqual(press(session, 'Insert'), took());
	Engine.release(session, 'Insert', 3);
	assert.deepEqual(press(session, 'KeyA'), took(text('a')));
});

test('the AltGr that holds a custom modifier is no level and no held modifier', () => {
	const records = { ...CUSTOM, remaps: [{ key: 'Home', to: 'End' }] };
	const session = start(records);
	assert.deepEqual(press(session, 'KeyA', ['alt_right']), took(text('æ')), 'a plain AltGr');
	assert.deepEqual(press(session, 'Home', ['alt_right']), took(key('End', ['alt_right'])));
	press(session, 'AltRight');
	assert.deepEqual(press(session, 'KeyA', ['alt_right']), took(text('n')));
	assert.deepEqual(press(session, 'Home', ['alt_right', 'shift']), took(key('End', ['shift'])));
	Engine.release(session, 'AltRight', 1);
	assert.deepEqual(press(session, 'KeyA', ['alt_right']), took(text('æ')));
	press(session, 'KeyN');
	assert.deepEqual(press(session, 'KeyA', ['alt_right']), left(), 'held on another key: a level');
});

test('an AltGr tap-hold key keeps the AltGr a driver reports', () => {
	const session = start({
		layers: [
			layer('base', [], { KeyA: { text: 'a' } }),
			layer('altgr', ['alt_right'], { KeyA: { text: 'æ' } })
		],
		tap_holds: [{ key: 'AltRight', tap: { text: 't' }, hold_modifier: 'shift', threshold_ms: 100 }]
	});
	press(session, 'AltRight');
	assert.deepEqual(press(session, 'KeyA', ['alt_right'], 10), took(text('t'), text('æ')));
});

test('the driver is told which keys hold a custom modifier', () => {
	const model = Engine.compile(table(CUSTOM));
	assert.equal(Engine.holdsModifierKey(model, 'AltRight'), true);
	assert.equal(Engine.holdsModifierKey(model, 'Insert'), true);
	assert.equal(Engine.holdsModifierKey(model, 'CapsLock'), false);
});

// ============================
// ======= 2/ Tap-holds =======
// ============================

const HOLDS = {
	modifiers: [{ id: 'nav', mode: 'held', keys: ['KeyN'] }],
	layers: [
		layer('base', [], { KeyA: { text: 'a' }, KeyD: { dead_key: 'acute' } }),
		layer('nav', ['nav'], { KeyA: { text: 'n' } }),
		layer('arrows', ['kana'], { KeyA: { text: '←' } })
	],
	dead_keys: { acute: { terminator: '´', inputs: { a: { text: 'á' } }, dead_inputs: {} } },
	tap_holds: [
		{ key: 'Space', tap: { text: ' ' }, hold_layer: 'arrows', threshold_ms: 200 },
		{ key: 'Enter', tap: { key: 'Enter' }, hold_modifier: 'shift', threshold_ms: 200 },
		{ key: 'Tab', tap: { text: '\t' }, hold_modifier: 'nav', threshold_ms: 200 }
	]
};

test('a tap-hold released before its threshold types its tap, from it on nothing', () => {
	for (const [at, actions] of [
		[1199, [text(' ')]],
		[1200, []],
		[1201, []]
	]) {
		const session = start(HOLDS);
		assert.deepEqual(press(session, 'Space', NONE, 1000), took());
		assert.deepEqual(Engine.release(session, 'Space', at), took(...actions), `released at ${at}`);
		assert.deepEqual(Engine.tick(session, 5000), [], 'nothing is left pending');
		assert.deepEqual(press(session, 'KeyA', NONE, 5000), took(text('a')));
	}
});

test('a key under a pending tap-hold types the tap first, or uses the hold from its threshold', () => {
	const early = start(HOLDS);
	press(early, 'Space', NONE, 1000);
	assert.deepEqual(press(early, 'KeyA', NONE, 1199), took(text(' '), text('a')));
	assert.deepEqual(Engine.release(early, 'Space', 1500), took(), 'the tap is typed once');
	const late = start(HOLDS);
	press(late, 'Space', NONE, 1000);
	assert.deepEqual(press(late, 'KeyA', NONE, 1200), took(text('←')));
	assert.deepEqual(press(late, 'Space', NONE, 1210), took(), 'auto-repeat of the held key');
	assert.deepEqual(Engine.release(late, 'Space', 1300), took());
	assert.deepEqual(press(late, 'KeyA', NONE, 1301), took(text('a')));
});

test('the hold starts when its threshold passes', () => {
	const session = start(HOLDS);
	assert.deepEqual(Engine.tick(session, 0), [], 'nothing pending');
	press(session, 'Enter', NONE, 1000);
	assert.deepEqual(Engine.tick(session, 1199), []);
	assert.deepEqual(Engine.tick(session, 1200), [hold('shift', true)]);
	assert.deepEqual(Engine.tick(session, 1300), [], 'started once');
	assert.deepEqual(Engine.release(session, 'Enter', 1400), took(hold('shift', false)));
	press(session, 'Space', NONE, 2000);
	assert.deepEqual(Engine.tick(session, 2200), [], 'a held layer asks nothing of the driver');
	assert.deepEqual(press(session, 'KeyA', NONE, 2210), took(text('←')));
});

test('a tap-hold holding a custom modifier activates it itself', () => {
	const session = start(HOLDS);
	press(session, 'Tab', NONE, 0);
	assert.deepEqual(press(session, 'KeyA', NONE, 200), took(text('n')));
	assert.deepEqual(Engine.release(session, 'Tab', 300), took());
	assert.deepEqual(press(session, 'KeyA', NONE, 301), took(text('a')));
});

test('releasing another key leaves a pending or started hold alone', () => {
	const session = start(HOLDS);
	press(session, 'KeyD');
	press(session, 'Space', NONE, 1000);
	assert.deepEqual(Engine.release(session, 'KeyD', 1010), took(), 'the dead key goes up');
	assert.deepEqual(Engine.release(session, 'Space', 1020), took(text('´'), text(' ')));
	const held = start(HOLDS);
	press(held, 'KeyD');
	press(held, 'Enter', NONE, 1000);
	Engine.tick(held, 1200);
	assert.deepEqual(Engine.release(held, 'KeyD', 1210), took());
	assert.deepEqual(Engine.release(held, 'Enter', 1220), took(hold('shift', false)));
});

test('a second tap-hold settles the first', () => {
	const session = start(HOLDS);
	press(session, 'Space', NONE, 0);
	assert.deepEqual(press(session, 'Enter', NONE, 50), took(text(' ')));
	assert.deepEqual(Engine.release(session, 'Space', 60), took());
	assert.deepEqual(Engine.release(session, 'Enter', 70), took(key('Enter')));
});

test('a hold reaching a native layer sends the key with the modifiers of its first selector', () => {
	const records = {
		layers: [
			layer('base', [], {}, { native: true }),
			{
				id: 'command',
				native: true,
				selectors: [
					{ required: ['meta', 'num_lock_custom', 'control'], optional: ['caps_lock'] },
					{ required: ['alt'], optional: [] }
				],
				keys: { KeyM: { key: 'Escape' } }
			}
		],
		modifiers: [{ id: 'num_lock_custom', mode: 'held', keys: ['KeyN'] }],
		tap_holds: [
			{ key: 'Space', tap: { text: ' ' }, hold_layer: 'command', threshold_ms: 200 },
			{ key: 'Enter', tap: { text: '\n' }, hold_modifier: 'shift', threshold_ms: 200 }
		]
	};
	const session = start(records);
	press(session, 'Space', NONE, 0);
	assert.deepEqual(
		press(session, 'KeyJ', ['control', 'shift', 'caps_lock'], 200),
		took(key('KeyJ', ['shift', 'control', 'meta', 'num_lock_custom']))
	);
	assert.deepEqual(press(session, 'KeyM', NONE, 210), took(key('Escape')), 'a mapped key');
	Engine.release(session, 'Space', 220);
	press(session, 'Enter', NONE, 1000);
	Engine.tick(session, 1200);
	assert.deepEqual(press(session, 'KeyJ', NONE, 1210), left(), 'a held modifier is not a layer');
});

test('an unmapped key under a hold of an emulated layer types nothing', () => {
	const session = start(HOLDS);
	press(session, 'Space', NONE, 0);
	assert.deepEqual(press(session, 'KeyJ', NONE, 200), took());
});

test('a reset releases the held modifier and forgets every state', () => {
	const session = start({
		...HOLDS,
		modifiers: [{ id: 'nav', mode: 'locked', keys: ['KeyN'] }]
	});
	press(session, 'Enter', NONE, 0);
	Engine.tick(session, 200);
	assert.deepEqual(Engine.reset(session), [hold('shift', false)]);
	assert.deepEqual(Engine.reset(session), []);
	assert.deepEqual(Engine.release(session, 'Enter', 300), left(), 'its key is no longer held');
	press(session, 'KeyD');
	press(session, 'KeyN');
	press(session, 'Space', NONE, 1000);
	assert.deepEqual(Engine.reset(session), []);
	assert.deepEqual(Engine.tick(session, 9000), [], 'no hold is pending');
	assert.deepEqual(press(session, 'KeyA', NONE, 9000), took(text('a')), 'no dead key, no lock');
});

report('modifiers and tap-holds');
