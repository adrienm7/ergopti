// packages/layout/keyviz/tests/common/unit/classic.test.js

/**
 * The classic look (LOOKS): Ergopti's first site drew one large character
 * centred on each key at 0.4 of a key, the other layers small in the corners,
 * Win and Option as words, a deeper key edge and shadows kept outside the
 * translucent keys; the contrast look keeps its slots and symbols.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import {
	CLASSIC_TYPE_SCALE,
	DRAWING,
	LOOKS,
	TYPE_SCALE,
	buildViewModel,
	getGeometry,
	legend,
	parseKeylayout,
	renderSvg
} from '../../../src/common/index.js';

const AZERTY = parseKeylayout(
	fs.readFileSync(new URL('./fixtures/azerty_mini.keylayout', import.meta.url), 'utf8'),
	{ convention: 'iso' }
);
const ISO = getGeometry('iso');

/** The markup of one key's group. */
function keyMarkup(svg, id) {
	const start = svg.indexOf(`data-key-id="${id}"`);
	assert.ok(start > 0, `key ${id} is drawn`);
	const end = svg.indexOf('<g class="keyviz-key', start);
	return svg.slice(start, end === -1 ? undefined : end);
}

/** The legends of one key's markup: their classes, size and text. */
function legendsOf(markup) {
	return [
		...markup.matchAll(
			/<text class="([^"]+)" x="[^"]+" y="[^"]+" font-size="([^"]+)"[^>]*>([^<]*)</g
		)
	].map(([, classes, size, text]) => ({ classes: classes.split(' '), size: Number(size), text }));
}

test('the looks are contrast (the default) and classic', () => {
	assert.deepEqual(LOOKS, ['contrast', 'classic']);
	assert.match(renderSvg(buildViewModel(AZERTY, ISO)), /class="keyviz [^"]*keyviz-look-contrast/);
	assert.throws(() => renderSvg(buildViewModel(AZERTY, ISO), { look: 'retro' }), /unknown look/);
	assert.throws(() => buildViewModel(AZERTY, ISO, { look: 'retro' }), /unknown look/);
});

test('the classic look spells Win, Option and a padlock, the contrast look its symbols', () => {
	assert.equal(legend('meta', {}, 'classic').symbol, 'Win');
	assert.equal(legend('option', {}, 'classic').symbol, 'Option');
	assert.equal(legend('caps_lock', {}, 'classic').symbol, '🔒');
	assert.equal(legend('meta').symbol, '⊞');
	assert.equal(
		legend('control', {}, 'classic').symbol,
		'Ctrl',
		'a legend without a classic spelling keeps its symbol'
	);
	const view = buildViewModel(AZERTY, ISO, { look: 'classic' });
	const meta = view.keys.find((key) => key.id === 'MetaLeft');
	assert.equal(meta.legends[0].text, 'Win');
	assert.equal(meta.name, 'Windows', 'the accessible name stays the word');
});

test('function keys carry keyviz-function, character keys do not', () => {
	const view = buildViewModel(AZERTY, ISO, { slots: ['base', 'shift'], keycap: true });
	const classes = (id) => view.keys.find((key) => key.id === id).classes;
	for (const id of ['Tab', 'CapsLock', 'ShiftLeft', 'Backspace', 'Enter', 'Space', 'ControlLeft'])
		assert.ok(classes(id).includes('keyviz-function'), `${id} is a function key`);
	assert.ok(!classes('KeyQ').includes('keyviz-function'));
});

test('the classic look centres the first layer at 0.4 of a key and puts the others in corners', () => {
	const view = buildViewModel(AZERTY, ISO, { slots: ['base', 'shift'], keycap: true });
	const svg = renderSvg(view, { look: 'classic' });
	assert.match(svg, /class="keyviz [^"]*keyviz-look-classic/);
	const unit = DRAWING.unit;
	// KeyQ types â and Â: the keycap merges them into the capital, centred.
	const [single] = legendsOf(keyMarkup(svg, 'KeyQ'));
	assert.ok(single.classes.includes('keyviz-slot-single'));
	assert.equal(single.size, Number((CLASSIC_TYPE_SCALE.single * unit).toFixed(3)));
	assert.equal(CLASSIC_TYPE_SCALE.single, 0.4);
	// A key with two different characters: base centred, Shift in the top-left corner.
	const twoLayers = view.keys.find(
		(key) => key.legends.length === 2 && key.legends.every((entry) => entry.kind === 'text')
	);
	assert.ok(twoLayers, 'the fixture has a key with two characters');
	const legends = legendsOf(keyMarkup(svg, twoLayers.id));
	const base = legends.find((entry) => entry.classes.includes('keyviz-slot-single'));
	const corner = legends.find((entry) => entry.classes.includes('keyviz-corner'));
	assert.ok(base && corner, 'one centred legend and one in a corner');
	assert.ok(corner.classes.includes('keyviz-slot-shift'));
	assert.ok(corner.size <= CLASSIC_TYPE_SCALE.corner * unit);
	assert.ok(corner.size < base.size, 'the corner legend is the smaller');
	// The contrast look keeps the slots: no corner, the slot size.
	const contrast = legendsOf(keyMarkup(renderSvg(view), twoLayers.id));
	assert.ok(contrast.every((entry) => !entry.classes.includes('keyviz-corner')));
	assert.ok(contrast.every((entry) => entry.size <= TYPE_SCALE.slot * unit));
});

