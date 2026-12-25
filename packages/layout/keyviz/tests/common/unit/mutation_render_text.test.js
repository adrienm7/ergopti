// packages/layout/keyviz/tests/common/unit/mutation_render_text.test.js

/**
 * The words of a board, character by character: the stand-ins of invisible
 * characters, the accent of each dead key, the escaping of markup, the width
 * a legend is estimated at, the size it takes in the room it has, and the
 * table that says the same data.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mergeLabels } from '../../../src/common/view_model.js';
import {
	CLASSIC_TYPE_SCALE,
	DRAWING,
	TYPE_SCALE,
	fitLegend,
	renderTable,
	textEms
} from '../../../src/common/render.js';
import {
	NARROW_NO_BREAK_MARK,
	NO_BREAK_MARK,
	SOFT_HYPHEN,
	deadKeyText,
	escapeXml,
	visibleText,
	wholeWords
} from '../../../src/common/text.js';

/** Holds a number to its value, less the last bits of a floating sum. */
const near = (actual, expected, message) =>
	assert.ok(
		Math.abs(actual - expected) < 1e-9,
		`${message ?? 'value'}: ${actual}, not ${expected}`
	);

// =================================
// =================================
// ======= 1/ Visible text =========
// =================================
// =================================

test('each space typed alone has its own stand-in, and a key that types nothing the empty set', () => {
	assert.equal(visibleText(''), '∅');
	assert.equal(visibleText(' '), '␣');
	assert.equal(visibleText('\u00A0'), '⍽');
	assert.equal(visibleText('\u202F'), '␣\u0332');
	assert.deepEqual([NO_BREAK_MARK, NARROW_NO_BREAK_MARK], ['⍽', '␣\u0332']);
	const stands = [' ', '\u00A0', '\u202F'].map(visibleText);
	assert.equal(new Set(stands).size, 3, 'the three are told apart');
});

test('beside a character a no-break space stays visible and a plain space stays a space', () => {
	assert.equal(visibleText('«\u00A0'), '«⍽');
	assert.equal(visibleText('\u202F;'), '⍽;');
	assert.equal(visibleText('a b'), 'a b');
});

test('a control character shows its control picture, from NUL to the last one', () => {
	assert.equal(visibleText('\u0000'), '\u2400');
	assert.equal(visibleText('\t'), '\u2409');
	assert.equal(visibleText('\u001F'), '\u241F');
	assert.equal(visibleText('a\n'), 'a\u240A');
	assert.equal(visibleText('!'), '!');
});

test('a combining mark takes a dotted circle only when no character carries it', () => {
	assert.equal(visibleText('\u0300'), '◌\u0300', 'the first combining mark');
	assert.equal(visibleText('\u036F'), '◌\u036F', 'the last one');
	assert.equal(visibleText('\u02FF'), '\u02FF', 'a spacing modifier');
	assert.equal(visibleText('\u0370'), '\u0370', 'a Greek letter');
	assert.equal(visibleText('e\u0301'), 'e\u0301', 'its letter carries it');
	assert.equal(visibleText('\u0301e'), '◌\u0301e');
});

test('a dead key shows the spacing accent of its combining mark', () => {
	const accents = {
		'\u0300': '`',
		'\u0301': '´',
		'\u0302': '^',
		'\u0303': '~',
		'\u0304': '¯',
		'\u0306': '˘',
		'\u0307': '˙',
		'\u0308': '¨',
		'\u030A': '˚',
		'\u030B': '˝',
		'\u030C': 'ˇ',
		'\u0327': '¸',
		'\u0328': '˛'
	};
	for (const [mark, accent] of Object.entries(accents)) {
		assert.equal(deadKeyText(mark), accent);
		assert.equal(deadKeyText(`◌${mark}`), accent, 'without the dotted circle it came on');
	}
	assert.equal(deadKeyText('\u0323'), '◌\u0323', 'a mark with no spacing form keeps the circle');
	assert.equal(deadKeyText('\u036F'), '◌\u036F');
	assert.equal(deadKeyText('\u0370'), '\u0370');
});

test('a dead key that types a control, a space or nothing still shows something', () => {
	assert.equal(deadKeyText('\u0001'), '\u2401');
	assert.equal(deadKeyText('\u001F'), '\u241F');
	assert.equal(deadKeyText(' ^ '), '^', 'the spaces around an accent are dropped');
	assert.equal(deadKeyText(' '), '◌');
	assert.equal(deadKeyText(''), '◌');
	assert.equal(deadKeyText('ab'), 'ab', 'several characters stay together');
	assert.equal(deadKeyText(7), '7', 'a digit given as a number');
});

test('the break points of an action are taken out, every one', () => {
	assert.equal(SOFT_HYPHEN, '\u00AD');
	assert.equal(wholeWords('Se\u00ADlec\u00ADtion'), 'Selection');
	assert.equal(wholeWords('Select all'), 'Select all');
});

