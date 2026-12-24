// tools/test/test-editor-mutation-emulation.cjs

/**
 * ==============================================================================
 * MODULE: Web Layout Emulation Behaviour Tests
 * DESCRIPTION:
 * Types on the package's own source_emulation.js through small hand-written
 * tables and checks each decision of layout-source-format.md, « Emulation of
 * what no .keylayout holds »: layer selection, custom modifiers, shortcuts,
 * remaps, tap-holds, dead keys, repeat and magic keys, and the refusal of every
 * malformed table with the place that is wrong.
 *
 * FEATURES & RATIONALE:
 * 1. Small tables, one rule each: a wrong decision names the rule it breaks,
 *    which the shared corpus vectors (one large table) cannot do.
 * 2. The package source, not a mount: tools/test/lib/layout-editor-package.cjs
 *    says why a mutation run needs it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { runScript, scriptPath } = require('./lib/layout-editor-package.cjs');

runScript(scriptPath('src/common/layout_composer/source_emulation.js'));
const Engine = globalThis.LayoutSourceEmulation;

let checks = 0;

/** Runs one named case; a failure stops the script with its name. */
function test(name, run) {
	try {
		run();
	} catch (error) {
		error.message = `${name}: ${error.message}`;
		throw error;
	}
	checks++;
}

// ============================
// ======= 1/ Helpers =========
// ============================

const NONE = [];
const text = (value) => ({ type: 'text', text: value });
const key = (name, modifiers = []) => ({ type: 'key', key: name, modifiers });
const hold = (id, down) => ({ type: 'modifier', id, down });
const took = (...actions) => ({ consumed: true, actions });
const left = (...actions) => ({ consumed: false, actions });

/** An emulation table holding only the given records. */
const table = (records) => ({ format: 'ergopti-layout-emulation', version: 1, ...records });

/** One layer of a table: the base one unless modifiers are given. */
const layer = (id, required, keys, more) => ({
	id,
	selectors: [{ required, optional: [] }],
	keys,
	...more
});

const start = (records) => Engine.newSession(Engine.compile(table(records)));

/** Presses a key on a session at time 0, with nothing held unless given. */
const press = (session, code, held = NONE, at = 0, before) =>
	Engine.press(session, code, held, at, before);

/** What one key does on a fresh session of a table. */
const once = (records, code, held, before) => press(start(records), code, held, 0, before);

/** The table is refused with exactly this message. */
function refused(records, message) {
	assert.throws(
		() => Engine.compile(table(records)),
		(error) => error instanceof Error && error.message === message,
		`refused with « ${message} »`
	);
}

// ==============================
// ======= 2/ Selection =========
// ==============================

test('the module names its format and the modifiers a driver reports', () => {
	assert.equal(Engine.FORMAT, 'ergopti-layout-emulation');
	assert.equal(Engine.VERSION, 1);
	assert.deepEqual(Engine.REPORTED, ['shift', 'control', 'alt', 'alt_right', 'meta', 'caps_lock']);
});

test('a selector takes an unsided modifier for either side, never one side for the other', () => {
	const matches = (required, pressed, optional = []) =>
		Engine.selectorMatches({ required, optional }, pressed);
	assert.equal(matches([], []), true);
	for (const id of ['shift', 'control', 'alt', 'meta'])
		for (const side of ['left', 'right']) {
			assert.equal(matches([id], [`${id}_${side}`]), true, `${id} is held on the ${side}`);
			assert.equal(matches([`${id}_${side}`], [id]), true, `an unsided ${id} may be the ${side}`);
			assert.equal(matches([`${id}_${side}`], [`${id}_${side}`]), true);
		}
	assert.equal(matches(['shift_left'], ['shift_right']), false);
	assert.equal(matches(['alt_right'], ['alt_left']), false);
	assert.equal(matches(['shift'], ['control']), false);
	assert.equal(matches(['shift_left'], ['control_left']), false);
});

