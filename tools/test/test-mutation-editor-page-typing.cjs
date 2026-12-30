// tools/test/test-mutation-editor-page-typing.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — What Is Typed Is What Is Saved
 * DESCRIPTION:
 * Runs the whole editor page and reads back what it sends its host: a stored
 * replacement opened and saved unchanged, command tokens shown as chips, a
 * configured magic key, a trigger typed key by key, and the clipboard of the
 * two rich fields.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openPage, entry, payload } = require('./lib/mutation-editor-page.cjs');

/** A page with one open section holding the given entries. */
function page(entries, extra) {
	const p = openPage().open(
		payload([{ name: 'a', description: 'Alpha', entries, _exp: true }], extra)
	);
	return p;
}

const editRow = (p, i) => p.click(p.$$('.trig-lbl')[i]);
const save = (p) => p.click(p.$('#entry-modal button[onclick="saveEntry(false)"]'));
const lastSaved = (p) => p.sent('save').at(-1).sections.a.entries;
/** The field's content as « tag:token » and texts. */
const shape = (p, id) =>
	p
		.byId(id)
		.childNodes.filter((n) => !n.dataset?.filler)
		.map((n) => {
			if (n.nodeType === 3) return n.textContent;
			return `${n.tagName}:${n.dataset.token || n.dataset.glyph || (n.dataset.trigChar && 'star') || (n.dataset.enter && 'enter') || ''}`;
		});

/** A form of a new hotstring, opened from the section's button. */
function newForm(extra) {
	const p = page([], extra);
	p.click(p.$('.btn-add'));
	p.tick(80);
	return p;
}

// A stored output reopens as chips, line breaks and text, and saves unchanged.
{
	const stored = [
		['a{Left}b', ['a', 'KBD:Left', 'b']],
		['one{Enter}two', ['one', 'BR:enter', 'two']],
		['x{foo}y', ['x', 'KBD:foo', 'y']],
		['{constructor}', ['KBD:constructor']],
		['{{}name{}}', ['KBD:{', 'name{}}']],
		['a\u00a0b\u202fc', ['a', 'MARK:␣', 'b', 'MARK:˽', 'c']],
		['end{Tab}', ['KBD:Tab']]
	];
	for (const [output, seen] of stored) {
		const p = page([entry('t', output)]);
		editRow(p, 0);
		const got = shape(p, 'e-out');
		assert.deepEqual(got, output === 'end{Tab}' ? ['end', 'KBD:Tab'] : seen, output);
		save(p);
		assert.equal(lastSaved(p)[0].output, output, 'unchanged: ' + output);
	}
}

// Every alias of a command shows as its chip and is saved under the usual name.
{
	const aliases = {
		esc: 'Escape',
		ESCAPE: 'Escape',
		bs: 'BackSpace',
		backspace: 'BackSpace',
		del: 'Delete',
		delete: 'Delete',
		left: 'Left',
		right: 'Right',
		up: 'Up',
		down: 'Down',
		home: 'Home',
		end: 'End',
		tab: 'Tab'
	};
	for (const [alias, name] of Object.entries(aliases)) {
		const p = page([entry('t', `{${alias}}`)]);
		editRow(p, 0);
		assert.deepEqual(shape(p, 'e-out'), ['KBD:' + name], alias);
		const chip = p.byId('e-out').firstChild;
		assert.equal(chip.textContent, name);
		assert.equal(chip.className, 'token-chip');
		assert.equal(chip.contentEditable, 'false', 'a chip is one uneditable unit');
		save(p);
		assert.equal(lastSaved(p)[0].output, `{${name}}`, alias);
	}
	for (const alias of ['return', 'enter', 'Enter']) {
		const p = page([entry('t', `a{${alias}}`)]);
		editRow(p, 0);
		assert.deepEqual(shape(p, 'e-out'), ['a', 'BR:enter'], alias);
		save(p);
		assert.equal(lastSaved(p)[0].output, 'a{Enter}', alias);
	}
}

// A template keeps its braces as text; only {enter} is a line break.
{
	const p = page([entry('t', 'a{enter}{clipboard}{enter}', { template: true })]);
	editRow(p, 0);
	assert.deepEqual(shape(p, 'e-out'), ['a', 'BR:enter', '{clipboard}', 'BR:enter']);
	save(p);
	assert.equal(lastSaved(p)[0].output, 'a{enter}{clipboard}{enter}');
	const q = page([entry('t', '{enter}', { template: true })]);
	editRow(q, 0);
	assert.deepEqual(shape(q, 'e-out'), ['BR:enter'], 'no stray text around a lone break');
}

// A magic key other than ★ is shown as « ★ (ù) » on chips and as itself in text,
// and ★ is what is stored.
{
	const p = page([entry('a★', 'x★y')], { trigger_char: 'ù' });
	assert.equal(p.byId('magic-btn').textContent, '★ (ù)');
	editRow(p, 0);
	assert.deepEqual(shape(p, 'e-trig'), ['a', 'KBD:star']);
	assert.equal(p.byId('e-trig').childNodes[1].textContent, '★ (ù)');
	assert.equal(p.byId('e-trig').childNodes[1].className, 'token-chip');
	assert.equal(p.byId('e-trig').childNodes[1].contentEditable, 'false');
	assert.deepEqual(shape(p, 'e-out'), ['xùy']);
	save(p);
	assert.deepEqual([lastSaved(p)[0].trigger, lastSaved(p)[0].output], ['a★', 'x★y']);
}

