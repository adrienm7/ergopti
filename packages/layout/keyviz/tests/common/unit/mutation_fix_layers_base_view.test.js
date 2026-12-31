// packages/layout/keyviz/tests/common/unit/mutation_fix_layers_base_view.test.js

/**
 * ==============================================================================
 * MODULE: Base View Return Regression
 * DESCRIPTION:
 * Modifiers latched from the base view return to it once all are released. They
 * returned to every slot, because the state forgot the view they started from.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import {
	INITIAL_LAYER_STATE,
	layerStateId,
	nextLayerState,
	parseKeylayout,
	parseLayerStateId
} from '../../../src/common/index.js';

const AZERTY = parseKeylayout(
	fs.readFileSync(new URL('./fixtures/azerty_mini.keylayout', import.meta.url), 'utf8'),
	{ convention: 'iso' }
);
const BASE = Object.freeze({ layer: 'base', deadKey: null });

/** The state after clicking modifiers one after the other. */
const click = (state, ...modifiers) =>
	modifiers.reduce((from, modifier) => nextLayerState(AZERTY, from, { modifier }), state);

test('every path of modifiers from the base view returns to it', () => {
	for (const path of [
		['shift', 'shift'],
		['shift', 'option', 'shift', 'option'],
		['shift', 'option', 'option', 'shift'],
		['command', 'command'],
		['command', 'shift', 'shift']
	])
		assert.deepEqual(click(BASE, ...path), BASE, path.join(' then '));
});

test('modifiers started elsewhere return to every slot', () => {
	assert.deepEqual(click(INITIAL_LAYER_STATE, 'shift', 'shift'), INITIAL_LAYER_STATE);
});

test('a picked state forgets the base view', () => {
	const shift = click(BASE, 'shift');
	assert.equal(layerStateId(shift), 'shift', 'the id is that of the layer alone');
	const picked = nextLayerState(AZERTY, shift, { select: parseLayerStateId('shift') });
	assert.deepEqual(click(picked, 'shift'), INITIAL_LAYER_STATE);
});

test('Escape releases what was pressed on the base view, then leaves it', () => {
	const escape = (state) => nextLayerState(AZERTY, state, { escape: true });
	assert.deepEqual(escape(click(BASE, 'shift')), BASE);
	assert.deepEqual(escape(BASE), INITIAL_LAYER_STATE);
	assert.deepEqual(escape(click(INITIAL_LAYER_STATE, 'shift')), INITIAL_LAYER_STATE);
});

test('a dead key pressed on the base view shows what it gives alone, and closes back to it', () => {
	const [deadKey] = Object.keys(AZERTY.deadKeys);
	const press = (state) => nextLayerState(AZERTY, state, { deadKey });
	assert.deepEqual(press(BASE), { layer: 'base', deadKey });
	assert.deepEqual(press(click(BASE, 'shift')), { layer: 'base', deadKey });
	assert.deepEqual(press(press(BASE)), BASE);
	assert.deepEqual(press(INITIAL_LAYER_STATE), { layer: 'all', deadKey });
	assert.deepEqual(press(press(INITIAL_LAYER_STATE)), INITIAL_LAYER_STATE);
});
