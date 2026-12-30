// packages/layout/keyviz/tests/common/unit/layers.test.js

/**
 * The layer state behind the keys, the selector and Escape: modifiers latch
 * and combine as on a keyboard, a dead key opens and closes, a combination
 * the layout lacks is refused, and the state round-trips through one string.
 * Also the look the view model and renderer give it: duplicated legends drawn
 * once, latched modifiers pressed, upright legends on rotated keys, a framed
 * drawing, legends that fit, and the legend and magnifier panels.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import {
	INITIAL_LAYER_STATE,
	TYPE_SCALE,
	buildViewModel,
	codePoints,
	deadPanelText,
	fitLegend,
	getGeometry,
	layerStateChoices,
	layerStateId,
	layerStateOptions,
	mergeLabels,
	nextLayerState,
	parseKeylayout,
	parseLayerStateId,
	renderKeyLegend,
	renderMagnifier,
	renderSvg
} from '../../../src/common/index.js';

const AZERTY = parseKeylayout(
	fs.readFileSync(new URL('./fixtures/azerty_mini.keylayout', import.meta.url), 'utf8'),
	{ convention: 'iso' }
);
const ERGOL = parseKeylayout(
	fs.readFileSync(new URL('./fixtures/ergol.keylayout', import.meta.url), 'utf8'),
	{ convention: 'ansi' }
);
const ISO = getGeometry('iso');
const keyOf = (view, id) => view.keys.find((key) => key.id === id);
const step = (state, action, overlays) => nextLayerState(AZERTY, state, action, overlays);

test('Shift and AltGr latch, combine and release', () => {
	const shift = step(INITIAL_LAYER_STATE, { modifier: 'shift' });
	assert.deepEqual(shift, { layer: 'shift', deadKey: null });
	const both = step(shift, { modifier: 'option' });
	assert.equal(both.layer, 'shift_option', 'Shift then AltGr is Shift AltGr');
	assert.equal(step(both, { modifier: 'shift' }).layer, 'option', 'releasing Shift keeps AltGr');
	assert.deepEqual(
		step(shift, { modifier: 'shift' }),
		INITIAL_LAYER_STATE,
		'a second click releases'
	);
	assert.deepEqual(step(both, { modifier: 'command' }), { layer: 'command', deadKey: null });
	assert.deepEqual(step({ layer: 'base', deadKey: null }, { modifier: 'shift' }), {
		layer: 'shift',
		deadKey: null,
		view: 'base'
	});
	assert.deepEqual(
		step({ layer: 'shift', deadKey: null }, { modifier: 'shift' }),
		INITIAL_LAYER_STATE
	);
	assert.throws(() => step(shift, { modifier: 'hyper' }), /unknown modifier/);
});

test('a dead key opens, Shift keeps it, another modifier or Escape closes it', () => {
	const open = step(INITIAL_LAYER_STATE, { deadKey: 'circumflex' });
	assert.deepEqual(open, { layer: 'all', deadKey: 'circumflex' });
	assert.deepEqual(step(open, { deadKey: 'circumflex' }), INITIAL_LAYER_STATE);
	const shifted = step(open, { modifier: 'shift' });
	assert.deepEqual(shifted, { layer: 'shift', deadKey: 'circumflex' });
	assert.equal(step(shifted, { modifier: 'option' }).deadKey, null);
	assert.deepEqual(step(shifted, { escape: true }), INITIAL_LAYER_STATE);
	assert.equal(step(INITIAL_LAYER_STATE, { escape: true }), INITIAL_LAYER_STATE, 'nothing to undo');
	const unknown = step(INITIAL_LAYER_STATE, { deadKey: 'tilde' });
	assert.equal(unknown, INITIAL_LAYER_STATE, 'a dead key the layout lacks is refused');
});

test('an overlay layer latches only where the board offers it', () => {
	assert.equal(step(INITIAL_LAYER_STATE, { modifier: 'layer' }), INITIAL_LAYER_STATE);
	const nav = { name: 'Nav', keys: {} };
	const on = step(INITIAL_LAYER_STATE, { modifier: 'layer' }, { layer: nav });
	assert.deepEqual(on, { layer: 'layer', deadKey: null });
	assert.equal(layerStateOptions(on, { layer: nav }).overlay, nav);
	assert.equal(step(on, { modifier: 'shift' }, { layer: nav }).layer, 'shift');
});

test('a page offers several overlays, each selected by its own id', () => {
	const nav = { name: 'Nav', keys: {} };
	const comma = { name: 'Comma', keys: { KeyA: { symbol: 'ja', name: 'ja' } } };
	const overlays = { layer: nav, comma };
	const picked = step(INITIAL_LAYER_STATE, { select: { layer: 'comma', deadKey: null } }, overlays);
	assert.deepEqual(picked, { layer: 'comma', deadKey: null });
	assert.equal(layerStateOptions(picked, overlays).overlay, comma);
	assert.equal(
		step(INITIAL_LAYER_STATE, { select: { layer: 'comma', deadKey: null } }, { layer: nav }),
		INITIAL_LAYER_STATE,
		'an overlay the board does not offer is refused'
	);
	assert.equal(
		step(INITIAL_LAYER_STATE, { select: { layer: 'comma', deadKey: 'circumflex' } }, overlays),
		INITIAL_LAYER_STATE,
		'an overlay takes no dead key'
	);
	const choices = layerStateChoices(AZERTY, mergeLabels(), overlays, (text) => text);
	const ids = choices.map((choice) => choice.id);
	assert.ok(ids.indexOf('layer') < ids.indexOf('comma'), 'overlays keep the page order');
	assert.equal(choices.find((choice) => choice.id === 'comma').label, 'Comma');
});

test('a layer state draws as view options and round-trips through a string', () => {
	assert.equal(layerStateOptions({ layer: 'option', deadKey: null }).single, 'option');
	assert.equal(layerStateOptions({ layer: 'base', deadKey: null }).single, 'base');
	assert.equal(layerStateOptions({ layer: '', deadKey: null }).single, '', 'no layer is made up');
	assert.deepEqual(layerStateOptions({ layer: 'all', deadKey: 'circumflex' }).slots, [
		'base',
		'shift'
	]);
	for (const state of [
		INITIAL_LAYER_STATE,
		{ layer: 'shift_option', deadKey: null },
		{ layer: 'all', deadKey: 'circumflex' },
		{ layer: 'shift', deadKey: 'circumflex' }
	])
		assert.deepEqual(parseLayerStateId(layerStateId(state)), state);
	const choices = layerStateChoices(AZERTY, mergeLabels(), {}, (text) => text).map(
		(choice) => choice.id
	);
	assert.deepEqual(choices.slice(0, 3), ['all', 'base', 'shift']);
	assert.ok(choices.includes('dead:circumflex'));
	assert.ok(!choices.includes('layer'), 'no overlay offered');
});

test('latched modifier keys say they are pressed', () => {
	const view = buildViewModel(AZERTY, ISO, {
		layerState: { layer: 'shift_option', deadKey: null }
	});
	for (const id of ['ShiftLeft', 'ShiftRight', 'AltRight']) {
		assert.equal(keyOf(view, id).active, true, id);
		assert.ok(keyOf(view, id).classes.includes('keyviz-pressed'), id);
	}
	assert.equal(keyOf(view, 'ControlLeft').active, false);
	assert.equal(keyOf(view, 'ControlLeft').modifier, 'command');
	const svg = renderSvg(view);
	assert.match(
		svg,
		/data-key-id="ShiftLeft"[^>]*><g class="keyviz-button"[^>]*aria-pressed="true"/
	);
	assert.match(
		svg,
		/data-key-id="ControlLeft"[^>]*><g class="keyviz-button"[^>]*aria-pressed="false"/
	);
	const tapHold = buildViewModel(AZERTY, ISO, {
		keys: { CapsLock: { tap: 'enter', hold: 'control' } },
		layerState: { layer: 'command', deadKey: null }
	});
	assert.equal(keyOf(tapHold, 'CapsLock').active, true, 'a key that holds Ctrl latches Ctrl');
	assert.equal(keyOf(buildViewModel(AZERTY, ISO), 'ShiftLeft').toggle, undefined);
});

test('two slots typing the same are drawn once, the key still names both', () => {
	const view = buildViewModel(ERGOL, ISO);
	const digit = keyOf(view, 'Digit1');
	const same = digit.legends.filter((entry) => entry.text === digit.legends[0].text);
	assert.equal(same.length, 1, 'no repeated legend');
	const merged = view.keys.find((key) => key.legends.some((entry) => entry.mergedLayer));
	assert.ok(merged, 'Ergo-L has keys whose Shift output equals the base one');
	const entry = merged.legends.find((candidate) => candidate.mergedLayer);
	const layers = mergeLabels().layers;
	assert.ok(merged.name.includes(`${layers[entry.mergedLayer]} ${entry.text}`), merged.name);
});

test('the drawing frames every key and keeps rotated legends upright', () => {
	const view = buildViewModel(AZERTY, getGeometry('ergodox'));
	const svg = renderSvg(view);
	const [x, y, width, height] = /viewBox="([^"]+)"/.exec(svg)[1].split(' ').map(Number);
	assert.ok(x < 0 && y < 0, 'a margin before the first key');
	assert.ok(x + width > view.geometry.width * 60, 'room after the rightmost key');
	assert.ok(y + height > view.geometry.height * 60);
	const rotated = view.keys.find((key) => key.r && key.legends.length);
	assert.ok(rotated, 'the ErgoDox thumbs are rotated');
	const group = svg.slice(svg.indexOf(`data-key-id="${rotated.id}"`));
	assert.match(
		group.slice(0, group.indexOf('</g></g>')),
		new RegExp(`<text [^>]*transform="rotate\\(${-rotated.r} `),
		'its legends turn back'
	);
});

test('legends take the type scale and shrink to fit, never overflowing', () => {
	const unit = 60;
	const short = fitLegend({ slot: 'single', kind: 'text', text: 'a' }, 40, unit);
	assert.equal(short.size, TYPE_SCALE.single * unit);
	assert.equal(short.length, null);
	const slot = fitLegend({ slot: 'base', kind: 'text', text: 'a' }, 20, unit);
	assert.ok(slot.size < short.size, 'slot legends are smaller than a lone character');
	// A per ten thousand sign, 1.75 em wide in DejaVu Sans, once left its key.
	const wide = fitLegend({ slot: 'shift_option', kind: 'text', text: '‱' }, 20, unit);
	assert.ok(wide.length !== null || wide.size * 1.75 <= 20, 'a wide sign stays in its room');
	const long = fitLegend({ slot: 'single', kind: 'function', text: 'CapsWord' }, 40, unit);
	assert.ok(long.size < TYPE_SCALE.word * unit, 'a long word shrinks');
	const huge = fitLegend(
		{ slot: 'single', kind: 'caption', text: 'A very long caption text' },
		30,
		unit
	);
	assert.equal(huge.size, TYPE_SCALE.minimum * unit);
	assert.equal(huge.length, 30, 'below the minimum size the text is squeezed to its room');
	const caption = fitLegend({ slot: 'single', kind: 'caption', text: 'Ergopti v2.2' }, 600, unit);
	assert.equal(caption.size, TYPE_SCALE.single * unit, 'a caption takes the main legend size');
	const svg = renderSvg(buildViewModel(AZERTY, ISO));
	assert.doesNotMatch(svg, /font-size="(NaN|0)"/);
	assert.match(svg, /dominant-baseline="central"/, 'legends are centred on their point');
	assert.match(svg, /class="keyviz-shadow"/);
	assert.match(svg, /class="keyviz-top"/);
});

test('empty keys and dead keys are told apart', () => {
	const view = buildViewModel(AZERTY, ISO, { remap: { KeyE: null } });
	assert.ok(keyOf(view, 'KeyE').classes.includes('keyviz-blank'));
	const svg = renderSvg(view);
	assert.match(svg, /data-key-id="BracketLeft"[^]*?class="keyviz-dead-hatch"/);
	const legend = renderKeyLegend(view, { colors: 'fingers' });
	assert.match(legend, /Dead key: click it/);
	assert.match(legend, /Key that types nothing/);
	assert.match(legend, /The finger that types the key/);
	assert.match(legend, /keyviz-hand-right keyviz-finger-thumb/);
	assert.match(legend, />Shift<\/span>/, 'the slot diagram names each layer');
	assert.match(
		legend,
		/^<details class="keyviz-key-legend"><summary>How to read this keyboard<\/summary>/,
		'folded by default'
	);
	assert.match(renderKeyLegend(view, { open: true }), /^<details class="keyviz-key-legend" open>/);
	const steps = renderKeyLegend(view, {
		colors: {
			title: 'Heat',
			items: [
				{ classes: ['heat-0'], label: 'Rare' },
				{ classes: ['heat-1'], label: '' }
			]
		}
	});
	assert.match(steps, /keyviz-swatch heat-0/);
	assert.match(steps, />Rare</);
});

test('the magnifier shows each character with its layer, code point and name', () => {
	const view = buildViewModel(AZERTY, ISO);
	const e = keyOf(view, 'KeyE');
	const html = renderMagnifier(view, e, (text) => (text === '€' ? 'EURO SIGN' : null));
	assert.match(html, /keyviz-mag-grid/);
	assert.match(html, /keyviz-mag-bottom-right[^]*?€[^]*?AltGr[^]*?EURO SIGN · U\+20AC/);
	assert.match(html, /keyviz-mag-top-left[^]*?E[^]*?Shift[^]*?U\+0045/);
	assert.match(html, /Finger: middle left/);
	assert.equal(codePoints(' €'), 'U+202F U+20AC');
	const dead = renderMagnifier(view, keyOf(view, 'BracketLeft'), () => null);
	assert.match(dead, /dead key · U\+/);
});

test('an open dead key has a caption', () => {
	const view = buildViewModel(AZERTY, ISO, { deadKey: 'circumflex' });
	assert.equal(deadPanelText(view), 'Dead key ^: what each key gives after it');
	assert.equal(deadPanelText(buildViewModel(AZERTY, ISO)), '');
});

test('on an Apple keyboard Command alone opens the Command layer, and both Options AltGr’s', () => {
	for (const id of ['apple_iso', 'apple_ansi', 'apple_iso_keypad', 'apple_ansi_keypad']) {
		const view = buildViewModel(AZERTY, getGeometry(id));
		const modifiers = (codes) => codes.map((code) => keyOf(view, code).modifier);
		assert.deepEqual(modifiers(['MetaLeft', 'MetaRight']), ['command', 'command'], id);
		assert.deepEqual(modifiers(['AltLeft', 'AltRight']), ['option', 'option'], id);
		assert.equal(keyOf(view, 'ControlLeft').modifier, null, id);
		assert.equal(keyOf(view, 'AltRight').finger, 'thumb', `${id}: the right Option is AltGr`);
	}
});
