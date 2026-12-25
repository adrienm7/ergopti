// packages/features/emulator/tests/web/unit/emulator_layer.test.js

/**
 * ==============================================================================
 * MODULE: Emulator Layer Tests
 * DESCRIPTION:
 * What a held layer does: the page is told as it is entered and left, its keys
 * move the caret or are announced, and the layout types what the layer lacks.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { engine, keyboard, names } from './parts.js';

const insert = (text) => ({ op: 'insert', text });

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
