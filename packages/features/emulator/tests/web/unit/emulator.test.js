// packages/features/emulator/tests/web/unit/emulator.test.js

/**
 * ==============================================================================
 * MODULE: Emulator Routing Tests
 * DESCRIPTION:
 * Where the composer sends each physical event: the layout, the tap-hold
 * engine and what it decides, the navigation layer, CapsWord and the recorder,
 * with the operations a page applies for each. One part at a time is put in the
 * state under test (parts.js); the integration test wires the real ones.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { createEmulator } from '../../../src/web/index.js';
import { chord, keyboard, matcher, recorder, typesAndPasses, typist, typography } from './parts.js';

const insert = (text) => ({ op: 'insert', text });
const pass = (code) => ({ op: 'pass', code });
const NO_MODIFIER = {
	shift: false,
	caps: false,
	option: false,
	ctrl: false,
	alt: false,
	win: false
};

// The engine's names of the keys used here, and the role of its modifiers.
const names = {
	keyOfCode: (code) => `k:${code}`,
	codeOfKey: (key) => key.slice(2),
	modifierRole: (key) => (key.startsWith('m:') ? key.slice(2) : null)
};

/**
 * A tap-hold engine that answers each call with the next list of events given.
 * @param {{process?: object[][], tick?: object[][]}} [answers]
 */
function engine({ process = [], tick = [] } = {}) {
	return {
		processed: [],
		ticks: [],
		active: 0,
		process(event) {
			this.processed.push(event);
			return process.shift() ?? [];
		},
		tick(at) {
			this.ticks.push(at);
			return tick.shift() ?? [];
		},
		activity() {
			this.active += 1;
		}
	};
}

/** A navigation layer that answers for a code as a table lists it. */
function navigation(table) {
	return {
		log: [],
		enter() {
			this.log.push('enter');
		},
		leave() {
			this.log.push('leave');
		},
		press(code) {
			this.log.push(code);
			return table[code] ?? null;
		}
	};
}

// ============================
// ======= 1/ Parts ===========
// ============================

test('an emulator needs a layout typist', () => {
	for (const parts of [undefined, null, {}, { typist: {} }, { typist: { press: 'KeyA' } }])
		assert.throws(() => createEmulator(parts), {
			message: 'emulator: a layout typist is required'
		});
});

test('a part that cannot work is refused with what it lacks', () => {
	const refused = {
		'emulator: tap-hold needs its engine and key names': [
			{ tapHold: {} },
			{ tapHold: { engine: {} } },
			{ tapHold: { names } }
		],
		'emulator: hotstrings need a matcher': [
			{ hotstrings: {} },
			{ hotstrings: { matcher: {} } },
			{ hotstrings: { matcher: { match: 'teh' } } }
		],
		'emulator: typography needs its engine and undo': [
			{ typography: { engine: {} } },
			{ typography: { undo: {} } }
		],
		'emulator: the repeat key needs the magic key and its rule': [
			{ repeat: { magicKey: '★' } },
			{ repeat: { resolve: () => null } }
		]
	};
	for (const [message, cases] of Object.entries(refused))
		for (const part of cases)
			assert.throws(() => createEmulator({ typist: typist(), ...part }), { message });
});

test('an emulator cannot be changed from outside', () => {
	assert.ok(Object.isFrozen(createEmulator({ typist: typist() })));
});

// ============================
// ======= 2/ Clock ===========
// ============================

test('every event needs a time, which never goes back', () => {
	const events = {
		keydown: (emulator, at) => emulator.keydown({ code: 'KeyA', at }),
		keyup: (emulator, at) => emulator.keyup({ code: 'KeyA', at }),
		tick: (emulator, at) => emulator.tick(at),
		pointer: (emulator, at) => emulator.pointer(null, at),
		toggleCapsWord: (emulator, at) => emulator.toggleCapsWord(at)
	};
	const capsWord = { active: false, toggle: () => true, pointer: () => ({ ended: false }) };
	for (const [name, send] of Object.entries(events)) {
		const emulator = createEmulator({ typist: typist(), capsWord });
		for (const at of [undefined, '5', NaN, Infinity])
			assert.throws(() => send(emulator, at), {
				name: 'TypeError',
				message: 'emulator: a time is required'
			});
		send(emulator, 20);
		send(emulator, 20);
		assert.throws(() => send(emulator, 19), { message: 'emulator: time went back' }, name);
	}
});

