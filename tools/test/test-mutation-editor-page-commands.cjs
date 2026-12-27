// tools/test/test-mutation-editor-page-commands.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — Writing Commands in the Replacement
 * DESCRIPTION:
 * Runs the whole editor page: a command typed between braces, the suggestions
 * that open as it is typed, the grid of special commands, Enter in the
 * replacement, and the caret kept outside a chip.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openPage, payload, strings } = require('./lib/mutation-editor-page.cjs');

function newForm(options) {
	const p = openPage(options).open(
		payload([{ name: 'a', description: 'Alpha', entries: [], _exp: true }])
	);
	p.click(p.$('.btn-add'));
	p.tick(80);
	p.type('e-trig', 'x');
	p.byId('e-out').focus();
	return p;
}
// The empty texts a deletion leaves are invisible: they are left out.
const shape = (p) =>
	p
		.byId('e-out')
		.childNodes.filter((n) => (n.nodeType === 3 ? n.data : !n.dataset.filler))
		.map((n) => {
			if (n.nodeType === 3) return n.textContent;
			return `${n.tagName}:${n.dataset.token || (n.dataset.enter && 'enter') || ''}`;
		});
const saved = (p) => {
	p.click(p.$('#entry-modal button[onclick="saveEntry(false)"]'));
	return p.sent('save').at(-1).sections.a.entries[0].output;
};
const popup = (p) => p.byId('ac-popup');
const offered = (p) => popup(p).children.map((o) => o.textContent);
const active = (p) => popup(p).children.map((o) => o.getAttribute('aria-selected'));
const isOpen = (p) => popup(p).classList.contains('on');
const caretAt = (p) => {
	const r = p.doc.selection.getRangeAt(0);
	return [r.startContainer, r.startOffset];
};

const ALL = [
	'Left',
	'Right',
	'Up',
	'Down',
	'Home',
	'End',
	'Tab',
	'BackSpace',
	'Delete',
	'Escape',
	'Enter'
];

// A command typed in full becomes its chip as the closing brace lands.
{
	const p = newForm();
	p.type('e-out', 'a{left}b');
	assert.deepEqual(shape(p), ['a', 'KBD:Left', 'b']);
	assert.equal(saved(p), 'a{Left}b');
}
{
	const p = newForm();
	p.type('e-out', 'a{return}b');
	assert.deepEqual(shape(p), ['a', 'BR:enter', 'b']);
	assert.equal(p.byId('e-out').textContent, 'ab');
	assert.equal(saved(p), 'a{Enter}b');
}
// The caret stays where the command was typed, before the text that follows.
{
	const p = newForm();
	p.byId('e-out').replaceChildren(p.doc.createTextNode('{escz'));
	p.caret(p.byId('e-out').firstChild, 4);
	p.type('e-out', '}');
	assert.deepEqual(shape(p), ['KBD:Escape', 'z']);
	assert.equal(caretAt(p)[1], 2, 'after the chip');
}
// What is not a command stays text: an unknown name, a selection, a template.
{
	const p = newForm();
	p.type('e-out', '{foo}{constructor}{ left}{}');
	assert.deepEqual(shape(p), ['{foo}{constructor}{ left}{}']);
	assert.equal(isOpen(p), false);
}
{
	const p = newForm();
	const node = p.doc.createTextNode('{left}');
	p.byId('e-out').replaceChildren(node);
	const convert = () => {
		p.fire('e-out', 'input', {});
		return shape(p);
	};
	const range = p.caret(node, 6);
	range.setStart(node, 0);
	assert.deepEqual(convert(), ['{left}'], 'a selection is left alone');
	p.caret(p.byId('e-out'), 1);
	assert.deepEqual(convert(), ['{left}'], 'no text under the caret');
	p.doc.selection.removeAllRanges();
	assert.deepEqual(convert(), ['{left}'], 'no caret');
	p.caret(node, 5);
	assert.deepEqual(convert(), ['{left}'], 'the brace is after the caret');
	p.caret(node, 6);
	for (const held of [{ isComposing: true }]) {
		p.fire('e-out', 'input', held);
		assert.deepEqual(shape(p), ['{left}'], 'an input method owns the field');
	}
	p.fire(p.doc, 'compositionstart', {});
	p.fire('e-out', 'input', {});
	assert.deepEqual(shape(p), ['{left}'], 'composing');
	p.fire(p.doc, 'compositionend', {});
	p.fire('e-out', 'keyup', { key: '}' });
	assert.deepEqual(shape(p), ['KBD:Left'], 'the keyup of } converts too');
}

