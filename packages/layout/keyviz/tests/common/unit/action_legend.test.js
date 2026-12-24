// packages/layout/keyviz/tests/common/unit/action_legend.test.js

/**
 * A key that runs an action (keys[id].action): a sign, short words wrapped at
 * a readable size and never squeezed, the usual character in the corner, and
 * the action's whole name for a screen reader and the magnifier.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import {
	DRAWING,
	buildViewModel,
	getGeometry,
	parseKeylayout,
	renderMagnifier,
	renderSvg as drawSvg,
	fitLegend,
	textEms
} from '../../../src/common/index.js';
import { fitWords, renderActionLegend, wordEms } from '../../../src/common/action_legend.js';

const AZERTY = parseKeylayout(
	fs.readFileSync(new URL('./fixtures/azerty_mini.keylayout', import.meta.url), 'utf8'),
	{ convention: 'iso' }
);
const renderSvg = (view) => drawSvg(view, { actionLegend: renderActionLegend });
const NAME = "Sélectionner jusqu'au début du document";
const ACTION = { sign: '⇧⤒', words: 'Sél. début doc.', name: NAME, corner: 'è' };
const viewWith = (action, id = 'KeyQ', geometry = 'iso') =>
	buildViewModel(AZERTY, getGeometry(geometry), { keys: { [id]: { action } } });
const keyOf = (view, id = 'KeyQ') => view.keys.find((key) => key.id === id);

/** The texts of a key's action, as drawn. */
function drawn(view, id = 'KeyQ') {
	const markup = renderSvg(view).split(`data-key-id="${id}"`)[1].split('</g></g>')[0];
	return [
		...markup.matchAll(
			/keyviz-action-(\w+)" x="([\d.]+)" y="([\d.]+)" font-size="([\d.]+)"[^>]*>([^<]*)</g
		)
	].map(([all, part, x, y, size, text]) => ({
		part,
		x: Number(x),
		y: Number(y),
		size: Number(size),
		text,
		squeezed: all.includes('textLength')
	}));
}

test('an action replaces the characters and says its whole name', () => {
	const key = keyOf(viewWith(ACTION));
	assert.deepEqual(
		key.legends.map((entry) => entry.kind),
		['action']
	);
	assert.equal(key.name, NAME);
	const view = viewWith(ACTION);
	assert.ok(renderMagnifier(view, keyOf(view), () => null).includes('Sélectionner jusqu'));
	assert.equal(keyOf(viewWith({ words: 'Dupli\u00ADquer' })).name, 'Dupliquer');
	assert.equal(keyOf(viewWith(ACTION)).legends[0].slot, 'single', 'the whole key is its place');
});

test('the sign, the lines and the corner are drawn apart, inside the key, unsqueezed', () => {
	const texts = drawn(viewWith(ACTION));
	assert.deepEqual(
		texts.map(({ part }) => part),
		['sign', 'words', 'words', 'corner']
	);
	const side = (1 - DRAWING.gap) * DRAWING.unit;
	for (const { part, x, y, size, text, squeezed } of texts) {
		assert.equal(squeezed, false);
		const half = ((part === 'sign' ? textEms : wordEms)(text) * size) / 2;
		assert.ok(x - half >= 0 && x + half <= side, `${part} « ${text} » stays inside the key`);
		assert.ok(y - size / 2 >= 0 && y + size / 2 <= side, `${part} « ${text} » stays inside`);
	}
	const [sign, first, second] = texts;
	assert.ok(sign.y + sign.size / 2 <= first.y - first.size / 2 + 1, 'the sign clears the words');
	assert.ok(second.y - first.y >= first.size, 'the lines do not touch');
});

test('what a key does while held is a band under its one line of words', () => {
	const view = viewWith({ ...ACTION, held: 'Navigation' });
	const markup = renderSvg(view).split('data-key-id="KeyQ"')[1].split('</g></g>')[0];
	const [, y, height] = /keyviz-action-band"[^>]* y="([\d.]+)"[^>]* height="([\d.]+)"/.exec(markup);
	const texts = drawn(view);
	assert.deepEqual(
		texts.map(({ part }) => part),
		['sign', 'words', 'corner', 'held']
	);
	const [, words, , held] = texts;
	assert.ok(words.y + words.size / 2 <= Number(y) + 1, 'the band clears the words');
	assert.ok(held.y > Number(y) && held.y < Number(y) + Number(height), 'its words are inside');
});