test('every character markup reads is escaped, wherever it comes', () => {
	assert.equal(
		escapeXml('<a b="1">&</a> & "'),
		'&lt;a b=&quot;1&quot;&gt;&amp;&lt;/a&gt; &amp; &quot;'
	);
	assert.equal(escapeXml('&lt;'), '&amp;lt;', 'an entity typed as text stays text');
	assert.equal(escapeXml(12), '12');
});

// ===================================
// ===================================
// ======= 2/ Width of a text ========
// ===================================
// ===================================

test('a character is as wide as its kind', () => {
	for (const char of ['A', 'É', 'M', 'W', '@', '%']) near(textEms(char), 0.72, char);
	for (const char of ['a', 'é', '7', '²']) near(textEms(char), 0.56, char);
	for (const char of ['.', '⌘', '«', 'ª']) near(textEms(char), 0.7, char);
	for (const char of ['漢', 'あ', 'カ', '한', '\u1100']) near(textEms(char), 1, char);
	near(textEms('‰'), 1.35, 'per thousand');
	near(textEms('‱'), 1.75, 'per ten thousand');
	near(textEms('\u2032'), 0.7, 'the sign after them is an ordinary one');
});

test('the widths of a text add up, its combining marks taking none', () => {
	near(textEms('Aa.'), 0.72 + 0.56 + 0.7);
	near(textEms('漢漢'), 2);
	near(textEms('‰‱'), 3.1);
	near(textEms('a\u0300'), 0.56, 'the first combining mark');
	near(textEms('a\u036F'), 0.56, 'the last one');
	near(textEms('a\u02FF'), 0.56 + 0.7, 'a spacing modifier has a width');
	near(textEms('a\u0370'), 0.56 + 0.72, 'so has a Greek capital');
	near(textEms(''), 0.5, 'and no text is narrower than half an em');
	near(textEms('\u0301'), 0.5);
});

// ==================================
// ==================================
// ======= 3/ Size of a legend ======
// ==================================
// ==================================

// Room enough for any legend below to keep the size of its step.
const WIDE = 10_000;
const UNIT = 100;

test('the type scales and the drawing constants are the published ones, frozen', () => {
	assert.deepEqual(DRAWING, { unit: 60, gap: 0.1, radius: 0.12, margin: 0.08 });
	assert.deepEqual(TYPE_SCALE, {
		single: 0.44,
		merged: 0.38,
		slot: 0.34,
		word: 0.22,
		tapHold: 0.2,
		minimum: 0.17
	});
	assert.deepEqual(CLASSIC_TYPE_SCALE, {
		single: 0.4,
		merged: 0.4,
		slot: 0.34,
		word: 0.3,
		caption: 0.28,
		corner: 0.19,
		stacked: 0.28,
		tapHold: 0.2,
		minimum: 0.15,
		legends: { backspace: 0.34, delete: 0.34, alt_graph: 0.28, option: 0.28 }
	});
	for (const constants of [DRAWING, TYPE_SCALE, CLASSIC_TYPE_SCALE, CLASSIC_TYPE_SCALE.legends])
		assert.ok(Object.isFrozen(constants));
});

test('a legend takes the step of its place and its kind', () => {
	const step = (entry, scale) => fitLegend({ text: 'a', ...entry }, WIDE, UNIT, scale).step;
	assert.equal(step({ slot: 'tap' }), 'tapHold');
	assert.equal(step({ slot: 'hold' }), 'tapHold');
	assert.equal(step({ slot: 'base' }), 'slot');
	assert.equal(step({ slot: 'base', span: 'left' }), 'merged');
	assert.equal(step({ slot: 'option', corner: 'option' }, CLASSIC_TYPE_SCALE), 'corner');
	assert.equal(step({ slot: 'single', stack: 'top' }, CLASSIC_TYPE_SCALE), 'stacked');
	const caption = { slot: 'single', kind: 'caption', text: 'My layout' };
	assert.equal(step(caption), 'single', 'the contrast scale has no step for captions');
	assert.equal(step(caption, CLASSIC_TYPE_SCALE), 'caption');
	assert.equal(step({ ...caption, captionSize: 'word' }, CLASSIC_TYPE_SCALE), 'word');
	assert.equal(step({ ...caption, captionSize: 'word' }), 'word');
});

