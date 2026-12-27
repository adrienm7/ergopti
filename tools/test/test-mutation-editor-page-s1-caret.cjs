// tools/test/test-mutation-editor-page-s1-caret.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — Where Insertions Put the Caret
 * DESCRIPTION:
 * Commands and the magic key inserted from their buttons: what the field holds
 * afterwards, where the caret and the focus end up, and what a selection, a
 * caret in the other field or no caret at all changes.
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
/** The field's content as tags and texts. */
const shape = (p, id) =>
	p.byId(id).childNodes.map((n) => (n.nodeType === 3 ? n.textContent : n.tagName));
const command = (p, token) =>
	p.click(p.$$('.cmd-ref').find((b) => b.title.startsWith(`{${token}}`)));
const select = (p, node, from, to) => {
	const range = p.doc.createRange();
	range.setStart(node, from);
	range.setEnd(node, to);
	p.doc.selection.removeAllRanges();
	p.doc.selection.addRange(range);
};
const caret = (p) => {
	assert.equal(p.doc.selection.rangeCount, 1, 'the page has a caret');
	const range = p.doc.selection.getRangeAt(0);
	assert.equal(range.collapsed, true);
	return [range.startContainer, range.startOffset];
};
const holding = (p, id, text) => {
	const field = p.byId(id);
	field.replaceChildren(p.doc.createTextNode(text));
	return field;
};

// A command from its button gives the replacement field the focus back.
for (const token of ['Enter', 'Left']) {
	const p = form();
	const field = holding(p, 'e-out', 'ab');
	p.caret(field.firstChild, 1);
	command(p, token);
	assert.ok(p.focused() === field, token);
}

// Enter in the middle of a text splits it and adds nothing else.
{
	const p = form();
	const field = holding(p, 'e-out', 'ab');
	p.caret(field.firstChild, 1);
	command(p, 'Enter');
	assert.deepEqual(shape(p, 'e-out'), ['a', 'BR', 'b']);
	assert.deepEqual(caret(p), [field, 2]);
	assert.equal(p.byId('e-out-ph').style.display, 'none');
}

// A selected text is replaced by the line break.
{
	const p = form();
	const field = holding(p, 'e-out', 'abcd');
	select(p, field.firstChild, 1, 3);
	command(p, 'Enter');
	assert.deepEqual(shape(p, 'e-out'), ['a', 'BR', 'd']);
}

// With the caret in the trigger, a command goes at the end of the replacement.
for (const [token, tail] of [
	['Enter', ['ab', 'BR', '']],
	['Left', ['ab', 'KBD']]
]) {
	const p = form();
	const trigger = holding(p, 'e-trig', 'xy');
	holding(p, 'e-out', 'ab');
	p.caret(trigger.firstChild, 1);
	command(p, token);
	assert.deepEqual(shape(p, 'e-out'), tail, token);
	assert.deepEqual(shape(p, 'e-trig'), ['xy'], token);
}

// A first command hides the placeholder, at the caret or without one.
for (const place of [
	(p) => p.caret(p.byId('e-out'), 0),
	(p) => p.doc.selection.removeAllRanges()
]) {
	for (const token of ['Enter', 'Left']) {
		const p = form();
		holding(p, 'e-out', '');
		p.byId('e-out').focus();
		place(p);
		assert.equal(p.byId('e-out-ph').style.display, 'block');
		command(p, token);
		assert.equal(p.byId('e-out-ph').style.display, 'none', token);
	}
}

// The magic key button replaces the selection and leaves the caret after the key.
{
	const p = form();
	const field = holding(p, 'e-trig', 'abcd');
	select(p, field.firstChild, 1, 3);
	p.click('magic-btn');
	assert.ok(p.focused() === field, 'the trigger takes the focus back');
	assert.deepEqual(shape(p, 'e-trig'), ['a', 'KBD', 'd']);
	assert.deepEqual(caret(p), [field, 2]);
}

// With the caret in the replacement, the key is appended and the caret follows it.
{
	const p = form();
	const field = holding(p, 'e-trig', 'ab');
	const out = holding(p, 'e-out', 'cd');
	p.caret(out.firstChild, 1);
	p.click('magic-btn');
	assert.deepEqual(shape(p, 'e-trig'), ['ab', 'KBD']);
	assert.deepEqual(caret(p), [field, 2]);
	assert.deepEqual(shape(p, 'e-out'), ['cd']);
}

// The clipboard text the host answers with takes the placeholder's place.
{
	const p = form();
	assert.equal(p.byId('e-out-ph').style.display, 'block');
	p.win.newEntryClipboard({ ok: true, text: 'copied' });
	assert.deepEqual(shape(p, 'e-out'), ['copied']);
	assert.equal(p.byId('e-out-ph').style.display, 'none');
	p.click('clip-clear');
	assert.equal(p.byId('e-out-ph').style.display, 'block');
}

console.log('hotstring editor inserts at the caret');