test('a custom modifier ending in a side is a modifier of its own', () => {
	const matches = (required, pressed) =>
		Engine.selectorMatches({ required, optional: [] }, pressed);
	assert.equal(matches(['nav_left'], ['nav_left']), true);
	assert.equal(matches(['nav_left'], ['nav']), false);
	assert.equal(matches(['nav'], ['nav_right']), false);
	assert.equal(matches(['caps_lock'], ['caps_lock']), true);
});

test('a selector needs all its required modifiers and nothing beyond the optional ones', () => {
	const selector = { required: ['shift', 'control'], optional: ['caps_lock', 'alt'] };
	const matches = (pressed) => Engine.selectorMatches(selector, pressed);
	assert.equal(matches(['shift', 'control']), true);
	assert.equal(matches(['shift']), false, 'one required modifier is missing');
	assert.equal(matches([]), false);
	assert.equal(matches(['shift', 'control', 'caps_lock']), true);
	assert.equal(matches(['shift', 'control', 'alt_right', 'caps_lock']), true);
	assert.equal(matches(['shift', 'control', 'caps_lock', 'meta']), false, 'Meta is not allowed');
	assert.equal(matches(['caps_lock']), false);
});

test('the first matching layer types, through any of its selectors', () => {
	const records = {
		layers: [
			layer('base', [], { KeyA: { text: 'a' } }),
			{
				id: 'upper',
				selectors: [
					{ required: ['shift'], optional: [] },
					{ required: ['caps_lock'], optional: ['control'] }
				],
				keys: { KeyA: { text: 'A' } }
			},
			layer('late', ['shift'], { KeyA: { text: 'never' } }),
			layer('altgr', ['alt_right'], { KeyA: { text: 'æ' } })
		]
	};
	assert.deepEqual(once(records, 'KeyA'), took(text('a')));
	assert.deepEqual(once(records, 'KeyA', ['shift']), took(text('A')));
	assert.deepEqual(once(records, 'KeyA', ['caps_lock']), took(text('A')));
	assert.deepEqual(once(records, 'KeyA', ['caps_lock', 'control']), took(text('A')));
	assert.deepEqual(once(records, 'KeyA', ['alt_right']), took(text('æ')));
	assert.deepEqual(once(records, 'KeyA', ['meta']), left(), 'no layer: the OS keeps the key');
	// A lock no driver reports selects nothing and stops nothing.
	assert.deepEqual(once(records, 'KeyA', ['num_lock']), took(text('a')));
});

test('a layer the emulation cannot select is skipped', () => {
	const layers = (selectable) => ({
		layers: [
			layer('first', [], { KeyA: { text: '1' } }, { selectable }),
			layer('second', [], { KeyA: { text: '2' } })
		]
	});
	assert.deepEqual(once(layers(false), 'KeyA'), took(text('2')));
	assert.deepEqual(once(layers(true), 'KeyA'), took(text('1')));
	assert.deepEqual(once(layers(undefined), 'KeyA'), took(text('1')), 'selectable by default');
});

test('an unmapped key goes to the OS on a native layer and types nothing on an emulated one', () => {
	const layers = (native) => ({ layers: [layer('base', [], {}, { native })] });
	assert.deepEqual(once(layers(true), 'KeyA'), left());
	assert.deepEqual(once(layers(false), 'KeyA'), took());
	assert.deepEqual(once(layers(undefined), 'KeyA'), took());
});

test('a key press without a held list has no modifier', () => {
	const session = start({ layers: [layer('base', [], { KeyA: { text: 'a' } })] });
	assert.deepEqual(Engine.press(session, 'KeyA', undefined, 0), took(text('a')));
});

// ==============================
// ======= 3/ Key actions =======
// ==============================