// Suggestions open on a brace and narrow as the name is typed.
{
	const p = newForm();
	p.type('e-out', 'a{');
	assert.equal(isOpen(p), true);
	assert.deepEqual(offered(p), ALL);
	assert.deepEqual(active(p), ['true', ...Array(10).fill('false')]);
	assert.equal(popup(p).style.left, '100px');
	assert.equal(popup(p).style.top, '220px', 'under the caret, with a gap');
	const options = popup(p).children;
	assert.deepEqual(
		options.map((o) => [o.tagName, o.id, o.getAttribute('role'), o.className]),
		ALL.map((_, i) => ['LI', 'ac-option-' + i, 'option', i ? 'ac-item' : 'ac-item active'])
	);
	const described = () => p.byId('e-out').getAttribute('aria-activedescendant');
	assert.equal(described(), 'ac-option-0');
	assert.equal(p.press('e-out', 'ArrowDown').defaultPrevented, true);
	p.fire('e-out', 'keyup', { key: 'ArrowDown' });
	assert.equal(described(), 'ac-option-1', 'the keyup keeps the highlighted one');
	assert.deepEqual(active(p).slice(0, 3), ['false', 'true', 'false']);
	assert.equal(popup(p).children[1].className, 'ac-item active');
	assert.equal(popup(p).children[0].className, 'ac-item');
	for (const [key, index] of [
		['ArrowRight', 2],
		['ArrowLeft', 1],
		['ArrowUp', 0],
		['ArrowUp', 10],
		['ArrowDown', 0]
	]) {
		assert.equal(p.press('e-out', key).defaultPrevented, true, key);
		p.fire('e-out', 'keyup', { key });
		assert.equal(described(), 'ac-option-' + index, key);
		assert.equal(active(p)[index], 'true');
	}
	p.type('e-out', 'E');
	assert.deepEqual(offered(p), ['End', 'Escape', 'Enter'], 'the case is ignored');
	p.type('e-out', 'n');
	assert.deepEqual(offered(p), ['End', 'Enter']);
	p.type('e-out', 'q');
	assert.equal(isOpen(p), false);
	assert.equal(described(), null);
}

// Tab, Enter and the mouse put the highlighted command in place of what was typed.
for (const how of ['Tab', 'Enter', 'mouse']) {
	const p = newForm();
	p.type('e-out', 'a{le');
	assert.deepEqual(offered(p), ['Left']);
	if (how === 'mouse') {
		const down = p.fire(popup(p).children[0], 'mousedown', {});
		assert.equal(down.defaultPrevented, true, 'the field keeps the focus');
	} else assert.equal(p.press('e-out', how).defaultPrevented, true);
	assert.deepEqual(shape(p), ['a', 'KBD:Left'], how);
	assert.equal(isOpen(p), false);
	p.insert('e-out', 'z');
	assert.equal(saved(p), 'a{Left}z', 'typing goes on after the chip');
}
{
	const p = newForm();
	p.type('e-out', 'a{ent');
	p.press('e-out', 'Tab');
	assert.deepEqual(shape(p), ['a', 'BR:enter']);
	assert.equal(p.byId('e-out-ph').style.display, 'none');
	p.insert('e-out', 'z');
	assert.equal(saved(p), 'a{Enter}z');
}
// The second choice, applied from the keyboard.
{
	const p = newForm();
	p.type('e-out', '{e');
	p.press('e-out', 'ArrowDown');
	p.press('e-out', 'Enter');
	assert.deepEqual(shape(p), ['KBD:Escape']);
}
// Ctrl and Cmd + Enter save instead of taking the suggestion.
for (const held of ['ctrlKey', 'metaKey']) {
	const p = newForm();
	p.type('e-out', '{le');
	assert.equal(p.press('e-out', 'Enter', { [held]: true }).defaultPrevented, true);
	assert.equal(p.sent('save').at(-1).sections.a.entries[0].output, '{le');
}
// Escape, a click elsewhere and leaving the field close the suggestions only.
for (const close of [
	(p) => assert.equal(p.press('e-out', 'Escape').defaultPrevented, true),
	(p) => p.click('e-trig', 0),
	(p) => p.fire('e-out', 'blur', {})
]) {
	const p = newForm();
	p.type('e-out', '{le');
	close(p);
	assert.equal(isOpen(p), false);
	assert.deepEqual(shape(p), ['{le']);
	assert.equal(p.byId('entry-modal').classList.contains('on'), true);
	// The keys are the field's again.
	p.byId('e-out').focus();
	assert.equal(p.press('e-out', 'ArrowDown').defaultPrevented, false);
	assert.equal(p.press('e-out', 'Tab').defaultPrevented, false);
}
// A click inside the list keeps it.
{
	const p = newForm();
	p.type('e-out', '{le');
	p.click(popup(p), 0);
	assert.equal(isOpen(p), true);
}
// A caret moved out of the braces closes the list on the next key.
{
	const p = newForm();
	p.type('e-out', '{le');
	p.caret(p.byId('e-out').firstChild, 0);
	p.fire('e-out', 'keyup', { key: 'x' });
	assert.equal(isOpen(p), false);
}
// A suggestion picked after the caret left the braces inserts at the caret.
{
	const p = newForm();
	p.type('e-out', '{le');
	const option = popup(p).children[0];
	p.caret(p.byId('e-out').firstChild, 0);
	p.fire(option, 'mousedown', {});
	assert.deepEqual(shape(p), ['KBD:Left', '{le']);
}