// ============================
// ======= 3/ Layout ==========
// ============================

test('the layout reads the modifiers held and what the visitor’s own layout types', () => {
	const layout = typist();
	const k = keyboard({ typist: layout });
	k.press('KeyA', { key: 'é' });
	k.press('KeyA', { key: '𝕏', shift: 1, caps: true, option: true });
	k.press('F5', { key: 'F5', ctrl: true, alt: true, win: true });
	k.press('KeyA', { key: '' });
	k.press('KeyA');
	const all = Object.fromEntries(Object.keys(NO_MODIFIER).map((name) => [name, true]));
	assert.deepEqual(layout.asked, [
		{ code: 'KeyA', flags: NO_MODIFIER, native: 'é' },
		{
			code: 'KeyA',
			flags: { ...NO_MODIFIER, shift: true, caps: true, option: true },
			native: '𝕏'
		},
		{ code: 'F5', flags: { ...all, shift: false, caps: false, option: false }, native: undefined },
		{ code: 'KeyA', flags: NO_MODIFIER, native: undefined },
		{ code: 'KeyA', flags: NO_MODIFIER, native: undefined }
	]);
});

test('a pending accent is typed, then its key goes through', () => {
	const k = keyboard({ typist: typist({ Enter: typesAndPasses('^') }) });
	assert.deepEqual(k.press('Enter'), [insert('^'), pass('Enter')]);
});

test('a chord names its modifiers in one order, with the character the layout gives', () => {
	const k = keyboard({ typist: typist({ KeyC: chord('c') }) });
	assert.deepEqual(k.press('KeyC', { ctrl: true }), [
		{ op: 'shortcut', mods: ['ctrl'], char: 'c' }
	]);
	assert.deepEqual(k.press('KeyC', { shift: true, win: true, alt: true, ctrl: true }), [
		{ op: 'shortcut', mods: ['ctrl', 'alt', 'win', 'shift'], char: 'c' }
	]);
});

test('a key without text under Ctrl, Alt or Win is a chord on that key', () => {
	for (const name of ['ctrl', 'alt', 'win']) {
		const k = keyboard({});
		assert.deepEqual(k.press('Enter', { [name]: true }), [
			{ op: 'shortcut', mods: [name], char: null, code: 'Enter' }
		]);
	}
	assert.deepEqual(keyboard({}).press('Enter', { shift: true, option: true }), [pass('Enter')]);
});

test('without tap-hold a key that comes up does nothing', () => {
	const emulator = createEmulator({ typist: typist() });
	assert.deepEqual(emulator.keyup({ code: 'KeyA', at: 10 }), []);
	assert.deepEqual(emulator.tick(20), []);
});

// ============================
// ======= 4/ Tap-hold ========
// ============================

test('the engine hears each key by its name, after the time that passed', () => {
	const tapHold = { engine: engine(), names };
	const emulator = createEmulator({ typist: typist(), tapHold });
	emulator.keydown({ code: 'KeyA', at: 10 });
	emulator.keydown({ code: 'KeyA', at: 20, repeat: true });
	emulator.keyup({ code: 'KeyA', at: 30 });
	assert.deepEqual(emulator.tick(40), []);
	assert.deepEqual(tapHold.engine.processed, [
		{ type: 'down', key: 'k:KeyA', at: 10 },
		{ type: 'repeat', key: 'k:KeyA', at: 20 },
		{ type: 'up', key: 'k:KeyA', at: 30 }
	]);
	assert.deepEqual(tapHold.engine.ticks, [10, 20, 30, 40]);
});

