// packages/layout/keyviz/tests/common/unit/mutation_panels.test.js

/**
 * ==============================================================================
 * MODULE: Panels Tests
 * DESCRIPTION:
 * The magnifier's layer line and place, and what the legend under the board
 * holds: the space mark of a text typed with its space, and nothing at all for
 * a board with nothing to explain.
 * ==============================================================================
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { DEFAULT_LABELS, renderKeyLegend, renderMagnifier } from '../../../src/common/index.js';

const view = (keys = []) => ({ labels: DEFAULT_LABELS, slots: [], keys });
const entry = (more) => ({ kind: 'text', slot: 'base', text: 'a', ...more });
const magnified = (more) => renderMagnifier(view(), { legends: [entry(more)] }, () => null);

/** The layer line of a magnifier cell, or null when it has none. */
const layerOf = (markup) => /keyviz-mag-layer">([^<]*)</.exec(markup)?.[1] ?? null;

test('a cell names its layer, and the layer merged into it', () => {
	const { shift, option } = DEFAULT_LABELS.layers;
	assert.equal(layerOf(magnified({})), null);
	assert.equal(
		layerOf(magnified({ layer: 'shift', mergedLayer: 'option' })),
		`${shift}, ${option}`
	);
	assert.equal(layerOf(magnified({ mergedLayer: 'option' })), option);
	assert.equal(layerOf(magnified({ mergedLayer: 'extra' })), 'extra');
});

test('a cell outside the four slots takes its span, else the whole width', () => {
	assert.ok(magnified({ slot: 'single', span: 'left' }).includes('keyviz-mag-span-left '));
	assert.ok(magnified({ slot: 'single' }).includes('keyviz-mag-wide '));
});

test('a text typed with its space explains the space mark', () => {
	const keys = [{ classes: [], legends: [entry({ text: '«⍽' })] }];
	const markup = renderKeyLegend(view(keys));
	assert.ok(
		markup.includes(
			'<div class="keyviz-legend-item"><span class="keyviz-legend-mark" aria-hidden="true">⍽</span>' +
				`<span>${DEFAULT_LABELS.legendSpace}</span></div>`
		),
		markup
	);
});

test('a board with nothing to explain has no legend, unless it has colors', () => {
	assert.equal(renderKeyLegend(view()), '');
	const colors = { title: 'Heat', items: [{ classes: ['keyviz-heat-1'], label: 'low' }] };
	assert.ok(renderKeyLegend(view(), { colors }).includes('Heat'));
});

test('the cap of the legend has its four places, empty where no layer is shown', () => {
	const slots = [
		{ slot: 'base', layer: 'base' },
		{ slot: 'shift', layer: 'extra' }
	];
	const markup = renderKeyLegend({ ...view(), slots });
	const places = [...markup.matchAll(/keyviz-legend-slot[^>]*>([^<]*)</g)].map(([, text]) => text);
	// Top left, top right, bottom left, bottom right; a layer without a name keeps its id.
	assert.deepEqual(places, ['extra', '', DEFAULT_LABELS.layers.base, '']);
	assert.equal(renderKeyLegend({ ...view(), slots: slots.slice(0, 1) }), '');
});
