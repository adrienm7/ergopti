// tools/test/test-mutation-editor-page-s1-tokens.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — Braced Tokens and Their Suggestions
 * DESCRIPTION:
 * A command typed between braces becomes a chip or a line break with the caret
 * after it, the suggestion list applies the same, and neither acts on a
 * selection, a caret between two nodes or a template.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openPage, payload } = require('./lib/mutation-editor-page.cjs');

function form() {
	const p = openPage().open(payload([{ name: 'a', description: 'A', entries: [], _exp: true }]));
	p.click(p.$('.btn-add'));
	p.tick(80);
	return p;
}
const shape = (p) =>
	p.byId('e-out').childNodes.map((n) => (n.nodeType === 3 ? n.textContent : n.tagName));
const caret = (p) => {
	assert.equal(p.doc.selection.rangeCount, 1, 'the page has a caret');
	const range = p.doc.selection.getRangeAt(0);
	return [range.startContainer, range.startOffset, range.collapsed];
};
const holding = (p, ...children) => {
	const field = p.byId('e-out');
	field.replaceChildren(
		...children.map((c) => (typeof c === 'string' ? p.doc.createTextNode(c) : c))
	);
	field.focus();
	return field;
};
const open = (p) => p.byId('ac-popup').classList.contains('on');

// A typed line break command splits the text once, the caret after the break.
{
	const p = form();
	const field = holding(p, 'a{Enter}b');
	p.caret(field.firstChild, 8);
	p.fire(field, 'input', {});
	assert.deepEqual(shape(p), ['a', 'BR', 'b']);
	assert.deepEqual(caret(p), [field, 2, true]);
}

// A selection dropped into the field converts nothing and suggests nothing.
for (const [text, end] of [
	['{Left}x', 7],
	['{lex', 4]
]) {
	const p = form();
	const field = holding(p, text);
	const range = p.caret(field.firstChild, end - 1);
	range.setEnd(field.firstChild, end);
	p.fire(field, 'input', {});
	assert.deepEqual(shape(p), [text]);
	assert.equal(open(p), false, text);
}

// A caret between two nodes is not inside a command.
{
	const p = form();
	const breaks = Array.from({ length: 6 }, () => p.doc.createElement('br'));
	const field = holding(p, '{Left}', ...breaks);
	p.caret(field, 6);
	p.fire(field, 'input', {});
	assert.equal(field.childNodes.length, 7);
	const q = form();
	const other = holding(q, '{le');
	q.caret(other, 1);
	q.fire(other, 'input', {});
	assert.equal(open(q), false);
}

// A template keeps its braces.
{
	const p = form();
	p.click('cb-template');
	p.type('e-out', 'a{Left}');
	assert.deepEqual(shape(p), ['a{Left}']);
}

// The list holds the suggestions only, and Tab applies one with the caret after it.
for (const [typed, tag] of [
	['{ent', 'BR'],
	['{lef', 'KBD']
]) {
	const p = form();
	p.type('e-out', 'a' + typed);
	const list = p.byId('ac-popup');
	assert.deepEqual(
		list.childNodes.map((n) => n.tagName),
		['LI'],
		typed
	);
	p.press('e-out', 'Tab');
	const field = p.byId('e-out');
	const at = field.childNodes.findIndex((n) => n.tagName === tag);
	assert.ok(at >= 0, typed);
	assert.deepEqual(caret(p), [field, at + 1, true], typed);
}

console.log('hotstring editor reads braced commands');
