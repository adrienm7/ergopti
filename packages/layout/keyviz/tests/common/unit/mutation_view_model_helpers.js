// packages/layout/keyviz/tests/common/unit/mutation_view_model_helpers.js

/**
 * The view model on hand-built layouts and boards, so that each rule shows on
 * its own: labels, which layer feeds a slot, remapped, hidden and filtered
 * keys, keycaps and merged legends, tap-hold pairs, latched modifiers, what a
 * key is called, and the refusal of a customization that would draw wrong.
 */

import assert from 'node:assert/strict';
import { buildViewModel } from '../../../src/common/index.js';

export const text = (value) => ({ kind: 'text', text: value });

export const dead = (state, terminator) => ({ kind: 'dead', state, terminator });

export const control = (value) => ({ kind: 'control', text: value });

const ALL_SLOTS = { base: 'base', shift: 'shift', option: 'option', shift_option: 'shift_option' };

/** A layout whose keys are given as {code: {slot: cell}}. */
export const layout = (keys, extra = {}) => ({
	name: 'Mini',
	combinations: ALL_SLOTS,
	deadKeys: {},
	keys,
	...extra
});

/** A board of unit keys in a row, each {id, ...fields}; the id is also the code. */
export const board = (...keys) => ({
	id: 'row',
	name: 'Row',
	family: 'ortholinear',
	keys: keys.map((key, index) => ({ code: key.id, x: index, y: 0, ...key }))
});

export const A = 'KeyA';

export const B = 'KeyB';

export const PLAIN = layout({
	[A]: { base: text('a'), shift: text('A') },
	[B]: { base: text('b'), shift: text('B') }
});

export const AB = board({ id: A }, { id: B });

export const shown = (view, id) => view.keys.find((key) => key.id === id);

export const one = (cells, options, key = {}) =>
	buildViewModel(layout({ [A]: cells }), board({ id: A, ...key }), options).keys[0];

export const legends = (key) => key.legends.map((entry) => [entry.slot, entry.text]);

export const build = (options) => buildViewModel(PLAIN, AB, options);

// ====================================
// ===== 8) Modifiers and toggles =====
// ====================================

export const modifiers = (...keys) => board(...keys.map(([id, legend]) => ({ id, legend })));

// =====================================
// ===== 9) Refused customizations =====
// =====================================

export const refused = (custom, pattern) =>
	assert.throws(() => build({ keys: { [A]: custom } }), pattern, JSON.stringify(custom));

export const accepted = (custom) =>
	assert.doesNotThrow(() => build({ keys: { [A]: custom } }), JSON.stringify(custom));