test('what the time decides comes before the key', () => {
	const tapHold = {
		engine: engine({
			tick: [[{ type: 'down', key: 'k:KeyA' }]],
			process: [
				[
					{ type: 'repeat', key: 'k:KeyB' },
					{ type: 'up', key: 'k:KeyB' }
				]
			]
		}),
		names
	};
	const k = keyboard({ tapHold });
	assert.deepEqual(k.press('KeyB'), [insert('a'), insert('b')]);
});

test('a key the timer or a release puts down is pressed with no modifier of the hand', () => {
	const layout = typist();
	const down = [{ type: 'down', key: 'k:KeyA' }];
	const tapHold = { engine: engine({ process: [[], down], tick: [[], [], down] }), names };
	const emulator = createEmulator({ typist: layout, tapHold });
	emulator.keydown({ code: 'KeyA', at: 10, shift: true, key: 'A' });
	assert.deepEqual(emulator.keyup({ code: 'KeyA', at: 20 }), [insert('a')]);
	assert.deepEqual(emulator.tick(30), [insert('a')]);
	const bare = { code: 'KeyA', flags: {}, native: undefined };
	assert.deepEqual(layout.asked, [bare, bare]);
});

test('a hold puts its modifier on the keys pressed under it, until it is released', () => {
	const roles = { shift: 'shift', ctrl: 'ctrl', alt: 'alt', alt_gr: 'option', win: 'win' };
	for (const [role, flag] of Object.entries(roles)) {
		const layout = typist();
		const letter = [{ type: 'down', key: 'k:KeyA' }];
		const tapHold = {
			engine: engine({
				process: [
					[{ type: 'down', key: `m:${role}` }],
					letter,
					[{ type: 'up', key: `m:${role}` }],
					letter
				]
			}),
			names
		};
		const k = keyboard({ typist: layout, tapHold });
		assert.deepEqual(k.press('CapsLock'), [], 'a modifier alone types nothing');
		for (const code of ['KeyA', 'CapsLock', 'KeyA']) k.press(code);
		assert.deepEqual(
			layout.asked.map(({ flags }) => flags),
			[{ ...NO_MODIFIER, [flag]: true }, NO_MODIFIER],
			role
		);
	}
});

test('a text the engine types goes through the rules, on no physical key', () => {
	const seen = recorder();
	const tapHold = { engine: engine({ process: [[{ type: 'text', text: 'ok' }]] }), names };
	const k = keyboard({ tapHold, recorder: seen });
	assert.deepEqual(k.press('KeyA'), [insert('o'), insert('k')]);
	assert.deepEqual(seen.events[0], { kind: 'char', at: 100, code: null, text: 'o' });
});

test('an event of a type the emulator does not know shows nothing', () => {
	const unknown = ['armed', 'toString'].map((type) => ({ type, key: 'k:KeyA' }));
	const tapHold = { engine: engine({ process: [unknown] }), names };
	assert.deepEqual(keyboard({ tapHold }).press('KeyA'), []);
});

test('an action is shown, not run', () => {
	const tapHold = {
		engine: engine({
			process: [[{ type: 'action', action: 'copy' }], [{ type: 'action', action: 'caps_word' }]]
		}),
		names
	};
	const k = keyboard({ tapHold, capsWord: undefined });
	assert.deepEqual(k.press('KeyA'), [{ op: 'action', action: 'copy' }]);
	assert.deepEqual(k.press('KeyA'), [{ op: 'action', action: 'caps_word' }], 'no session here');
});

test('the CapsWord action switches the session, any other leaves it', () => {
	const toggled = [];
	const capsWord = {
		active: false,
		toggle(at) {
			toggled.push(at);
			return true;
		}
	};
	const tapHold = {
		engine: engine({
			process: [[{ type: 'action', action: 'copy' }], [{ type: 'action', action: 'caps_word' }]]
		}),
		names
	};
	const k = keyboard({ tapHold, capsWord });
	assert.deepEqual(k.press('KeyA'), [{ op: 'action', action: 'copy' }]);
	assert.deepEqual(k.press('KeyA'), [{ op: 'caps_word', active: true, reason: null }]);
	assert.deepEqual(toggled, [110]);
});

// ============================
// ======= 5/ Layer ===========
// ============================