test('a key chord sends its key with its own modifiers and a disabled key nothing', () => {
	const records = {
		layers: [
			layer('base', [], {
				KeyA: { key: 'KeyC', modifiers: ['control', 'shift'] },
				KeyB: { key: 'Escape' },
				KeyC: { disabled: true },
				KeyD: { text: '' }
			})
		]
	};
	assert.deepEqual(once(records, 'KeyA'), took(key('KeyC', ['control', 'shift'])));
	assert.deepEqual(once(records, 'KeyB'), took(key('Escape')));
	assert.deepEqual(once(records, 'KeyC'), took());
	const session = start(records);
	press(session, 'KeyA').actions[0].modifiers.push('meta');
	assert.deepEqual(
		press(session, 'KeyA'),
		took(key('KeyC', ['control', 'shift'])),
		'a caller changing an action does not change the layout'
	);
});

test('a compiled layer holds each mapping of its keys', () => {
	const model = Engine.compile(
		table({
			layers: [
				layer('base', [], { KeyA: { text: 'a' }, KeyB: { disabled: true, note: 'dropped' } })
			]
		})
	);
	assert.deepEqual(
		[...model.layers[0].keys],
		[
			['KeyA', { text: 'a' }],
			['KeyB', { disabled: true }]
		]
	);
});

test('the auto-repeat of a text key types again and its release is left alone', () => {
	const session = start({ layers: [layer('base', [], { KeyA: { text: 'a' } })] });
	assert.deepEqual(press(session, 'KeyA'), took(text('a')));
	assert.deepEqual(press(session, 'KeyA'), took(text('a')));
	assert.deepEqual(Engine.release(session, 'KeyA', 1), left());
});

test('a compiled table does not follow later changes of its source', () => {
	const source = table({
		layers: [layer('up', ['shift'], { KeyA: { key: 'KeyB', modifiers: ['control'] } })],
		shortcuts: [{ key: 'KeyS', modifiers: ['meta'], send_key: 'KeyT', send_modifiers: ['alt'] }]
	});
	const session = Engine.newSession(Engine.compile(source));
	source.layers[0].selectors[0].required.push('meta');
	source.layers[0].keys.KeyA.modifiers.push('meta');
	source.shortcuts[0].modifiers.push('shift');
	source.shortcuts[0].send_modifiers.push('shift');
	assert.deepEqual(press(session, 'KeyA', ['shift']), took(key('KeyB', ['control'])));
	assert.deepEqual(press(session, 'KeyS', ['meta']), took(key('KeyT', ['alt'])));
});

test('a shortcut matches its exact modifiers, Caps Lock ignored unless it names it', () => {
	const send = (send_key, k, modifiers, send_modifiers) => ({
		key: k,
		modifiers,
		send_key,
		send_modifiers
	});
	const records = {
		layers: [layer('any', [], {}, { native: true })],
		shortcuts: [
			send('KeyX', 'KeyA', ['control'], ['meta', 'shift']),
			send('KeyY', 'KeyB', ['control', 'caps_lock'], []),
			send('KeyZ', 'KeyB', ['control'], [])
		]
	};
	const session = start(records);
	assert.deepEqual(press(session, 'KeyA', ['control']), took(key('KeyX', ['meta', 'shift'])));
	press(session, 'KeyA', ['control']).actions[0].modifiers.push('alt');
	assert.deepEqual(
		press(session, 'KeyA', ['control', 'caps_lock']),
		took(key('KeyX', ['meta', 'shift']))
	);
	assert.deepEqual(press(session, 'KeyA', []), left(), 'its modifier is not held');
	assert.deepEqual(press(session, 'KeyA', ['control', 'alt']), left(), 'one modifier too many');
	assert.deepEqual(press(session, 'KeyC', ['control']), left(), 'another key');
	assert.deepEqual(press(session, 'KeyB', ['control', 'caps_lock']), took(key('KeyY')));
	assert.deepEqual(press(session, 'KeyB', ['control']), took(key('KeyZ')));
});