test('alone on a key a sign is large and a word small, however short a function’s name is', () => {
	const alone = (kind, text) => fitLegend({ slot: 'single', kind, text }, WIDE, UNIT).step;
	assert.equal(alone('function', '⇧'), 'single');
	assert.equal(alone('function', '⌘⇧'), 'single', 'two signs');
	assert.equal(alone('function', 'Fn'), 'word');
	assert.equal(alone('function', 'F1'), 'word');
	assert.equal(alone('function', '1F'), 'single', 'a name starts with a letter');
	assert.equal(alone('function', 'F⇧'), 'single', 'and goes on with letters and digits');
	assert.equal(alone('function', 'Esc'), 'word');
	assert.equal(alone('text', 'ij'), 'single', 'two letters a key types are its character');
	assert.equal(alone('text', '𝒜𝒷'), 'single', 'characters are counted, not code units');
	assert.equal(alone('text', 'abc'), 'word');
});

test('a legend shrinks to its room, down to the smallest size, then is squeezed into it', () => {
	const slot = { slot: 'base', kind: 'text', text: '漢漢' };
	const fit = (room, ...rest) => fitLegend(slot, room, UNIT, ...rest);
	assert.deepEqual(fit(WIDE), { size: 34, length: null, step: 'slot' });
	assert.deepEqual(fit(50), { size: 25, length: null, step: 'slot' }, 'it fills the room');
	assert.deepEqual(fit(30), { size: 17, length: 30, step: 'slot' }, 'too small to shrink further');
	assert.deepEqual(
		fit(34),
		{ size: 17, length: null, step: 'slot' },
		'at the smallest size it fits'
	);
	assert.deepEqual(fit(20, CLASSIC_TYPE_SCALE), { size: 15, length: 20, step: 'slot' });
});

test('a measured width wins over the estimate, which stands in when there is no measure', () => {
	const entry = { slot: 'base', kind: 'text', text: '漢' };
	const seen = [];
	const width = (measured) => {
		seen.push(measured);
		return 4;
	};
	assert.equal(fitLegend(entry, 100, UNIT, TYPE_SCALE, width).size, 25);
	assert.deepEqual(seen, [entry]);
	assert.equal(fitLegend(entry, 25, UNIT, TYPE_SCALE, () => null).size, 25, 'one em, estimated');
});

test('the first site’s functional legends have a size of their own in the classic look', () => {
	const size = (id, scale) =>
		fitLegend({ slot: 'single', kind: 'function', text: '⌫', legend: id }, WIDE, UNIT, scale).size;
	for (const [id, expected] of [
		['backspace', 34],
		['delete', 34],
		['alt_graph', 28],
		['option', 28],
		['shift', 40]
	])
		near(size(id, CLASSIC_TYPE_SCALE), expected, id);
	assert.equal(size('backspace'), 44, 'the contrast look sizes them as any sign');
});

// ==============================
// ==============================
// ======= 4/ The table =========
// ==============================
// ==============================

/** A view of a few keys, as the table reads it. */
const viewOf = (keys, extra = {}) => ({
	name: 'A & B',
	labels: mergeLabels({ layers: { shift: 'Maj <1>' }, empty: '<none>', deadKey: 'dead & open' }),
	slots: [
		{ slot: 'base', layer: 'base' },
		{ slot: 'shift', layer: 'shift' },
		{ slot: 'option', layer: 'my "layer"' }
	],
	deadKey: null,
	deadKeyLegend: null,
	keys,
	...extra
});
const text = (slot, value) => ({ slot, kind: 'text', text: value });

test('the table has a column per layer and a row per key, named by its first layer', () => {
	const view = viewOf([
		{ id: 'KeyA', legends: [text('base', 'a'), text('shift', '<'), text('option', '&')] },
		{ id: 'Tab', legends: [{ slot: 'single', kind: 'function', text: '↹' }] },
		{ id: 'Blank', legends: [] },
		{ id: 'Dead', legends: [text('shift', 'x'), { slot: 'option', kind: 'dead', text: '^' }] },
		{ id: 'First', legends: [{ slot: 'base', kind: 'dead', text: '¨' }] }
	]);
	assert.equal(
		renderTable(view),
		'<table class="keyviz-table"><caption>A &amp; B: what each key types</caption>' +
			'<thead><tr><th scope="col">Base</th><th scope="col">Maj &lt;1&gt;</th>' +
			'<th scope="col">my &quot;layer&quot;</th></tr></thead><tbody>' +
			'<tr data-row-key="KeyA"><th scope="row">a</th><td>&lt;</td><td>&amp;</td></tr>' +
			'<tr data-row-key="Dead"><th scope="row">&lt;none&gt;</th><td>x</td>' +
			'<td>^ (dead &amp; open)</td></tr>' +
			'<tr data-row-key="First"><th scope="row">¨ (dead &amp; open)</th><td></td><td></td></tr>' +
			'</tbody></table>'
	);
});

test('the table of a dead key says which one is open', () => {
	const table = renderTable(viewOf([], { deadKey: 'circumflex', deadKeyLegend: '^' }));
	assert.match(
		table,
		/<caption>A &amp; B: what each key gives after the dead key \^<\/caption>.*<tbody><\/tbody>/
	);
});
