// tools/test/tools-codegen/h-l/layer-editor-probe-messages.test.cjs

/**
 * ==============================================================================
 * MODULE: Layer Editor Data Codegen, Probe Refusals
 * DESCRIPTION:
 * A probe the layer loader rejects names what was being probed: the modifier,
 * or the kind of input.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');

/** The generator with a loader that rejects the bindings `rejects` picks. */
function generator(rejects) {
	const real = require('../../../lib/layouts/keymap-layers.cjs');
	return load('layouts/codegen-layer-editor-data-js.cjs', {
		modules: {
			'../../lib/layouts/keymap-layers.cjs': {
				...real,
				loadLayers: (text, os, ctx) =>
					rejects(text)
						? { ok: false, errors: [{ code: 'broken', detail: 'no' }] }
						: real.loadLayers(text, os, ctx)
			}
		}
	}).exports;
}

test('a modifier the loader rejects is named', () => {
	const gen = generator((text) => /^"KeyA" = "keystroke:ctrl\+KeyA"$/m.test(text));
	assert.throws(() => gen.buildData(), {
		message: 'modifier "ctrl": the probe binding is invalid (broken: no)'
	});
});

test('an input kind the loader rejects is named', () => {
	// The kinds are probed with `none` on a key of each, the actions on KeyA.
	const gen = generator((text) => /^"(?!KeyA")\w+" = "none"$/m.test(text));
	assert.throws(() => gen.buildData(), /^Error: input kind "\w+": the probe binding is invalid/);
});
