// packages/layout/keyviz/tests/common/unit/mutation_keylayout_keycodes.test.js

/**
 * The macOS key codes against Apple's kVK_* constants (HIToolbox, Events.h),
 * retyped here in the header's own order and hexadecimal, so that a wrong pair
 * in the source cannot agree with this list by copy.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { CONVENTIONS, LAYOUT_CODES } from '../../../src/common/index.js';
import { macCodeTable } from '../../../src/common/keycodes.js';

// kVK_ANSI_*, then kVK_Space and kVK_JIS_*, without the two swapped keys.
const APPLE = [
	[0x00, 'KeyA'],
	[0x01, 'KeyS'],
	[0x02, 'KeyD'],
	[0x03, 'KeyF'],
	[0x04, 'KeyH'],
	[0x05, 'KeyG'],
	[0x06, 'KeyZ'],
	[0x07, 'KeyX'],
	[0x08, 'KeyC'],
	[0x09, 'KeyV'],
	[0x0b, 'KeyB'],
	[0x0c, 'KeyQ'],
	[0x0d, 'KeyW'],
	[0x0e, 'KeyE'],
	[0x0f, 'KeyR'],
	[0x10, 'KeyY'],
	[0x11, 'KeyT'],
	[0x12, 'Digit1'],
	[0x13, 'Digit2'],
	[0x14, 'Digit3'],
	[0x15, 'Digit4'],
	[0x16, 'Digit6'],
	[0x17, 'Digit5'],
	[0x18, 'Equal'],
	[0x19, 'Digit9'],
	[0x1a, 'Digit7'],
	[0x1b, 'Minus'],
	[0x1c, 'Digit8'],
	[0x1d, 'Digit0'],
	[0x1e, 'BracketRight'],
	[0x1f, 'KeyO'],
	[0x20, 'KeyU'],
	[0x21, 'BracketLeft'],
	[0x22, 'KeyI'],
	[0x23, 'KeyP'],
	[0x25, 'KeyL'],
	[0x26, 'KeyJ'],
	[0x27, 'Quote'],
	[0x28, 'KeyK'],
	[0x29, 'Semicolon'],
	[0x2a, 'Backslash'],
	[0x2b, 'Comma'],
	[0x2c, 'Slash'],
	[0x2d, 'KeyN'],
	[0x2e, 'KeyM'],
	[0x2f, 'Period'],
	[0x31, 'Space'],
	[0x5d, 'IntlYen'],
	[0x5e, 'IntlRo'],
	[0x5f, 'NumpadComma']
];

// kVK_ISO_Section and kVK_ANSI_Grave, the two an ISO file numbers the other way.
const SECTION = 0x0a;
const GRAVE = 0x32;

const sorted = (entries) => [...entries].sort(([a], [b]) => a - b);

test('each convention maps every Apple key code to its W3C code', () => {
	assert.deepEqual(
		sorted(macCodeTable('ansi')),
		sorted([...APPLE, [GRAVE, 'Backquote'], [SECTION, 'IntlBackslash']])
	);
	assert.deepEqual(
		sorted(macCodeTable('iso')),
		sorted([...APPLE, [SECTION, 'Backquote'], [GRAVE, 'IntlBackslash']])
	);
});

test('the public lists name both conventions and every key once', () => {
	assert.deepEqual([...CONVENTIONS].sort(), ['ansi', 'iso']);
	assert.deepEqual(
		[...LAYOUT_CODES].sort(),
		[...APPLE.map(([, code]) => code), 'Backquote', 'IntlBackslash'].sort()
	);
});

test('an unknown convention is refused and named', () => {
	for (const convention of ['jis', 'toString', undefined])
		assert.throws(() => macCodeTable(convention), {
			message: `keyviz: unknown key code convention « ${convention} »`
		});
});
