// tools/test/test-mutation-editor-page-s2-typing.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — Keys, Caret and Clipboard of the Two Fields
 * DESCRIPTION:
 * Runs the whole editor page: what the host is told of the trigger field, the
 * keys of the dialogs, the magic key typed into the trigger, the caret around a
 * chip, pasting, the suggestions of the replacement field and the priority.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openPage, entry, payload } = require('./lib/mutation-editor-page.cjs');

/** The form of a new hotstring. */
function newForm(extra) {
	const p = openPage().open(payload([{ name: 'a', entries: [], _exp: true }], extra));
	p.click(p.$('.btn-add'));
	p.tick(80);
	return p;
}
const chip = (p) => p.run('makeChip("Left")');
const set = (p, id, ...nodes) =>
	p
		.byId(id)
		.replaceChildren(...nodes.map((n) => (typeof n === 'string' ? p.doc.createTextNode(n) : n)));
/** The field's children as texts and tag names. */
const shape = (p, id) =>
	p.byId(id).childNodes.map((n) => (n.nodeType === 3 ? n.textContent : n.tagName));
const paste = (p, id, text) => p.fire(id, 'paste', { clipboardData: { getData: () => text } });
const select = (p, node, from, to) => p.caret(node, from).setEnd(node, to);
const isOpen = (p, id) => p.byId(id).classList.contains('on');
const popup = (p) => p.byId('ac-popup').classList.contains('on');
const chosen = (p) => p.$$('.ac-item').findIndex((o) => o.classList.contains('active'));
const placeholder = (p) => p.byId('e-out-ph').style.display;

// The host records raw keys only while the trigger field has the focus.
{
	const p = newForm();
	const told = () => p.sent('window_focus').map((m) => m.focused);
	p.byId('e-trig').focus();
	assert.equal(told().at(-1), true);
	p.byId('e-trig').blur();
	assert.equal(told().at(-1), false);
}

// Only Escape closes the section dialog.
{
	const p = newForm();
	p.run("closeModal('entry-modal'); showAddSec()");
	p.press('sec-id', 'a');
	assert.equal(isOpen(p, 'sec-modal'), true);
	p.press('sec-id', 'Escape');
	assert.equal(isOpen(p, 'sec-modal'), false);
}

// Ctrl+Enter in the replacement saves and closes.
{
	const p = newForm();
	p.type('e-trig', 'x');
	p.type('e-out', 'y');
	p.press('e-out', 'Enter', { ctrlKey: true });
	assert.equal(p.sent('save').length, 1);
	assert.equal(isOpen(p, 'entry-modal'), false);
}

for (const id of ['e-trig', 'e-out']) {
	// Backspace removes the chip before the caret, and nothing else.
	const p = newForm();
	const backspace = (node, offset) => {
		p.caret(node, offset);
		return p.press(id, 'Backspace').defaultPrevented;
	};
	const field = p.byId(id);
	set(p, id, chip(p), 'z');
	assert.equal(backspace(field, 1), true, id);
	assert.deepEqual(shape(p, id), ['z'], id);
	set(p, id, 'ab', 'cd');
	assert.equal(backspace(field.childNodes[1], 0), false, id);
	assert.deepEqual(shape(p, id), ['ab', 'cd'], id);
	set(p, id, p.doc.createElement('br'), 'cd');
	assert.equal(backspace(field.childNodes[1], 0), false, id);
	assert.deepEqual(shape(p, id), ['BR', 'cd'], id);
	// The left arrow jumps over a chip that opens the field.
	set(p, id, chip(p), 'z');
	p.caret(field, 1);
	assert.equal(p.press(id, 'ArrowLeft').defaultPrevented, true, id);
	assert.equal(p.doc.selection.getRangeAt(0).startOffset, 0, id);
}

// Removing the only chip of the replacement shows the placeholder again.
{
	const p = newForm();
	set(p, 'e-out', chip(p));
	p.run('checkPh()');
	assert.equal(placeholder(p), 'none');
	p.caret(p.byId('e-out'), 1);
	p.press('e-out', 'Backspace');
	assert.equal(placeholder(p), 'block');
}