const ENTER_LAYER = [{ type: 'layer', layer: 'nav', active: true }];
const LEAVE_LAYER = [{ type: 'layer', layer: 'nav', active: false }];
const WORD_LEFT = {
	emulation: 'text',
	chords: [{ key: 'ArrowLeft', mods: ['ctrl'] }, { key: 'Home' }]
};

test('a layer is entered and left with its hold, and the page is told', () => {
	const nav = navigation({});
	const tapHold = { engine: engine({ process: [ENTER_LAYER, LEAVE_LAYER] }), names };
	const { emulator, press } = keyboard({ tapHold, nav });
	assert.equal(emulator.layer, null);
	assert.deepEqual(press('AltLeft'), [{ op: 'layer', layer: 'nav', active: true }]);
	assert.equal(emulator.layer, 'nav');
	assert.deepEqual(press('AltLeft'), [{ op: 'layer', layer: 'nav', active: false }]);
	assert.equal(emulator.layer, null);
	assert.deepEqual(nav.log, ['enter', 'leave']);
});

test('a layer without a navigation layer is only told, and the layout types on', () => {
	const tapHold = {
		engine: engine({
			process: [
				ENTER_LAYER,
				[{ type: 'down', key: 'k:KeyA' }],
				[{ type: 'layer_key', key: 'k:KeyA', edge: 'down' }],
				LEAVE_LAYER
			]
		}),
		names
	};
	const k = keyboard({ tapHold });
	assert.deepEqual(k.press('AltLeft'), [{ op: 'layer', layer: 'nav', active: true }]);
	assert.deepEqual(k.press('KeyA'), [insert('a')]);
	assert.deepEqual(k.press('KeyA'), []);
	assert.deepEqual(k.press('AltLeft'), [{ op: 'layer', layer: 'nav', active: false }]);
});

test('a key of the layer moves the caret, and the typed buffer is forgotten', () => {
	const nav = navigation({ KeyJ: WORD_LEFT });
	const letter = [{ type: 'down', key: 'k:KeyA' }];
	const tapHold = {
		engine: engine({
			process: [letter, ENTER_LAYER, [{ type: 'down', key: 'k:KeyJ' }], letter]
		}),
		names
	};
	const { emulator, press } = keyboard({ tapHold, nav });
	press('KeyA');
	assert.equal(emulator.buffer, 'a');
	press('AltLeft');
	assert.deepEqual(press('KeyJ'), [
		{ op: 'key', key: 'ArrowLeft', mods: ['ctrl'] },
		{ op: 'key', key: 'Home', mods: [] }
	]);
	assert.equal(emulator.buffer, '');
	assert.deepEqual(press('KeyA'), [insert('a')], 'a key the layer lacks types');
	assert.deepEqual(nav.log, ['enter', 'KeyJ', 'KeyA']);
});

test('outside the layer the navigation layer is asked nothing', () => {
	const nav = navigation({ KeyJ: WORD_LEFT });
	assert.deepEqual(keyboard({ nav }).press('KeyJ'), [insert('j')]);
	assert.deepEqual(nav.log, []);
});

test('a key the engine sends to the layer acts as it goes down only', () => {
	const nav = navigation({ KeyJ: WORD_LEFT });
	const key = (code, edge) => [{ type: 'layer_key', key: `k:${code}`, edge }];
	const tapHold = {
		engine: engine({ process: [key('KeyJ', 'down'), key('KeyJ', 'up'), key('KeyA', 'down')] }),
		names
	};
	const k = keyboard({ tapHold, nav });
	assert.equal(k.press('KeyJ').length, 2);
	assert.deepEqual(k.press('KeyJ'), []);
	assert.deepEqual(k.press('KeyA'), [], 'a key the layer lacks does nothing');
	assert.deepEqual(nav.log, ['KeyJ', 'KeyA']);
});