// The marker itself shows alone, without a second copy of itself.
assert.equal(page([]).byId('magic-btn').textContent, '★');

// A magic key with a meaning in regular expressions is stored as ★ like any.
for (const char of ['.', '$', '(', '\\', ']', '?', '+']) {
	const p = newForm({ trigger_char: char });
	p.type('e-trig', 'ab' + char);
	p.type('e-out', `x${char}y`);
	save(p);
	assert.deepEqual(
		[lastSaved(p)[0].trigger, lastSaved(p)[0].output],
		['ab★', 'x★y'],
		'magic key ' + char
	);
}

// A trigger typed key by key: the magic key becomes a chip at the caret.
{
	const p = newForm();
	p.type('e-trig', ' a★b ');
	assert.deepEqual(shape(p, 'e-trig'), [' a', 'KBD:star', 'b ']);
	p.type('e-out', 'ok');
	save(p);
	assert.equal(lastSaved(p)[0].trigger, 'a★b', 'spaces around a trigger are dropped');
}

// Magic key typed in the middle of a text with a following node.
{
	const p = newForm();
	const field = p.byId('e-trig');
	field.append('ab', p.win.document.createTextNode('cd'));
	p.caret(field.childNodes[0], 1);
	p.insert(field, '★');
	p.fire(field, 'input', {});
	assert.deepEqual(shape(p, 'e-trig'), ['a', 'KBD:star', 'b', 'cd']);
	const selection = p.doc.selection.getRangeAt(0);
	assert.equal(selection.startContainer, field.childNodes[2], 'the caret follows the chip');
	assert.equal(selection.startOffset, 0);
}

// The magic key button inserts at the caret, or at the end without one.
{
	const p = newForm();
	const field = p.byId('e-trig');
	p.doc.selection.removeAllRanges();
	p.click('magic-btn', 0);
	assert.deepEqual(shape(p, 'e-trig'), ['KBD:star']);
	assert.ok(p.focused() === field);
	assert.equal(p.doc.selection.getRangeAt(0).startOffset, 1, 'the caret is after the chip');
	p.insert(field, 'z');
	p.caret(field.childNodes[1], 0);
	p.click('magic-btn', 0);
	assert.deepEqual(shape(p, 'e-trig'), ['KBD:star', '', 'KBD:star', 'z']);
	// A selected text is replaced; a caret in another field is left alone.
	const range = p.doc.createRange();
	const last = field.childNodes[3];
	range.setStart(last, 0);
	range.setEnd(last, 1);
	p.doc.selection.removeAllRanges();
	p.doc.selection.addRange(range);
	p.click('magic-btn', 0);
	assert.equal(last.data, '', 'the selection is replaced');
	p.caret(p.byId('e-out'), 0);
	p.click('magic-btn', 0);
	assert.equal(shape(p, 'e-trig').at(-1), 'KBD:star', 'appended to the trigger');
	assert.equal(p.byId('e-out').childNodes.length, 1, 'the replacement is untouched');
}

// Enter in the trigger moves on to the replacement; Tab is left to the page.
{
	const p = newForm();
	p.type('e-trig', 'x');
	assert.equal(p.press('e-trig', 'Tab').defaultPrevented, false);
	assert.equal(p.press('e-trig', 'Enter').defaultPrevented, true);
	assert.ok(p.focused() === p.byId('e-out'));
	assert.equal(p.sent('save').length, 0);
}

// Keys held by an input method are not taken.
for (const held of [{ isComposing: true }, { keyCode: 229 }]) {
	const p = newForm();
	p.byId('e-trig').focus();
	assert.equal(p.press('e-trig', 'Enter', held).defaultPrevented, false);
	assert.ok(p.focused() === p.byId('e-trig'));
}

/** A rich field holding chip, text, chip. */
function filled(p, id) {
	const field = p.byId(id);
	const chip = () => {
		const node = p.doc.createElement('kbd');
		node.className = 'token-chip';
		node.dataset.token = 'Left';
		node.textContent = 'Left';
		return node;
	};
	field.replaceChildren(chip(), p.doc.createTextNode('ab'), chip());
	field.focus();
	return field;
}

