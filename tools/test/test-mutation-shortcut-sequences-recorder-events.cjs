// tools/test/test-mutation-shortcut-sequences-recorder-events.cjs

/**
 * ==============================================================================
 * MODULE: Shortcut Sequence Recorder, Each Key Event
 * DESCRIPTION:
 * Feeds the page recorder single key events and checks what it answers to each,
 * which key names which step, how a release of two modifiers is told from a
 * chord, and the trigger the steps make at their limits.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
	CORE_FILES,
	RECORDER_FILE,
	sandboxOf,
	plain
} = require('./support/shortcut-sequences-page.cjs');

const { Recorder } = sandboxOf([...CORE_FILES, RECORDER_FILE]).ShortcutSequenceRecorder;

const make = (changes = {}) => new Recorder({ platform: 'linux', doubleWindowMs: 300, ...changes });

/** A key event; `held` names the modifiers down (ctrl, shift, alt, meta). */
const event = (key, code, held = [], extra = {}) => ({
	key,
	code,
	ctrlKey: held.includes('ctrl'),
	shiftKey: held.includes('shift'),
	altKey: held.includes('alt'),
	metaKey: held.includes('meta'),
	repeat: false,
	...extra
});
const down = (recorder, key, code, held, at = 0, extra = {}) =>
	plain(recorder.keyDown(event(key, code, held, extra), at));
const up = (recorder, key, code, held, at = 0) => plain(recorder.keyUp(event(key, code, held), at));
const result = (recorder) => plain(recorder.result());
const IGNORED = { ignored: true };

test('a letter or digit is the step the layout types, whatever its code', () => {
	const recorder = make();
	assert.deepEqual(down(recorder, 'Z', 'KeyW'), { step: 'z' });
	assert.deepEqual(down(recorder, '7', 'KeyQ'), { step: '7' });
	assert.deepEqual(plain(recorder.steps), ['z', '7']);
});

test('a key that types no letter or digit is named by its physical code', () => {
	const cases = [
		[' ', 'Space', 'space'],
		['Enter', 'Enter', 'enter'],
		['Enter', 'NumpadEnter', 'enter'],
		[':', 'Period', 'period'],
		['?', 'Comma', 'comma'],
		['"', 'Quote', 'quote'],
		['CapsLock', 'CapsLock', 'capslock'],
		['~', 'Backquote', 'sc029'],
		['˚', 'KeyK', 'k'],
		['!', 'Digit1', '1'],
		['é', 'Digit2', '2']
	];
	for (const [key, code, step] of cases)
		assert.deepEqual(down(make(), key, code), { step }, `${key} ${code}`);
});

test('a key that names nothing is ignored', () => {
	for (const [key, code] of [
		['F5', 'F5'],
		['Tab', 'Tab'],
		['Dead', 'BracketLeft'],
		['ab', 'NumpadKeyA'],
		['Numpad', 'DigitX'],
		['x2', 'AltDigit3']
	])
		assert.deepEqual(down(make(), key, code), IGNORED, `${key} ${code}`);
	assert.deepEqual(plain(make().keyDown({ key: 'Unidentified' }, 0)), IGNORED);
});

test('the modifiers held are written in the order of the slot grammar', () => {
	const recorder = make();
	assert.deepEqual(down(recorder, 'k', 'KeyK', ['shift', 'meta', 'alt', 'ctrl']), {
		step: 'primary_alt_meta_shift_k'
	});
});

test('Control and Meta play the roles of the platform', () => {
	const step = (platform, held) => down(make({ platform }), 'k', 'KeyK', held).step;
	assert.equal(step('linux', ['ctrl']), 'primary_k');
	assert.equal(step('windows', ['meta']), 'meta_k');
	assert.equal(step('linux', ['meta']), 'meta_k');
	assert.equal(step('macos', ['meta']), 'primary_k');
	assert.equal(step('macos', ['ctrl']), 'secondary_k');
});