// The typed magic key becomes a chip, the caret after it; a selection or a
// caret outside the text converts nothing.
{
	const p = newForm();
	p.type('e-trig', 'a★');
	assert.deepEqual(shape(p, 'e-trig'), ['a', 'KBD', '']);
	assert.ok(p.doc.selection.getRangeAt(0).startContainer === p.byId('e-trig').childNodes[2]);
	// Text dropped in stays selected.
	set(p, 'e-trig', 'b★');
	select(p, p.byId('e-trig').firstChild, 0, 2);
	p.fire('e-trig', 'input', {});
	assert.deepEqual(shape(p, 'e-trig'), ['b★']);
	p.caret(p.byId('e-trig'), 1);
	p.fire('e-trig', 'input', {});
	assert.deepEqual(shape(p, 'e-trig'), ['b★']);
}

// Pasting over a selection replaces it; a clipboard without text keeps it.
for (const id of ['e-trig', 'e-out']) {
	const p = newForm();
	const whole = () => select(p, p.byId(id).firstChild, 0, 3);
	set(p, id, 'old');
	whole();
	paste(p, id, '');
	assert.equal(p.text(id), 'old', id);
	whole();
	paste(p, id, 'new');
	assert.equal(p.text(id), 'new', id);
}

// Pasting into the empty replacement hides its placeholder.
{
	const p = newForm();
	p.caret(p.byId('e-out'), 0);
	assert.equal(placeholder(p), 'block');
	paste(p, 'e-out', 'pasted');
	assert.equal(placeholder(p), 'none');
}

// Text that arrives without a key press is suggested on and counted.
{
	const p = newForm();
	set(p, 'e-out', '{ho');
	p.caret(p.byId('e-out').firstChild, 3);
	p.fire('e-out', 'input', {});
	assert.equal(popup(p), true);
	assert.equal(placeholder(p), 'none');
}

// A text composed with an input method counts once its last key is released.
{
	const p = newForm();
	p.byId('e-out').focus();
	p.fire('e-out', 'compositionstart', {});
	p.insert('e-out', '字');
	p.fire('e-out', 'input', { isComposing: true });
	p.fire('e-out', 'compositionend', {});
	assert.equal(placeholder(p), 'block');
	p.fire('e-out', 'keyup', { key: 'a' });
	assert.equal(placeholder(p), 'none');
}

// Without suggestions, moving the caret into a brace suggests; with them, the
// release of their own keys leaves the highlighted one.
{
	const p = newForm();
	set(p, 'e-out', '{');
	p.caret(p.byId('e-out').firstChild, 1);
	p.fire('e-out', 'keyup', { key: 'ArrowRight' });
	assert.equal(popup(p), true);
	p.press('e-out', 'ArrowDown');
	assert.equal(chosen(p), 1);
	for (const key of ['Tab', 'Escape', 'Enter']) {
		p.fire('e-out', 'keyup', { key });
		assert.equal(chosen(p), 1, key);
	}
}
// The same with a single suggestion.
{
	const p = newForm();
	p.type('e-out', '{hom');
	const only = p.$$('.ac-item');
	assert.equal(only.length, 1);
	p.fire('e-out', 'keyup', { key: 'Tab' });
	assert.ok(p.$('.ac-item') === only[0]);
}

// Only a closing brace turns a written token into its key.
{
	const p = newForm();
	set(p, 'e-out', '{Tab}');
	p.caret(p.byId('e-out').firstChild, 5);
	p.fire('e-out', 'keyup', { key: 'ArrowRight' });
	assert.deepEqual(shape(p, 'e-out'), ['{Tab}']);
}

// A priority the field cannot read is left as the user sees it.
{
	const p = newForm();
	const field = p.byId('e-prio');
	let writes = 0;
	const value = Object.getOwnPropertyDescriptor(Object.getPrototypeOf(field), 'value');
	Object.defineProperty(field, 'value', {
		get: value.get,
		set(next) {
			writes += 1;
			value.set.call(this, next);
		}
	});
	p.fire(field, 'input', {});
	assert.equal(writes, 0);
}

// The export answer of the host is shown under the list.
{
	const p = openPage().open(payload([{ name: 'a', entries: [entry('t', 'x')], _exp: true }]));
	assert.equal(typeof p.win.exportResult, 'function');
	p.click(p.$('.entry-cb'), 0);
	p.click('bulk-export', 0);
	assert.equal(p.sent('export_file').length, 1);
}

console.log('hotstring editor follows the keys of its fields');