for (const id of ['e-trig', 'e-out']) {
	// Backspace just after a chip removes the whole chip, nothing else.
	const p = newForm();
	let field = filled(p, id);
	p.caret(field.childNodes[1], 0);
	assert.equal(p.press(field, 'Backspace').defaultPrevented, true, id);
	assert.deepEqual(shape(p, id), ['ab', 'KBD:Left']);
	field = filled(p, id);
	p.caret(field, 3);
	assert.equal(p.press(field, 'Backspace').defaultPrevented, true, id);
	assert.deepEqual(shape(p, id), ['KBD:Left', 'ab']);
	// Elsewhere the key stays the browser's.
	field = filled(p, id);
	for (const at of [
		() => p.caret(field.childNodes[1], 1),
		() => p.caret(field, 0),
		() => p.caret(field, 2),
		() => p.caret(field.childNodes[0].childNodes[0], 0),
		() => p.doc.selection.removeAllRanges(),
		() => p.caret(field.childNodes[1], 0) && p.doc.selection.getRangeAt(0).setEnd(field, 3)
	]) {
		at();
		assert.equal(p.press(field, 'Backspace').defaultPrevented, false, id);
		assert.equal(field.childNodes.length, 3, id);
	}
	// Arrows step over a chip in one press.
	const at = () => {
		const r = p.doc.selection.getRangeAt(0);
		return [r.startContainer, r.startOffset];
	};
	field = filled(p, id);
	p.caret(field.childNodes[1], 2);
	assert.equal(p.press(field, 'ArrowRight').defaultPrevented, true, id);
	assert.deepEqual(at(), [field, 3]);
	p.caret(field, 0);
	assert.equal(p.press(field, 'ArrowRight').defaultPrevented, true, id);
	assert.deepEqual(at(), [field, 1]);
	p.caret(field.childNodes[1], 0);
	assert.equal(p.press(field, 'ArrowLeft').defaultPrevented, true, id);
	assert.deepEqual(at(), [field, 0]);
	p.caret(field, 3);
	assert.equal(p.press(field, 'ArrowLeft').defaultPrevented, true, id);
	assert.deepEqual(at(), [field, 2]);
	for (const [node, offset, key, init] of [
		[field.childNodes[1], 1, 'ArrowRight'],
		[field.childNodes[1], 1, 'ArrowLeft'],
		[field, 1, 'ArrowRight'],
		[field, 3, 'ArrowRight'],
		[field, 2, 'ArrowLeft'],
		[field, 0, 'ArrowLeft'],
		[field.childNodes[1], 2, 'ArrowRight', { shiftKey: true }],
		[field.childNodes[1], 0, 'ArrowLeft', { shiftKey: true }],
		[field.childNodes[1], 2, 'ArrowUp']
	]) {
		p.caret(node, offset);
		assert.equal(p.press(field, key, init).defaultPrevented, false, `${id} ${key} ${offset}`);
		assert.deepEqual(at(), [node, offset]);
	}
	p.doc.selection.removeAllRanges();
	assert.equal(p.press(field, 'ArrowRight').defaultPrevented, false);
}

const paste = (p, id, text) =>
	p.fire(id, 'paste', {
		clipboardData: { getData: (kind) => (kind === 'text/plain' ? text : '') }
	});

// A pasted trigger replaces the selection, its magic keys as chips.
{
	const p = newForm({ trigger_char: 'ù' });
	const field = p.byId('e-trig');
	p.doc.selection.removeAllRanges();
	assert.equal(paste(p, field, 'aù').defaultPrevented, true);
	assert.deepEqual(shape(p, 'e-trig'), ['aù'], 'without a caret the text goes at the end');
	field.replaceChildren(p.doc.createTextNode('xy'));
	p.caret(field.firstChild, 1);
	paste(p, field, 'ù12ùù');
	assert.deepEqual(shape(p, 'e-trig'), ['x', 'KBD:star', '12', 'KBD:star', 'KBD:star', 'y']);
	assert.equal(p.doc.selection.getRangeAt(0).startOffset, 5, 'the caret is after the paste');
	assert.equal(p.doc.selection.getRangeAt(0).collapsed, true);
	paste(p, field, '');
	assert.equal(field.childNodes.length, 6, 'an empty clipboard changes nothing');
}

// A pasted replacement: commands become chips, a template keeps its braces.
{
	const p = newForm();
	const field = p.byId('e-out');
	p.doc.selection.removeAllRanges();
	assert.equal(p.byId('e-out-ph').style.display, 'block');
	assert.equal(paste(p, field, 'a{Left}').defaultPrevented, true);
	assert.deepEqual(shape(p, 'e-out'), ['', 'a{Left}'], 'without a caret: plain text at the end');
	assert.equal(p.byId('e-out-ph').style.display, 'none');
	field.replaceChildren(p.doc.createTextNode('xy'));
	p.caret(field.firstChild, 1);
	paste(p, field, 'a{Left}{Enter}');
	assert.deepEqual(shape(p, 'e-out'), ['x', 'a', 'KBD:Left', 'BR:enter', 'y']);
	assert.equal(p.doc.selection.getRangeAt(0).startOffset, 4);
	paste(p, field, '');
	assert.equal(field.childNodes.length, 5);
	p.click('cb-template');
	p.fire('cb-template', 'change', {});
	field.replaceChildren(p.doc.createTextNode(''));
	p.caret(field.firstChild, 0);
	paste(p, field, '{clipboard}{enter}');
	assert.deepEqual(shape(p, 'e-out'), ['', '{clipboard}', 'BR:enter', '']);
}

console.log('hotstring editor saves what is typed');