test('a view whose keys run actions is not drawn without their legend', () => {
	assert.throws(() => drawSvg(viewWith(ACTION)), /actionLegend/);
});

test('on a key more than a unit high, the legend stays in the middle', () => {
	const heights = (h) =>
		[...renderActionLegend(ACTION, { w: 1, h }, 100, textEms).matchAll(/ y="([\d.]+)"/g)].map(
			([, y]) => Number(y)
		);
	const [flat, tall] = [heights(1), heights(2)];
	// The corner keeps its corner.
	assert.deepEqual(
		tall.map((y, index) => Math.round(y - flat[index])),
		[50, 50, 50, 0]
	);
});

test('words break at soft hyphens only, and a word that fits whole is not broken', () => {
	const at = (words, room = 0.8, most = 2) => fitWords(words, room, most).lines;
	assert.deepEqual(at('Dupli\u00ADquer', 0.6), ['Dupli-', 'quer']);
	assert.deepEqual(at('Haut'), ['Haut']);
	assert.deepEqual(at('Mot précé\u00ADdent', 0.8), ['Mot', 'précédent']);
});

test('Chinese and Japanese break between characters, Korean counts syllables', () => {
	assert.deepEqual(fitWords('ドキュメント', 0.8, 2).lines, ['ドキュメ', 'ント']);
	assert.deepEqual(fitWords('없음', 0.8, 1).lines, ['없음']);
	assert.equal(wordEms('É'), wordEms('E'));
});

test('words too long end with an ellipsis at the smallest size', () => {
	const { size, lines } = fitWords('Fenêtre vers l’écran de gauche du bureau', 0.8, 2);
	assert.equal(size, 0.15);
	assert.equal(lines.length, 2);
	assert.ok(lines[1].endsWith('…'));
	for (const line of lines) assert.ok(wordEms(line) * size <= 0.8, line);
});

test('a short key keeps its sign, or one line of words', () => {
	const short = keyOf(buildViewModel(AZERTY, getGeometry('apple_iso')), 'ArrowUp');
	assert.ok(short.h < 0.7, 'the Apple arrows are short keys');
	const parts = (action) => drawn(viewWith(action, 'ArrowUp', 'apple_iso'), 'ArrowUp');
	assert.deepEqual(
		parts(ACTION).map(({ part }) => part),
		['sign']
	);
	assert.equal(parts({ words: 'Sél. début doc.' }).length, 1);
});

test('an action with nothing to draw or say is refused', () => {
	for (const action of [null, {}, { sign: '↑' }, { name: 'Up' }, { words: '' }, { word: 'Up' }])
		assert.throws(() => viewWith(action), /keys\.KeyQ\.action/, JSON.stringify(action));
});

test('words measured in a wider font keep inside the key', () => {
	// DejaVu Sans, a Linux desktop's own font, is a fifth wider than the estimate.
	const wide = (text) => wordEms(text) * 1.2;
	const action = { words: 'Navigation', held: 'Navigation' };
	const markup = renderActionLegend(action, { w: 0.92, h: 0.92 }, 100, textEms, wide);
	const texts = [...markup.matchAll(/font-size="([\d.]+)"[^>]*>([^<]+)</g)];
	assert.equal(texts.length, 2);
	for (const [, size, text] of texts) assert.ok((wide(text) * size) / 100 <= 0.78, text);
	assert.equal(fitWords('Navigation', 0.82, 1).lines[0], 'Navigation');
	assert.ok(wide('Navigation') * 0.15 > 0.82, 'too wide whole, the word is cut');
});

test('a caption measured by the page shrinks until it fits', () => {
	const caption = { slot: 'single', kind: 'caption', text: 'Verr. Maj' };
	const fit = (width) => fitLegend(caption, 108, 100, undefined, width);
	assert.ok(fit(undefined).size > 18);
	assert.equal(fit(() => 6).size, 18);
	assert.deepEqual(
		fit(() => null),
		fit(undefined),
		'no measure keeps the estimate'
	);
});
