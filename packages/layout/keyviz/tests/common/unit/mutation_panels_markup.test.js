// packages/layout/keyviz/tests/common/unit/mutation_panels_markup.test.js

/**
 * ==============================================================================
 * MODULE: Panels Markup Tests
 * DESCRIPTION:
 * The whole markup of the magnifier and of the legend under the board, on
 * hand-built views: which cell carries a layer line, a detail or a place, the
 * sentence of an empty key, and each block of the legend with its swatches.
 * ==============================================================================
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { DEFAULT_LABELS, renderKeyLegend, renderMagnifier } from '../../../src/common/index.js';

const labels = DEFAULT_LABELS;
const view = (keys = [], slots = []) => ({ labels, slots, keys });
const entry = (more) => ({ kind: 'text', slot: 'base', text: 'a', ...more });
const magnify = (legends, more = {}) => renderMagnifier(view(), { legends, ...more }, () => null);

const cap = (cells, grid = ' keyviz-mag-grid') =>
	`<div class="keyviz-mag-cap${grid}">${cells}</div>`;
const cell = (place, kind, char, layer = null, name = null) =>
	`<div class="keyviz-mag-cell keyviz-mag-${place} keyviz-kind-${kind}">` +
	`<span class="keyviz-mag-char">${char}</span>` +
	(layer === null ? '' : `<span class="keyviz-mag-layer">${layer}</span>`) +
	(name === null ? '' : `<span class="keyviz-mag-name">${name}</span>`) +
	'</div>';

test('the four slots sit in their corners, each under its layer', () => {
	const corners = {
		shift: 'top-left',
		shift_option: 'top-right',
		base: 'bottom-left',
		option: 'bottom-right'
	};
	for (const [slot, place] of Object.entries(corners))
		assert.equal(
			magnify([entry({ slot, layer: slot })]),
			cap(cell(place, 'text', 'a', labels.layers[slot]))
		);
});

test('a tap and a hold are named by their gesture, on the whole width', () => {
	for (const slot of ['tap', 'hold'])
		assert.equal(
			magnify([entry({ slot, kind: 'function', layer: 'base', name: 'Ctrl' })]),
			cap(cell('wide', 'function', 'a', labels[slot], 'Ctrl'), '')
		);
});

test('a function, an overlay, a caption and an action belong to no layer', () => {
	for (const kind of ['function', 'overlay', 'caption', 'action'])
		assert.equal(
			magnify([entry({ slot: 'single', kind, layer: 'shift', name: 'a' })]),
			cap(cell('wide', kind, 'a'), '')
		);
});

test('a name is detailed only when it says more than the key shows', () => {
	const single = (more) => magnify([entry({ slot: 'single', kind: 'function', ...more })]);
	assert.equal(single({ name: 'a' }), cap(cell('wide', 'function', 'a'), ''));
	assert.equal(single({}), cap(cell('wide', 'function', 'a'), ''));
	assert.equal(single({ name: 'Tab' }), cap(cell('wide', 'function', 'a', null, 'Tab'), ''));
});

test('a key with no legend says it types nothing, and names its finger if given', () => {
	const nothing = cap(
		`<div class="keyviz-mag-cell keyviz-mag-wide"><span class="keyviz-mag-name">${labels.legendEmpty}</span></div>`,
		''
	);
	assert.equal(magnify([]), nothing);
	assert.equal(
		magnify([], { description: 'left index' }),
		`${nothing}<p class="keyviz-mag-finger">left index</p>`
	);
});

const swatch = (classes, inner = '') =>
	`<span class="keyviz-swatch ${classes}" aria-hidden="true">` +
	'<svg viewBox="0 0 24 24" focusable="false"><rect class="keyviz-cap" x="1" y="1" width="22" height="22" rx="4"/>' +
	`${inner}</svg></span>`;
const legend = (parts, colors = '', open = '') =>
	`<details class="keyviz-key-legend"${open}><summary>${labels.legendToggle}</summary>` +
	`<p class="keyviz-legend-title">${labels.legendTitle}</p>` +
	`<div class="keyviz-legend-items">${parts}</div>${colors}</details>`;
const colorList = (title, items) =>
	`<p class="keyviz-legend-title">${title}</p><ul class="keyviz-legend-colors">${items}</ul>`;
const key = (more = {}) => ({ classes: [], legends: [], ...more });
const slotOf = (slot) => ({ slot, layer: slot });

test('the slot diagram reads the cap corner by corner, a missing slot left blank', () => {
	const slotSpan = (place, text) =>
		`<span class="keyviz-legend-slot keyviz-mag-${place}">${text}</span>`;
	const diagram = (corners) =>
		`<div class="keyviz-legend-item"><span class="keyviz-legend-cap">${corners}</span>` +
		`<span>${labels.legendSlots}</span></div>`;
	const { base, shift, option, shift_option } = labels.layers;
	const all = ['base', 'shift', 'option', 'shift_option'].map(slotOf);
	assert.equal(
		renderKeyLegend(view([], all)),
		legend(
			diagram(
				slotSpan('top-left', shift) +
					slotSpan('top-right', shift_option) +
					slotSpan('bottom-left', base) +
					slotSpan('bottom-right', option)
			)
		)
	);
	assert.equal(
		renderKeyLegend(view([], all.slice(0, 2))),
		legend(
			diagram(
				slotSpan('top-left', shift) +
					slotSpan('top-right', '') +
					slotSpan('bottom-left', base) +
					slotSpan('bottom-right', '')
			)
		)
	);
});

test('a view of one slot draws no slot diagram', () => {
	assert.equal(renderKeyLegend(view([], [slotOf('base')])), '');
});

test('dead and empty keys are explained with a swatch drawn like them', () => {
	const hatch =
		'<path class="keyviz-dead-hatch" stroke-width="3.5" d="M 3 11 L 11 3 M 3 21 L 21 3 M 13 21 L 21 13"/>';
	assert.equal(
		renderKeyLegend(view([key({ deadState: 'circumflex' })]), { open: true }),
		legend(
			`<div class="keyviz-legend-item">${swatch('keyviz-dead keyviz-dead-hatched', hatch)}` +
				`<span>${labels.legendDead}</span></div>`,
			'',
			' open'
		)
	);
	assert.equal(
		renderKeyLegend(view([key({ classes: ['keyviz-blank'] })])),
		legend(
			`<div class="keyviz-legend-item">${swatch('keyviz-blank')}<span>${labels.legendEmpty}</span></div>`
		)
	);
});

test('only the space marks of a text typed with its space are explained', () => {
	const mark = (char) =>
		`<div class="keyviz-legend-item"><span class="keyviz-legend-mark" aria-hidden="true">${char}</span>` +
		`<span>${labels.legendSpace}</span></div>`;
	const typed = (...legends) => renderKeyLegend(view([key({ legends })]));
	assert.equal(typed(entry({ text: 'a⍽' })), legend(mark('⍽')));
	assert.equal(typed(entry({ text: '␣b' })), legend(mark('␣')));
	// A space bar shows the sign alone, and a word of another kind is no typed text.
	assert.equal(typed(entry({ text: '␣' })), '');
	assert.equal(typed(entry({ kind: 'function', text: '␣␣' })), '');
	assert.equal(typed(entry({ text: 'ab' })), '');
});

test('the finger colors show both hands, each in the finger tint', () => {
	const items = Object.entries(labels.fingers)
		.map(
			([finger, name]) =>
				`<li class="keyviz-legend-item">${swatch(`keyviz-hand-left keyviz-finger-${finger}`)}` +
				`${swatch(`keyviz-hand-right keyviz-finger-${finger}`)}<span>${name}</span></li>`
		)
		.join('');
	assert.equal(
		renderKeyLegend(view(), { colors: 'fingers' }),
		legend('', colorList(labels.fingersTitle, items))
	);
});

test('a color scale labels only the steps that have a label', () => {
	const colors = {
		title: 'Heat',
		items: [
			{ classes: ['keyviz-heat-1'], label: 'low' },
			{ classes: ['keyviz-heat-2'], label: '' }
		]
	};
	assert.equal(
		renderKeyLegend(view(), { colors }),
		legend(
			'',
			colorList(
				'Heat',
				`<li class="keyviz-legend-item">${swatch('keyviz-heat-1')}<span>low</span></li>` +
					`<li class="keyviz-legend-item keyviz-legend-step">${swatch('keyviz-heat-2')}</li>`
			)
		)
	);
});

test('the cells of a key and the blocks of the legend follow one another', () => {
	assert.equal(
		magnify([entry({ layer: 'base' }), entry({ slot: 'shift', layer: 'shift' })]),
		cap(
			cell('bottom-left', 'text', 'a', labels.layers.base) +
				cell('top-left', 'text', 'a', labels.layers.shift)
		)
	);
	const both = renderKeyLegend(
		view([key({ deadState: 'circumflex' }), key({ classes: ['keyviz-blank'] })])
	);
	assert.ok(
		both.includes(`${labels.legendDead}</span></div><div class="keyviz-legend-item">`),
		both
	);
});
