// tools/test/editor-package/emulation-holders.cjs

/**
 * ==============================================================================
 * MODULE: Layout Emulation Modifier Holder Tests
 * DESCRIPTION:
 * A modifier goes down with its first holder and up with its last: another
 * modifier's key does not hold it, a lock key is a toggle and holds nothing,
 * and two tap-holds on one built-in modifier send it once.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { loadEditorPackage } = require('../lib/layout-editor-package.cjs');

loadEditorPackage();
const Emulation = vm.runInThisContext('LayoutSourceEmulation');

const tapHold = (key, holdModifier) => ({
	key,
	tap: { text: 't' },
	hold_modifier: holdModifier,
	threshold_ms: 100
});
const custom = (id, mode, key) => ({ id, mode, keys: [key] });
const layer = (id) => ({
	id,
	selectors: [{ required: [id], optional: [] }],
	native: false,
	keys: { KeyA: { text: id } }
});
const model = Emulation.compile({
	format: Emulation.FORMAT,
	version: Emulation.VERSION,
	modifiers: [
		custom('one', 'held', 'F13'),
		custom('two', 'held', 'F14'),
		custom('latch', 'locked', 'Insert')
	],
	layers: [layer('one'), layer('two'), layer('latch')],
	shortcuts: [],
	tap_holds: [tapHold('Tab', 'shift'), tapHold('Enter', 'shift'), tapHold('Space', 'latch')],
	remaps: [],
	magic: {},
	dead_keys: {}
});

/** What a press of KeyA types, released at once. */
function typed(session, at) {
	const { actions } = Emulation.press(session, 'KeyA', [], at);
	Emulation.release(session, 'KeyA', at);
	return actions.map((action) => action.text).join('');
}

// Releasing one modifier's key while another's is down releases only the first.
let session = Emulation.newSession(model);
Emulation.press(session, 'F13', [], 0);
Emulation.press(session, 'F14', [], 0);
Emulation.release(session, 'F13', 0);
assert.equal(typed(session, 0), 'two');

// The lock key still down does not keep what a tap-hold lets go of.
session = Emulation.newSession(model);
Emulation.press(session, 'Insert', [], 0);
Emulation.press(session, 'Space', [], 0);
Emulation.tick(session, 200);
Emulation.release(session, 'Space', 250);
assert.equal(typed(session, 260), '');

// Two tap-holds on Shift: one down, and one up with the last release.
session = Emulation.newSession(model);
const down = [{ type: 'modifier', id: 'shift', down: true }];
Emulation.press(session, 'Tab', [], 0);
assert.deepEqual(Emulation.tick(session, 200), down);
Emulation.press(session, 'Enter', [], 210);
assert.deepEqual(Emulation.tick(session, 400), []);
assert.deepEqual(Emulation.release(session, 'Tab', 410).actions, []);
assert.deepEqual(Emulation.release(session, 'Enter', 420).actions, [
	{ type: 'modifier', id: 'shift', down: false }
]);

console.log('editor-package emulation-holders: OK');