// Enter starts a new line; the caret goes after the break.
{
	const p = newForm();
	p.type('e-out', 'ab');
	p.caret(p.byId('e-out').firstChild, 1);
	assert.equal(p.press('e-out', 'Enter').defaultPrevented, true);
	assert.deepEqual(shape(p), ['a', 'BR:enter', 'b']);
	p.insert('e-out', 'z');
	assert.equal(saved(p), 'a{Enter}zb');
}
{
	const p = newForm();
	p.doc.selection.removeAllRanges();
	p.press('e-out', 'Enter');
	assert.deepEqual(shape(p), ['BR:enter'], 'a break, and somewhere to type after it');
	assert.equal(p.byId('e-out-ph').style.display, 'none');
}
// A break left alone by the browser in an emptied field is not a command.
{
	const p = newForm();
	p.byId('e-out').replaceChildren(
		p.doc.createTextNode('a'),
		p.doc.createElement('br'),
		p.doc.createElement('br')
	);
	assert.equal(saved(p), 'a');
}
{
	const p = newForm();
	p.byId('e-out').replaceChildren(
		p.doc.createTextNode('a'),
		p.doc.createElement('br'),
		p.doc.createTextNode('b')
	);
	assert.equal(saved(p), 'a{Enter}b', 'a break inside the text is one');
}
// Text the browser wraps in an element is kept.
{
	const p = newForm();
	const wrap = p.doc.createElement('div');
	wrap.textContent = 'kept';
	p.byId('e-out').replaceChildren(wrap);
	assert.equal(saved(p), 'kept');
}