test('AltGr is neither Alt nor, where Ctrl commands, Control', () => {
	const altGr = { getModifierState: (name) => name === 'AltGraph' };
	const press = (platform) => down(make({ platform }), 'e', 'KeyE', ['ctrl', 'alt'], 0, altGr).step;
	assert.equal(press('windows'), 'e');
	assert.equal(press('macos'), 'secondary_e');
});

test('Alt and Meta tapped alone are their own steps', () => {
	for (const [key, code, platform, step] of [
		['Alt', 'AltLeft', 'linux', 'alt'],
		['Meta', 'MetaLeft', 'windows', 'meta'],
		['OS', 'OSLeft', 'linux', 'meta'],
		['Meta', 'MetaLeft', 'macos', 'primary'],
		['Control', 'ControlLeft', 'macos', 'secondary'],
		['Shift', 'ShiftLeft', 'macos', 'shift']
	]) {
		const recorder = make({ platform });
		assert.deepEqual(down(recorder, key, code, []), IGNORED, `${key} down`);
		assert.deepEqual(up(recorder, key, code, []), { step }, `${key} on ${platform}`);
	}
});

test('a repeat is ignored, Escape cancels and nothing follows it', () => {
	const recorder = make();
	assert.deepEqual(down(recorder, 'k', 'KeyK', [], 0, { repeat: true }), IGNORED);
	down(recorder, 'Control', 'ControlLeft', ['ctrl']);
	assert.deepEqual(down(recorder, 'Escape', 'Escape', ['ctrl']), { cancelled: true });
	assert.deepEqual(down(recorder, 'k', 'KeyK', ['ctrl']), IGNORED);
	assert.deepEqual(up(recorder, 'Control', 'ControlLeft'), IGNORED);
	assert.deepEqual(plain(recorder.steps), []);
	assert.deepEqual(result(recorder), { refusal: 'cancelled' });
});

test('releasing a letter, or a modifier never pressed here, adds no step', () => {
	const recorder = make();
	assert.deepEqual(up(recorder, 'k', 'KeyK'), IGNORED);
	down(recorder, 'Control', 'ControlLeft', ['ctrl']);
	assert.deepEqual(up(recorder, 'Shift', 'ShiftLeft', ['ctrl']), IGNORED);
	assert.deepEqual(plain(recorder.steps), []);
});

test('a modifier released after a key, or under another one, is no tap', () => {
	const recorder = make();
	down(recorder, 'Control', 'ControlLeft', ['ctrl']);
	down(recorder, 'k', 'KeyK', ['ctrl']);
	assert.deepEqual(up(recorder, 'Control', 'ControlLeft'), IGNORED);
	down(recorder, 'Control', 'ControlLeft', ['ctrl']);
	down(recorder, 'Alt', 'AltLeft', ['ctrl', 'alt']);
	assert.deepEqual(up(recorder, 'Control', 'ControlLeft', ['alt']), IGNORED);
	assert.deepEqual(up(recorder, 'Alt', 'AltLeft'), IGNORED);
	assert.deepEqual(plain(recorder.steps), ['primary_k']);
});

test('two release keys let go together are told only once both are up', () => {
	const recorder = make();
	down(recorder, 'Control', 'ControlLeft', ['ctrl']);
	down(recorder, 'Shift', 'ShiftRight', ['ctrl', 'shift']);
	assert.deepEqual(up(recorder, 'Control', 'ControlLeft', ['shift']), IGNORED);
	assert.deepEqual(up(recorder, 'Shift', 'ShiftRight'), { released: true });
	assert.deepEqual(result(recorder), {
		trigger: 'release-left_ctrl-right_shift',
		kind: 'release',
		steps: ['left_ctrl', 'right_shift']
	});
});

/** Presses and releases Ctrl and left Shift together. */
function both(recorder) {
	down(recorder, 'Control', 'ControlLeft', ['ctrl']);
	down(recorder, 'Shift', 'ShiftLeft', ['ctrl', 'shift']);
	up(recorder, 'Control', 'ControlLeft', ['shift']);
	return up(recorder, 'Shift', 'ShiftLeft');
}