test('a remap sends its target with the held modifiers and an empty one disables the key', () => {
	const session = start({
		layers: [layer('base', [], { Home: { text: 'no' }, Insert: { text: 'i' } })],
		remaps: [
			{ key: 'Home', to: 'End' },
			{ key: 'PageDown', to: '' }
		]
	});
	assert.deepEqual(press(session, 'Home'), took(key('End')));
	assert.deepEqual(
		press(session, 'Home', ['caps_lock', 'meta', 'alt_right', 'alt', 'control', 'shift']),
		took(key('End', ['shift', 'control', 'alt', 'alt_right', 'meta'])),
		'Caps Lock is a lock, not a modifier of the hand'
	);
	assert.deepEqual(press(session, 'PageDown'), took());
	assert.deepEqual(press(session, 'Insert'), took(text('i')));
});

// ===================================
// ======= 4/ Custom modifiers =======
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

// =============================
// ======= 5/ Tap-holds ========
// =============================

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

// =============================
// ======= 6/ Dead keys ========
// =============================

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
// ======= 7/ Repeat and magic keys =======
// ========================================

const MAGIC = {
	magic_types_max: 5,
	magic: {
		star: {
			rules: [
				{ after: 'n', types: 'short' },
				{ after: 'on', types: 'long' },
				{ after: 'u', types: 'u1' },
				{ after: 'qu', types: 'i' },
				{ after: 'e', types: '😀😀😀😀😀' }
			],
			fallback: '★'
		},
		silent: { rules: [], fallback: '' }
	}
};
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

// =============================
// ======= 8/ Refusals =========
// =============================

test('a table of another format or version, or none, is refused', () => {
	const message = 'The layout emulation table is not an ergopti-layout-emulation version 1 table.';
	for (const value of [undefined, null, {}, table({ version: 2 }), table({ format: 'other' })])
		assert.throws(() => Engine.compile(value), { name: 'Error', message });
});

test('a table without records compiles, keeps its layout and leaves every key alone', () => {
	const model = Engine.compile(table({ layout: 'mine' }));
	assert.equal(model.layout, 'mine');
	assert.deepEqual([model.layers, model.shortcuts], [[], []]);
	assert.deepEqual(press(Engine.newSession(model), 'KeyA'), left());
});

test('a session needs a compiled table', () => {
	const message = 'A session needs a compiled table.';
	for (const value of [undefined, null, {}, { layers: {} }])
		assert.throws(() => Engine.newSession(value), { name: 'Error', message });
});

test('a malformed mapping is refused where it stands', () => {
	const at = (mapping) => ({ ...MAGIC, layers: [layer('base', [], { KeyA: mapping })] });
	for (const mapping of [
		null,
		undefined,
		'a',
		{},
		{ repeat: 3 },
		{ repeat: 1, text: '' },
		{ repeat: 1, text: 5 },
		{ repeat: 2, text: null },
		{ magic: 'unknown' },
		{ magic: 5 },
		{ magic: 'star', text: '' },
		{ magic: 'star', text: 5 },
		{ text: 5 },
		{ text: 'a', compose: 5 },
		{ key: 5 },
		{ disabled: false },
		{ disabled: 'yes' },
		{ dead_key: 'unknown' }
	])
		refused(at(mapping), 'The emulation table holds a malformed mapping at layers.base.KeyA.');
});

test('a layer answers dead keys with texts and dead keys only', () => {
	const at = (mapping) => ({
		layers: [layer('base', [], {}, { compose_keys: { KeyA: mapping } })]
	});
	for (const mapping of [null, 5, { key: 'KeyB' }, { disabled: true }, { dead_key: 5 }])
		refused(
			at(mapping),
			'The emulation table holds a malformed mapping at layers.base.compose_keys.KeyA.'
		);
});

