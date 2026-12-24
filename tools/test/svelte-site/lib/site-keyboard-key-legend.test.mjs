// tools/test/svelte-site/lib/site-keyboard-key-legend.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Keyboard — Key Legends And Illustrations
 * DESCRIPTION:
 * What a key's character looks like on a board (keyLegend.js), the board every
 * page draws first (siteGeometry.js) and the drawing of a few keys of a usual
 * layout (referenceLayouts.js).
 *
 * FEATURES & RATIONALE:
 * 1. Both ends of each character range are pinned: the control characters and
 *    the combining marks, with their neighbours outside the range.
 * 2. Every refusal of an illustration is pinned with its message.
 * ==============================================================================
 */

import assert from 'node:assert/strict';

import { getGeometry } from '@ergopti/keyviz';

import { load, run, test } from '../support/site-lib-loader.mjs';

const legends = await load('keyboard/keyLegend.js');
const reference = await load('keyboard/referenceLayouts.js');
const { SITE_GEOMETRY } = await load('keyboard/siteGeometry.js');

const CIRCLE = '\u25CC';

test('an empty text and a lone space get their stand-ins', () => {
	assert.equal(legends.visibleText(''), '\u2205');
	assert.equal(legends.visibleText(' '), '\u2423');
	assert.equal(legends.visibleText('a b'), 'a b');
	assert.equal(legends.visibleText('  '), '  ');
});

test('visible text replaces the control characters and keeps the space after them', () => {
	assert.equal(legends.visibleText('\u0000'), '\u2400');
	assert.equal(legends.visibleText('\t'), '\u2409');
	assert.equal(legends.visibleText('\u001F'), '\u241F');
	assert.equal(legends.visibleText('x\r y'), 'x\u240D y');
});

test('visible text sets a typed combining mark on a dotted circle, at both ends of the range', () => {
	assert.equal(legends.visibleText('\u02FF'), '\u02FF');
	assert.equal(legends.visibleText('\u0300'), `${CIRCLE}\u0300`);
	assert.equal(legends.visibleText('\u036F'), `${CIRCLE}\u036F`);
	assert.equal(legends.visibleText('\u0370'), '\u0370');
	assert.equal(legends.visibleText('e\u0301\u{1F600}'), `e${CIRCLE}\u0301\u{1F600}`);
});

test('a dead key shows the spacing accent of each combining mark', () => {
	const accents = {
		'\u0300': '`',
		'\u0301': '\u00B4',
		'\u0302': '^',
		'\u0303': '~',
		'\u0304': '\u00AF',
		'\u0306': '\u02D8',
		'\u0307': '\u02D9',
		'\u0308': '\u00A8',
		'\u030A': '\u02DA',
		'\u030B': '\u02DD',
		'\u030C': '\u02C7',
		'\u0327': '\u00B8',
		'\u0328': '\u02DB'
	};
	for (const [mark, accent] of Object.entries(accents)) {
		assert.equal(legends.deadKeyText(mark), accent);
		assert.equal(legends.deadKeyText(CIRCLE + mark), accent);
	}
});

test('a dead key shows any other text as it is', () => {
	assert.equal(legends.deadKeyText('\u0305'), '\u0305');
	assert.equal(legends.deadKeyText('\u00B5'), '\u00B5');
	assert.equal(legends.deadKeyText(''), '');
	assert.equal(legends.deadKeyText(CIRCLE), '');
	assert.equal(legends.deadKeyText(12), '12');
	assert.equal(legends.deadKeyText('\u0302\u0308'), '^\u00A8');
});

test('a dead key shows a control character by its picture, and a space as a space', () => {
	assert.equal(legends.deadKeyText('\u0000'), '\u2400');
	assert.equal(legends.deadKeyText('\u001F'), '\u241F');
	assert.equal(legends.deadKeyText(' '), ' ');
});

test('a legend is written in its element, which carries the dead key class only for one', () => {
	const toggled = [];
	const node = {
		textContent: 'before',
		classList: { toggle: (...call) => toggled.push(call) }
	};
	legends.applyLegend(node, '^', true);
	assert.equal(node.textContent, '^');
	legends.applyLegend(node, 'a', false);
	assert.equal(node.textContent, 'a');
	assert.deepEqual(toggled, [
		['key-legend-dead', true],
		['key-legend-dead', false]
	]);
	assert.equal(legends.DEAD_KEY_CLASS, 'key-legend-dead');
});

test('the site draws the compact Apple ISO board', () => {
	assert.equal(SITE_GEOMETRY, 'apple_iso');
});

test('a reference layout is read from the file of its id, in the ISO numbering', () => {
	assert.equal(reference.referenceFile('azerty'), 'azerty.keylayout');
	assert.equal(reference.REFERENCE_CONVENTION, 'iso');
});

/** A layout typing text on KeyA and KeyQ, a dead key on KeyW, and no base character on KeyE. */
const model = {
	keys: {
		KeyA: { base: { kind: 'text', text: 'q' } },
		KeyQ: { base: { kind: 'text', text: 'a' } },
		KeyW: { base: { kind: 'dead', state: 'circ', terminator: '^' } },
		KeyE: { shift: { kind: 'text', text: 'E' } }
	}
};
const labels = { empty: 'vide' };

test('an illustration shows the keycaps of its keys on the site board', () => {
	const only = ['KeyA', 'KeyQ'];
	assert.deepEqual(reference.illustrationOptions({ name: 'AZERTY', model, only, labels }), {
		model,
		geometry: getGeometry('apple_iso'),
		options: { name: 'AZERTY', labels, slots: ['base', 'shift'], keycap: true, only }
	});
});

test('an illustration refuses no key, an unknown key and a key without text', () => {
	const refusal = (only) => () =>
		reference.illustrationOptions({ name: 'AZERTY', model, only, labels });
	assert.throws(refusal([]), { message: 'The illustration AZERTY has no key' });
	assert.throws(refusal(['KeyA', 'KeyNone']), {
		message: 'The illustration AZERTY names the unknown key KeyNone'
	});
	// A dead key, a key with no base cell, then a key the layout has not.
	for (const id of ['KeyW', 'KeyE', 'KeyR'])
		assert.throws(refusal(['KeyA', id]), { message: `The layout AZERTY types no text on ${id}` });
});

await run('site keyboard key legends');