test('what the layer cannot do in a page is announced, by its own name or its canonical one', () => {
	const nav = navigation({
		KeyV: { emulation: 'announce', action: 'volume_up', canonical: 'volume', labelKey: 'a.volume' },
		KeyW: { emulation: 'announce', canonical: 'window', labelKey: 'a.window' },
		KeyN: { emulation: 'none', action: 'nothing' }
	});
	const down = (code) => [{ type: 'down', key: `k:${code}` }];
	const tapHold = {
		engine: engine({
			process: [down('KeyA'), ENTER_LAYER, down('KeyV'), down('KeyW'), down('KeyN')]
		}),
		names
	};
	const { emulator, press } = keyboard({ tapHold, nav });
	press('KeyA');
	press('AltLeft');
	assert.deepEqual(press('KeyV'), [{ op: 'action', action: 'volume_up', labelKey: 'a.volume' }]);
	assert.deepEqual(press('KeyW'), [{ op: 'action', action: 'window', labelKey: 'a.window' }]);
	assert.deepEqual(press('KeyN'), []);
	assert.equal(emulator.buffer, 'a', 'the caret did not move');
});

// ============================
// ======= 6/ CapsWord ========
// ============================

test('CapsWord is switched from a menu, and refused without a session', () => {
	const answers = [true, false];
	const capsWord = { active: false, toggle: () => answers.shift() };
	const emulator = createEmulator({ typist: typist(), capsWord });
	assert.deepEqual(emulator.toggleCapsWord(10), [{ op: 'caps_word', active: true, reason: null }]);
	assert.deepEqual(emulator.toggleCapsWord(10), [{ op: 'caps_word', active: false, reason: null }]);
	assert.throws(() => createEmulator({ typist: typist() }).toggleCapsWord(10), {
		message: 'emulator: no CapsWord session'
	});
});

test('the timer ends an idle CapsWord, and leaves one that is off alone', () => {
	const ticks = [];
	const capsWord = {
		active: true,
		tick(at) {
			ticks.push(at);
			return { ended: at === 30, reason: 'timeout' };
		}
	};
	const emulator = createEmulator({ typist: typist(), capsWord });
	assert.deepEqual(emulator.tick(20), []);
	assert.deepEqual(emulator.tick(30), [{ op: 'caps_word', active: false, reason: 'timeout' }]);
	capsWord.active = false;
	assert.deepEqual(emulator.tick(40), []);
	assert.deepEqual(ticks, [20, 30]);
});

test('the timer reaches the recorder', () => {
	const seen = recorder();
	createEmulator({ typist: typist(), recorder: seen }).tick(20);
	assert.deepEqual(seen.ticks, [20]);
});

// ============================
// ======= 7/ Pointer, reset ==
// ============================

test('a click forgets what was typed, tells the engine and may end CapsWord', () => {
	const layout = typist();
	const kinds = [];
	const capsWord = {
		active: false,
		pointer(kind) {
			kinds.push(kind);
			return { ended: true, reason: 'pointer' };
		}
	};
	const rules = typography();
	const tapHold = {
		engine: engine({ process: [[{ type: 'down', key: 'k:KeyA' }]] }),
		names
	};
	const { emulator, press } = keyboard({
		typist: layout,
		capsWord,
		tapHold,
		typography: rules,
		hotstrings: { matcher: matcher({}) }
	});
	press('KeyA');
	assert.deepEqual(emulator.pointer('left_click', 200), [
		{ op: 'caps_word', active: false, reason: 'pointer' }
	]);
	assert.equal(emulator.buffer, '');
	assert.deepEqual([layout.resets, tapHold.engine.active, rules.engine.forgets], [1, 1, 1]);
	assert.deepEqual(kinds, ['left_click']);
	assert.deepEqual(createEmulator({ typist: typist() }).pointer(null, 5), []);
});

test('after a click the next character does not open a word; in a new field it does', () => {
	const rules = typography();
	const layout = typist();
	const k = keyboard({ typist: layout, typography: rules });
	k.type('a');
	k.emulator.pointer(null, 100);
	k.type('b');
	k.emulator.reset();
	assert.equal(k.emulator.buffer, '');
	assert.equal(layout.resets, 2, 'a pending dead key is dropped each time');
	k.type('c');
	assert.deepEqual(rules.engine.asked, [
		['a', '', true],
		['b', '', false],
		['c', '', true]
	]);
});