test('the classic look sizes words and the space bar caption as its first site did', () => {
	const view = buildViewModel(AZERTY, ISO, {
		look: 'classic',
		keys: { Space: { caption: 'Ergopti v2.2' } }
	});
	const svg = renderSvg(view, { look: 'classic' });
	const unit = DRAWING.unit;
	const [ctrl] = legendsOf(keyMarkup(svg, 'ControlLeft'));
	assert.equal(ctrl.text, 'Ctrl');
	assert.equal(ctrl.size, Number((CLASSIC_TYPE_SCALE.word * unit).toFixed(3)));
	const [caption] = legendsOf(keyMarkup(svg, 'Space'));
	assert.equal(caption.size, Number((CLASSIC_TYPE_SCALE.caption * unit).toFixed(3)));
	assert.deepEqual([CLASSIC_TYPE_SCALE.word, CLASSIC_TYPE_SCALE.caption], [0.3, 0.28]);
});

test('the classic look keeps its shadows outside the key with a mask per key', () => {
	const view = buildViewModel(AZERTY, ISO);
	const svg = renderSvg(view, { look: 'classic', id: 'board' });
	const key = keyMarkup(svg, 'KeyQ');
	assert.match(key, /<mask id="board-mask-KeyQ"/);
	assert.match(
		key,
		/<g mask="url\(#board-mask-KeyQ\)"><rect class="keyviz-drop"[^>]*\/><rect class="keyviz-shadow"/
	);
	assert.match(
		key,
		/class="keyviz-shadow"[^>]*transform="translate\(0 3\.6\)"/,
		'the edge is 0.06 of a key'
	);
	// The ISO Enter, an L, is masked by its own outline.
	assert.match(
		keyMarkup(svg, 'Enter'),
		/<mask id="board-mask-Enter"[^>]*>.*<path class="keyviz-mask-cut"/
	);
	const ids = [...svg.matchAll(/<mask id="([^"]+)"/g)].map(([, id]) => id);
	assert.equal(new Set(ids).size, ids.length, 'mask ids are unique');
	assert.doesNotMatch(renderSvg(view), /<mask/, 'the contrast look has no mask');
});

test('the classic look draws flat keys with the first site corners and line boxes', () => {
	const view = buildViewModel(AZERTY, ISO, {
		slots: ['base', 'shift'],
		keycap: true,
		look: 'classic'
	});
	const svg = renderSvg(view, { look: 'classic' });
	const unit = DRAWING.unit;
	const gap = DRAWING.gap;
	// Corners a fifth of the board padding: 0.064 of a key.
	assert.match(
		keyMarkup(svg, 'KeyQ'),
		new RegExp(
			`class="keyviz-cap" width="[^"]+" height="[^"]+" rx="${Number((0.064 * unit).toFixed(3))}"`
		)
	);
	// No rim: the centred legend sits on the key's middle, raised 0.04 of its size.
	const [single] = legendsOf(keyMarkup(svg, 'KeyQ'));
	const y = Number(/<text [^>]*y="([^"]+)"/.exec(keyMarkup(svg, 'KeyQ'))[1]);
	assert.equal(y, Number(((1 - gap) * unit * 0.5 - 0.04 * single.size).toFixed(3)));
	// Backspace at 0.85 of a character, AltGr at 0.7, as the first site set them.
	const [backspace] = legendsOf(keyMarkup(svg, 'Backspace'));
	assert.equal(backspace.size, Number((0.34 * unit).toFixed(3)));
	assert.ok(backspace.classes.includes('keyviz-fn-backspace'));
	const [altGraph] = legendsOf(keyMarkup(svg, 'AltRight'));
	assert.equal(altGraph.size, Number((0.28 * unit).toFixed(3)));
	// The contrast look keeps its rim and its rounder corners.
	assert.match(
		keyMarkup(renderSvg(view), 'KeyQ'),
		new RegExp(`rx="${Number((DRAWING.radius * unit).toFixed(3))}"`)
	);
});
