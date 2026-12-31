// tools/test/tools-codegen/h-l/layer-vocabulary.test.cjs

/**
 * ==============================================================================
 * MODULE: Layer Vocabulary Behavior
 * DESCRIPTION:
 * Holds the flat tables of layer-vocabulary.cjs, which the phone keyboards read,
 * to what the reference loader of the layer files resolves.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const { RECOMMENDED_PATH, layerVocabulary } = require('../../../lib/layouts/layer-vocabulary.cjs');
const {
	formatResolution,
	loadContext,
	loadLayers
} = require('../../../lib/layouts/keymap-layers.cjs');

/** A layer file with one key on one action. */
const layerOf = (action) =>
	`[_meta]\nschema_version = 1\n\n[layers.nav.all]\n"KeyA" = "${action}"\n`;

test('each action does on each system what the reference loader resolves', () => {
	const { platforms, actions } = layerVocabulary();
	assert.ok(actions.length > 0);
	for (const { id, does, repeats, reason } of actions)
		platforms.forEach((platform, at) => {
			const { errors, layers } = loadLayers(layerOf(id), platform, loadContext());
			if (does[at] === '') {
				assert.equal(errors[0].reason_key, reason, `${id} on ${platform}`);
				return;
			}
			// No action is written with « primary »: its keys are those the loader gives.
			const wanted = does[at] + (repeats && does[at] !== 'none' ? '@repeat' : '');
			assert.equal(formatResolution(layers.nav.KeyA), wanted, `${id} on ${platform}`);
		});
});

test('every key and every modifier of the advised layer is one of the vocabulary', () => {
	const { platforms, primary, order, keys } = layerVocabulary();
	const codes = new Set(keys.map(({ code }) => code));
	const { layers } = loadLayers(fs.readFileSync(RECOMMENDED_PATH, 'utf8'), 'linux', loadContext());
	for (const code of Object.keys(layers.nav)) assert.ok(codes.has(code), code);
	assert.equal(primary.length, platforms.length);
	for (const modifier of primary) assert.ok(order.includes(modifier), modifier);
});
