// packages/layout/keyviz/tests/common/unit/mutation_layers.test.js

/**
 * The layer state rules on a small hand-built layout: which modifiers combine,
 * what a selector offers and names, what a state draws and how it is stored as
 * one string.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
	INITIAL_LAYER_STATE,
	MODIFIERS,
	MODIFIER_LEGENDS,
	layerModifiers,
	layerStateAvailable,
	layerStateChoices,
	layerStateId,
	layerStateOptions,
	mergeLabels,
	nextLayerState,
	parseLayerStateId
} from '../../../src/common/index.js';

const dead = (state, terminator) => ({ kind: 'dead', state, terminator });
const text = (value) => ({ kind: 'text', text: value });

const COMBINATIONS = Object.fromEntries(
	[
		'base',
		'shift',
		'option',
		'shift_option',
		'caps',
		'command',
		'caps_shift',
		'caps_option',
		'caps_shift_option'
	].map((id) => [id, `map_${id}`])
);

const MODEL = {
	combinations: COMBINATIONS,
	deadKeys: { grave: {}, acute: {} },
	keys: {
		KeyA: { map_base: text('a'), map_shift: dead('grave', '`') },
		KeyB: { map_base: dead('acute', '´'), map_shift: dead('grave', 'other') }
	}
};

const state = (layer, deadKey = null) => ({ layer, deadKey });
const step = (from, action, overlays) => nextLayerState(MODEL, from, action, overlays);

test('the modifiers latch in one order and each functional key latches its own', () => {
	assert.deepEqual(MODIFIERS, ['caps', 'shift', 'option', 'command', 'layer']);
	assert.deepEqual(MODIFIER_LEGENDS, {
		caps_lock: 'caps',
		shift: 'shift',
		alt_graph: 'option',
		option: 'option',
		command: 'command',
		control: 'command',
		layer: 'layer'
	});
	assert.ok(Object.isFrozen(MODIFIERS));
	assert.ok(Object.isFrozen(MODIFIER_LEGENDS));
	assert.ok(Object.isFrozen(INITIAL_LAYER_STATE));
	assert.deepEqual(INITIAL_LAYER_STATE, { layer: 'all', deadKey: null });
});

test('the modifiers latched in a layer are its combining parts, or itself', () => {
	assert.deepEqual(layerModifiers('all'), []);
	assert.deepEqual(layerModifiers('base'), []);
	assert.deepEqual(layerModifiers('command'), ['command']);
	assert.deepEqual(layerModifiers('layer'), ['layer']);
	assert.deepEqual(layerModifiers('caps_shift_option'), ['caps', 'shift', 'option']);
	assert.deepEqual(layerModifiers('comma'), [], 'an overlay latches nothing');
});

test('Caps Lock, Shift and AltGr stack in one order whatever the click order', () => {
	const one = step(INITIAL_LAYER_STATE, { modifier: 'option' });
	const two = step(one, { modifier: 'shift' });
	const three = step(two, { modifier: 'caps' });
	assert.equal(three.layer, 'caps_shift_option');
	assert.equal(step(three, { modifier: 'option' }).layer, 'caps_shift');
	assert.equal(step(three, { modifier: 'caps' }).layer, 'shift_option');
});

test('Command stands alone: it latches from anything and releases to everything', () => {
	const command = step(state('shift_option'), { modifier: 'command' });
	assert.deepEqual(command, state('command'));
	assert.deepEqual(step(command, { modifier: 'command' }), state('all'));
	assert.deepEqual(step(command, { modifier: 'shift' }), state('shift'), 'Command is dropped');
});

test('a modifier latched from the base view remembers it, one latched elsewhere not', () => {
	const fromBase = (layer) => ({ ...state(layer), view: 'base' });
	assert.deepEqual(step(state('base'), { modifier: 'shift' }), fromBase('shift'));
	assert.deepEqual(step(state('base'), { modifier: 'option' }), fromBase('option'));
	assert.deepEqual(step(state('option'), { modifier: 'option' }), state('all'));
});

test('a layout without a combination refuses it and keeps the very state', () => {
	const poor = { combinations: { base: 'b', shift: 's' }, deadKeys: {}, keys: {} };
	const from = state('shift');
	assert.equal(nextLayerState(poor, from, { modifier: 'option' }), from);
});

test('the views are always available, a dead key only when the layout has it', () => {
	const bare = { combinations: {}, deadKeys: { grave: {} }, keys: {} };
	assert.ok(layerStateAvailable(bare, state('all')));
	assert.ok(layerStateAvailable(bare, state('base')));
	assert.ok(layerStateAvailable(bare, state('all', 'grave')));
	assert.ok(!layerStateAvailable(bare, state('all', 'acute')));
	assert.ok(!layerStateAvailable(bare, state('all', 'toString')));
	assert.ok(!layerStateAvailable(bare, state('shift')));
	assert.ok(!layerStateAvailable(bare, state('toString')));
});

test('an overlay is drawn only when the board offers it, and never with a dead key', () => {
	assert.ok(!layerStateAvailable(MODEL, state('layer')));
	assert.ok(layerStateAvailable(MODEL, state('layer'), { layer: null }));
	assert.ok(!layerStateAvailable(MODEL, state('layer', 'grave'), { layer: null }));
	assert.ok(layerStateAvailable(MODEL, state('comma'), { comma: {} }));
	assert.ok(!layerStateAvailable(MODEL, state('toString'), {}));
	// « layer » is no combination of a layout, even one that lists it.
	const odd = { ...MODEL, combinations: { layer: 'x' } };
	assert.ok(!layerStateAvailable(odd, state('layer')));
});

test('Escape goes back from anything that is open, and only then', () => {
	assert.equal(step(state('base'), { escape: true }), INITIAL_LAYER_STATE);
	assert.equal(step(state('all', 'grave'), { escape: true }), INITIAL_LAYER_STATE);
	assert.equal(step(state('shift', 'grave'), { escape: true }), INITIAL_LAYER_STATE);
	const rest = state('all');
	assert.equal(step(rest, { escape: true }), rest);
});

test('opening another dead key replaces the open one and shows every slot', () => {
	assert.deepEqual(step(state('shift', 'grave'), { deadKey: 'acute' }), state('all', 'acute'));
	assert.deepEqual(step(state('shift', 'grave'), { deadKey: 'grave' }), INITIAL_LAYER_STATE);
});

test('only Shift keeps an open dead key', () => {
	const open = state('all', 'grave');
	assert.deepEqual(step(open, { modifier: 'shift' }), state('shift', 'grave'));
	assert.deepEqual(step(open, { modifier: 'option' }), state('option'));
	assert.deepEqual(step(open, { modifier: 'caps' }), state('caps'));
	assert.deepEqual(step(open, { modifier: 'command' }), state('command'));
});

test('an action that is none of them is an error', () => {
	assert.throws(() => step(state('all'), {}), /keyviz: unknown layer action/);
	assert.throws(() => step(state('all'), { modifier: 'hyper' }), /unknown modifier « hyper »/);
});

test('a state draws one layer, the slots, or an overlay', () => {
	const nav = { name: 'Nav', keys: {} };
	const all = layerStateOptions(state('all'));
	assert.deepEqual(
		[all.single, all.slots, all.overlay, all.deadKey],
		[undefined, undefined, undefined, null]
	);
	const open = state('all', 'grave');
	const options = layerStateOptions(open);
	assert.deepEqual(options.slots, ['base', 'shift']);
	assert.equal(options.single, undefined);
	assert.equal(options.deadKey, 'grave');
	assert.equal(options.layerState, open);
	const shifted = layerStateOptions(state('shift', 'grave'));
	assert.equal(shifted.single, 'shift');
	assert.equal(shifted.slots, undefined);
	assert.equal(layerStateOptions(state('base')).single, 'base');
	assert.equal(
		layerStateOptions(parseLayerStateId('')).single,
		'',
		'no name is not the base layer'
	);
	const picked = layerStateOptions(state('comma'), { comma: nav });
	assert.equal(picked.overlay, nav);
	assert.equal(picked.single, undefined);
	const empty = layerStateOptions(state('comma'), { comma: null });
	assert.equal(empty.overlay, undefined);
	assert.equal(empty.single, undefined, 'an offered overlay is never a single layer');
	const missing = layerStateOptions(state('layer'));
	assert.equal(missing.overlay, undefined);
	assert.equal(missing.single, undefined);
});

test('a state is one string, and the string gives the state back', () => {
	assert.equal(layerStateId(state('shift')), 'shift');
	assert.equal(layerStateId(state('all', 'grave')), 'dead:grave');
	assert.equal(layerStateId(state('shift', 'grave')), 'dead:grave+shift');
	assert.deepEqual(parseLayerStateId('shift_option'), state('shift_option'));
	assert.deepEqual(parseLayerStateId('dead:grave'), state('all', 'grave'));
	assert.deepEqual(parseLayerStateId('dead:grave+shift'), state('shift', 'grave'));
});

test('a selector offers every view, combination, overlay and dead key, in words', () => {
	const overlays = { layer: null, comma: { name: 'Virgule' }, star: {} };
	const labels = mergeLabels({ layers: { star: 'Étoile' } });
	const choices = layerStateChoices(MODEL, labels, overlays, (legend) => `<${legend}>`);
	assert.deepEqual(choices, [
		{ id: 'all', label: 'All layers', state: INITIAL_LAYER_STATE },
		{ id: 'base', label: 'Base', state: state('base') },
		{ id: 'shift', label: 'Shift', state: state('shift') },
		{ id: 'option', label: 'AltGr', state: state('option') },
		{ id: 'shift_option', label: 'Shift AltGr', state: state('shift_option') },
		{ id: 'caps', label: 'Caps Lock', state: state('caps') },
		{ id: 'command', label: 'Command', state: state('command') },
		{ id: 'layer', label: 'Layer', state: state('layer') },
		{ id: 'comma', label: 'Virgule', state: state('comma') },
		{ id: 'star', label: 'Étoile', state: state('star') },
		{ id: 'dead:grave', label: 'Dead key <`>', state: state('all', 'grave') },
		{ id: 'dead:acute', label: 'Dead key <´>', state: state('all', 'acute') }
	]);
});

test('a combination that only repeats a layer already offered is left out', () => {
	const model = {
		combinations: { base: 'm0', shift: 'm1', option: 'm0', shift_option: 'm1', command: 'm2' },
		deadKeys: {},
		keys: {}
	};
	const labels = { allLayers: 'A', layers: { base: 'B' }, deadKeyChoice: 'D' };
	const choices = layerStateChoices(model, labels, undefined, String);
	assert.deepEqual(
		choices.map((choice) => [choice.id, choice.label]),
		[
			['all', 'A'],
			['base', 'B'],
			['shift', 'shift'],
			['command', 'command']
		],
		'and a layer with no word is named by its id'
	);
});

test('an overlay with no word of its own is named by its id', () => {
	const model = { combinations: {}, deadKeys: {}, keys: {} };
	const choices = layerStateChoices(model, mergeLabels(), { comma: null }, String);
	assert.equal(choices.at(-1).label, 'comma');
});