test('an earlier chord of other keys does not spoil a release', () => {
	const recorder = make();
	down(recorder, 'Control', 'ControlLeft', ['ctrl']);
	down(recorder, 'Alt', 'AltLeft', ['ctrl', 'alt']);
	up(recorder, 'Control', 'ControlLeft', ['alt']);
	up(recorder, 'Alt', 'AltLeft');
	assert.deepEqual(both(recorder), { released: true });
});

test('a key pressed with the two modifiers makes it no release', () => {
	const recorder = make();
	down(recorder, 'Control', 'ControlLeft', ['ctrl']);
	down(recorder, 'Shift', 'ShiftLeft', ['ctrl', 'shift']);
	down(recorder, 'F5', 'F5', ['ctrl', 'shift']);
	up(recorder, 'Control', 'ControlLeft', ['shift']);
	assert.deepEqual(up(recorder, 'Shift', 'ShiftLeft'), IGNORED);
	assert.deepEqual(result(recorder), { refusal: 'empty' });
});

test('after a step has been read, two modifiers are no release', () => {
	const recorder = make();
	down(recorder, 'k', 'KeyK', []);
	assert.deepEqual(both(recorder), IGNORED);
	assert.deepEqual(result(recorder), { refusal: 'one_step' });
});

test('four different steps are kept, a fifth says it is full', () => {
	const recorder = make();
	for (const letter of 'abcd') down(recorder, letter, 'Key' + letter.toUpperCase());
	assert.deepEqual(down(recorder, 'e', 'KeyE'), { full: true });
	assert.deepEqual(plain(recorder.steps), ['a', 'b', 'c', 'd']);
});

test('one step repeated counts up to five taps, then is full', () => {
	const recorder = make();
	for (let tap = 0; tap < 5; tap++)
		assert.deepEqual(down(recorder, 'k', 'KeyK', ['ctrl'], tap * 10), { step: 'primary_k' });
	assert.deepEqual(down(recorder, 'k', 'KeyK', ['ctrl'], 60), { full: true });
	assert.equal(result(recorder).count, 5);
});

test('the double tap window includes its last millisecond', () => {
	const twice = (gap) => {
		const recorder = make();
		down(recorder, 'k', 'KeyK', ['ctrl'], 1000);
		down(recorder, 'k', 'KeyK', ['ctrl'], 1000 + gap);
		return result(recorder).trigger;
	};
	assert.equal(twice(300), 'double-primary_k');
	assert.equal(twice(301), 'seq-primary_k-primary_k');
});

test('a bare key tapped twice is no double tap', () => {
	const recorder = make();
	down(recorder, 'k', 'KeyK', []);
	down(recorder, 'k', 'KeyK', [], 10);
	assert.deepEqual(result(recorder), { refusal: 'invalid' });
});

test('only a first step that is the leader is written with its token', () => {
	const recorder = make({ leader: 'alt_space' });
	down(recorder, 'k', 'KeyK', ['ctrl']);
	down(recorder, 's', 'KeyS', [], 100);
	assert.deepEqual(result(recorder), {
		trigger: 'seq-primary_k-s',
		kind: 'sequence',
		steps: ['primary_k', 's']
	});
});

test('the window must be a whole positive number, one millisecond included', () => {
	assert.ok(make({ doubleWindowMs: 1 }));
	for (const doubleWindowMs of [0, -5, 1.5, '300', undefined])
		assert.throws(
			() => make({ doubleWindowMs }),
			/shortcut sequence recorder: doubleWindowMs must be a positive whole number/
		);
});

test('an unknown platform is named in the refusal', () => {
	assert.throws(
		() => make({ platform: 'beos' }),
		/^Error: shortcut sequence recorder: unknown platform beos$/
	);
	assert.throws(() => make({ platform: 'toString' }), /unknown platform toString/);
});

test('the recorder refuses to load without the core', () => {
	assert.throws(
		() => sandboxOf([RECORDER_FILE]),
		/shortcut sequence recorder: load the shortcut sequence core first/
	);
});