test('malformed magic tables are refused', () => {
	const magic = (value, longest = 3) => ({ magic: value, magic_types_max: longest });
	const malformed = 'The emulation table holds malformed magic keys.';
	for (const value of [null, 5, []]) refused(magic(value), malformed);
	const missing = 'The emulation table holds magic keys without magic_types_max.';
	const one = { m: { rules: [], fallback: '' } };
	for (const longest of [undefined, null, 0, -1, 1.5, '3'])
		refused({ magic: one, magic_types_max: longest }, missing);
	assert.doesNotThrow(() => Engine.compile(table({ magic: {} })), 'no magic key needs no bound');
	assert.doesNotThrow(() => Engine.compile(table(magic(one, 1))));
	for (const entry of [null, {}, { rules: {}, fallback: '' }, { rules: [] }])
		refused(magic({ m: entry }), 'The emulation table holds a malformed magic key at magic.m.');
	refused(
		magic({ m: { rules: [], fallback: 'four' } }),
		'The emulation table holds a fallback longer than 3 characters at magic.m.'
	);
	const ok = { after: 'a', types: '😀😀😀' };
	assert.doesNotThrow(() =>
		Engine.compile(table(magic({ m: { rules: [ok], fallback: '😀😀😀' } })))
	);
	for (const rule of [
		null,
		{ types: 'b' },
		{ after: 5, types: 'b' },
		{ after: '', types: 'b' },
		{ after: 'a' },
		{ after: 'a', types: 5 },
		{ after: 'a', types: ['b'] },
		{ after: 'a', types: '' },
		{ after: 'a', types: 'four' }
	])
		refused(
			magic({ m: { rules: [ok, rule], fallback: '' } }),
			'The emulation table holds a malformed rule at magic.m.rules[1].'
		);
});

test('malformed dead keys are refused', () => {
	for (const value of [null, 5, []])
		refused({ dead_keys: value }, 'The emulation table holds malformed dead keys.');
	const dead = (value) => ({ dead_keys: { acute: value } });
	for (const value of [null, undefined, 5, {}, { terminator: 5, inputs: {}, dead_inputs: {} }])
		refused(dead(value), 'The emulation table holds a malformed dead key at dead_keys.acute.');
	for (const [field, other] of [
		['inputs', 'dead_inputs'],
		['dead_inputs', 'inputs']
	]) {
		for (const rules of [null, undefined, 5, []])
			refused(
				dead({ terminator: '', [other]: {}, [field]: rules }),
				`The emulation table holds a malformed dead key at dead_keys.acute.${field}.`
			);
		for (const rule of [
			null,
			undefined,
			5,
			{},
			{ text: 5 },
			{ text: 5, next: 'acute' },
			{ next: 'unknown' },
			{ text: 'x', next: 'unknown' }
		])
			refused(
				dead({ terminator: '', [other]: {}, [field]: { a: rule } }),
				`The emulation table holds a malformed dead key at dead_keys.acute.${field}.a.`
			);
	}
});

test('malformed custom modifiers are refused', () => {
	const malformed = 'The emulation table holds a malformed custom modifier.';
	for (const modifier of [{ id: 5, mode: 'held' }, { id: 'nav', mode: 'sticky' }, { id: 'nav' }])
		refused({ modifiers: [modifier] }, malformed);
	refused(
		{
			modifiers: [
				{ id: 'nav', mode: 'held', keys: ['KeyN', 'KeyM'] },
				{ id: 'num', mode: 'locked', keys: ['KeyM'] }
			]
		},
		'Two custom modifiers share the key KeyM.'
	);
	// A modifier no key holds is still one a tap-hold can hold.
	const session = start({
		modifiers: [
			{ id: 'nav', mode: 'held' },
			{ id: 'num', mode: 'held' }
		],
		layers: [layer('nav', ['nav'], { KeyA: { text: 'n' } })],
		tap_holds: [{ key: 'Space', tap: { text: ' ' }, hold_modifier: 'nav', threshold_ms: 1 }]
	});
	press(session, 'Space');
	assert.deepEqual(press(session, 'KeyA', NONE, 1), took(text('n')));
});