// The grid of special commands, grouped under headings.
{
	const p = newForm();
	const block = p.byId('cmd-block');
	assert.deepEqual(
		block.children.map((n) => (n.tagName === 'BUTTON' ? n.title : n.tagName + n.textContent)),
		[
			'H3Arrows',
			...['{Left} — left', '{Right} — right', '{Up} — up', '{Down} — down'],
			'HR',
			'H3Navigation',
			'{Home} — line start',
			'{End} — line end',
			'{Tab} — tab',
			'{Escape} — Escape',
			'HR',
			'H3Edition',
			'{BackSpace} — delete ←',
			'{Delete} — delete →',
			'{Enter} — new line'
		]
	);
	assert.deepEqual(
		['cmd-sep', 'cmd-grp-lbl', 'cmd-ref'],
		['hr', 'h3', 'button'].map((tag) => block.querySelector(tag).className)
	);
	const buttons = block.querySelectorAll('button');
	assert.deepEqual(
		buttons.map((b) => b.querySelector('b').textContent),
		['←', '→', '↑', '↓', 'Home', 'End', '⇥', 'Esc', '⌫', '⌦', '↩']
	);
	assert.deepEqual(
		buttons.map((b) => b.querySelector('b').classList.contains('cmd-sym-word')),
		[false, false, false, false, true, true, false, true, false, false, false]
	);
	assert.deepEqual(
		buttons.map((b) => b.querySelector('kbd').textContent),
		ALL.slice(0, 4).concat(['Home', 'End', 'Tab', 'Escape', 'BackSpace', 'Delete', 'Enter'])
	);
	for (const b of buttons) {
		assert.equal(b.type, 'button');
		assert.equal(b.querySelector('b').getAttribute('aria-hidden'), 'true');
		assert.equal(b.querySelector('b').dataset.tok, b.querySelector('kbd').textContent);
		assert.equal(p.fire(b, 'mousedown', {}).defaultPrevented, true);
	}
	// A click inserts at the caret, the keyboard as the mouse.
	p.type('e-out', 'ab');
	p.caret(p.byId('e-out').firstChild, 1);
	p.click(buttons[0], 0);
	assert.deepEqual(shape(p), ['a', 'KBD:Left', 'b']);
	assert.ok(p.focused() === p.byId('e-out'));
	assert.deepEqual(caretAt(p), [p.byId('e-out'), 2]);
	p.click(buttons[10], 0);
	assert.deepEqual(shape(p), ['a', 'KBD:Left', 'BR:enter', 'b']);
	// A selection is replaced; with a caret elsewhere the chip goes at the end.
	const last = p.byId('e-out').childNodes[3];
	const range = p.caret(last, 0);
	range.setEnd(last, 1);
	p.click(buttons[6], 0);
	assert.deepEqual(shape(p), ['a', 'KBD:Left', 'BR:enter', 'KBD:Tab']);
	p.caret(p.byId('e-trig'), 0);
	p.click(buttons[4], 0);
	assert.equal(shape(p).at(-1), 'KBD:Home');
	assert.ok(caretAt(p)[0] === p.byId('e-out'));
	assert.equal(caretAt(p)[1], p.byId('e-out').childNodes.length, 'the caret follows the chip');
	p.doc.selection.removeAllRanges();
	p.click(buttons[5], 0);
	assert.equal(shape(p).at(-1), 'KBD:End');
	assert.equal(p.byId('e-out-ph').style.display, 'none');
}
// Without a translation the grid still reads in English.
{
	const bare = Object.fromEntries(
		Object.entries(strings).filter(([key]) => !key.startsWith('editor.hotstrings.cmd_'))
	);
	const p = newForm({ strings: bare });
	const block = p.byId('cmd-block');
	assert.deepEqual(
		block.querySelectorAll('h3').map((n) => n.textContent),
		['Arrows', 'Navigation', 'Edition']
	);
	assert.deepEqual(
		block.querySelectorAll('button').map((n) => n.title.split(' — ')[1]),
		[
			'left',
			'right',
			'up',
			'down',
			'line start',
			'line end',
			'tab',
			'Escape',
			'delete ←',
			'delete →',
			'new line'
		]
	);
}

// A caret the browser puts inside a chip is moved after it.
{
	const p = newForm();
	p.type('e-out', '{left}');
	const chip = p.byId('e-out').childNodes[1];
	const fire = () => p.fire(p.doc, 'selectionchange', {});
	for (const inside of [chip.firstChild, chip]) {
		p.caret(inside, 0);
		fire();
		assert.deepEqual(caretAt(p), [p.byId('e-out'), 2]);
	}
	p.caret(chip.firstChild, 0).setEnd(chip.firstChild, 2);
	fire();
	assert.deepEqual(caretAt(p), [chip.firstChild, 0], 'a selection stays');
	p.caret(p.byId('e-out').firstChild, 0);
	fire();
	assert.deepEqual(caretAt(p), [p.byId('e-out').firstChild, 0], 'ordinary text stays');
	p.fire(p.doc, 'compositionstart', {});
	p.caret(chip.firstChild, 0);
	fire();
	assert.deepEqual(caretAt(p), [chip.firstChild, 0], 'not while composing');
	p.doc.selection.removeAllRanges();
	p.fire(p.doc, 'compositionend', {});
	fire();
	assert.equal(p.doc.selection.rangeCount, 0);
}

// An input method's keys are not taken by the replacement field.
for (const held of [{ isComposing: true }, { keyCode: 229 }]) {
	const p = newForm();
	p.type('e-out', '{le');
	assert.equal(p.press('e-out', 'Enter', held).defaultPrevented, false);
	p.caret(p.byId('e-out').firstChild, 0);
	p.fire('e-out', 'keyup', { key: 'x', ...held });
	assert.equal(isOpen(p), true, 'the keyup is ignored too');
}

console.log('hotstring editor writes commands as typed');