test('malformed layers are refused', () => {
	const malformed = 'The emulation table holds a malformed layer.';
	for (const value of [
		{ id: 5, selectors: [], keys: {} },
		{ id: 'a', selectors: {}, keys: {} },
		{ id: 'a', selectors: [] }
	])
		refused({ layers: [value] }, malformed);
	const good = layer('good', [], {});
	const bad = (selector) => ({
		layers: [good, { ...good, id: 'bad', selectors: [good.selectors[0], selector] }]
	});
	for (const selector of [{ required: [] }, { optional: [] }])
		refused(bad(selector), 'The emulation table holds no modifier list at layers[1].selectors[1].');
	for (const [selector, id] of [
		[{ required: ['nav'], optional: [] }, 'nav'],
		[{ required: [], optional: ['num_lock'] }, 'num_lock'],
		[{ required: ['shift_middle'], optional: [] }, 'shift_middle'],
		[{ required: ['shift_left_x'], optional: [] }, 'shift_left_x'],
		[{ required: ['x\nshift_left'], optional: [] }, 'x\nshift_left'],
		[{ required: ['shift', 5], optional: [] }, '5'],
		[{ required: [['shift_left']], optional: [] }, 'shift_left']
	])
		refused(
			bad(selector),
			`The emulation table names the unknown modifier '${id}' at layers[1].selectors[1].`
		);
});

test('every modifier a source can name is known', () => {
	for (const id of ['kana', 'caps_lock', 'alt_right', 'alt_left', 'control_right', 'meta', 'mine'])
		assert.doesNotThrow(() =>
			Engine.compile(
				table({
					modifiers: [{ id: 'mine', mode: 'held', keys: [] }],
					layers: [layer('one', [id], {})]
				})
			)
		);
});

test('malformed shortcuts are refused', () => {
	const good = { key: 'KeyA', modifiers: [], send_key: 'KeyB', send_modifiers: [] };
	const at = (change) => ({ shortcuts: [good, { ...good, ...change }] });
	for (const change of [{ key: 5 }, { send_key: undefined }])
		refused(at(change), 'The emulation table holds a malformed shortcut at shortcuts[1].');
	for (const field of ['modifiers', 'send_modifiers']) {
		refused(
			at({ [field]: undefined }),
			'The emulation table holds no modifier list at shortcuts[1].'
		);
		refused(
			at({ [field]: ['nav'] }),
			"The emulation table names the unknown modifier 'nav' at shortcuts[1]."
		);
	}
});

test('malformed tap-holds are refused', () => {
	const good = { key: 'Space', tap: { text: ' ' }, hold_modifier: 'shift', threshold_ms: 1 };
	const at = (change) => ({
		...MAGIC,
		modifiers: [{ id: 'nav', mode: 'held', keys: ['KeyN'] }],
		tap_holds: [good, { ...good, key: 'Enter', ...change }]
	});
	for (const change of [
		{ key: 5 },
		{ threshold_ms: 0 },
		{ threshold_ms: -1 },
		{ threshold_ms: 1.5 },
		{ threshold_ms: '200' },
		{ threshold_ms: undefined }
	])
		refused(at(change), 'The emulation table holds a malformed tap-hold at tap_holds[1].');
	for (const change of [{ hold_modifier: undefined }, { hold_layer: 'nav' }])
		refused(at(change), 'A tap-hold of the emulation table needs one hold at tap_holds[1].');
	refused(
		at({ hold_modifier: undefined, hold_layer: 'nowhere' }),
		"A tap-hold holds the unknown layer 'nowhere'."
	);
	refused(at({ hold_modifier: 'nowhere' }), "A tap-hold holds the unknown modifier 'nowhere'.");
	refused(at({ key: 'Space' }), 'The key Space has two roles in the emulation table.');
	refused(at({ key: 'KeyN' }), 'The key KeyN has two roles in the emulation table.');
	for (const tap of [undefined, {}, { repeat: 1 }, { repeat: 1, text: 'r' }, { magic: 'star' }])
		refused(at({ tap }), 'The emulation table holds a malformed mapping at tap_holds[1].tap.');
});

test('malformed remaps are refused', () => {
	for (const remap of [{ key: 5, to: 'End' }, { key: 'Home' }])
		refused({ remaps: [remap] }, 'The emulation table holds a malformed remap.');
});

console.log(`[OK] web layout emulation behaviour: ${checks} checks`);
