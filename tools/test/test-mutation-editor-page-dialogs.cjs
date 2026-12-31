// tools/test/test-mutation-editor-page-dialogs.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — Dialogs and the Keyboard
 * DESCRIPTION:
 * Runs the whole editor page: a dialog makes the page behind it inert, takes the
 * focus and gives it back; Enter, Escape and a click beside a dialog answer it;
 * the trigger field tells the host when it records the keys.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openPage, entry, payload } = require('./lib/mutation-editor-page.cjs');

const page = () =>
	openPage().open(
		payload([
			{ name: 'a', description: 'Alpha', entries: [entry('b', '2')], _exp: true },
			{ name: 'c', entries: [], _exp: true }
		])
	);
const isOpen = (p, id) => p.byId(id).classList.contains('on');
const open = (p) =>
	['msg-modal', 'confirm-modal', 'sec-modal', 'entry-modal'].filter((id) => isOpen(p, id));
const inert = (p) =>
	p.doc.body.children.filter((c) => c.tagName !== 'SCRIPT' && c.inert).map((c) => c.id);
const live = (p) =>
	p.doc.body.children.filter((c) => c.tagName !== 'SCRIPT' && !c.inert).map((c) => c.id);
const focused = (p, node, message) =>
	assert.ok(p.focused() === (typeof node === 'string' ? p.byId(node) : node), message);
const addSection = (p) => p.click(p.$('#more-menu button[onclick="showAddSec()"]'));

// Behind the form everything is inert, the suggestion list aside; closing it
// makes the page live again and gives the focus back to what opened it.
{
	const p = page();
	const opener = p.$('.btn-add');
	p.click(opener);
	assert.deepEqual(live(p), ['ac-popup', 'entry-modal']);
	assert.ok(p.byId('app').inert);
	assert.ok(p.byId('entry-modal').contains(p.focused()), 'the focus is in the dialog');
	p.press(p.focused(), 'Escape');
	assert.deepEqual(open(p), []);
	assert.deepEqual(inert(p), []);
	focused(p, opener, 'the opener has the focus again');
	for (const script of p.doc.body.children.filter((c) => c.tagName === 'SCRIPT'))
		assert.equal(script.hasAttribute('inert'), false, 'scripts are left alone');
}
// An opener no longer on the page is not focused.
{
	const p = page();
	const opener = p.$('.trig-lbl');
	p.click(opener);
	p.byId('e-out').textContent = 'changed';
	p.press('e-out', 'Enter', { ctrlKey: true });
	assert.equal(opener.isConnected, false);
	assert.ok(p.focused() !== opener);
}
// A confirmation over the form: only it is live, and the form is again after.
{
	const p = page();
	p.click(p.$$('.btn-add')[1]);
	p.byId('e-trig').textContent = 'b';
	p.byId('e-out').textContent = 'y';
	const save = p.$('#entry-modal button[onclick="saveEntry(false)"]');
	p.click(save);
	assert.deepEqual(open(p), ['confirm-modal', 'entry-modal']);
	assert.deepEqual(live(p), ['ac-popup', 'confirm-modal']);
	focused(p, 'confirm-cancel', 'the safe answer first');
	p.press('confirm-cancel', 'Escape');
	assert.deepEqual(open(p), ['entry-modal']);
	assert.deepEqual(live(p), ['ac-popup', 'entry-modal']);
	focused(p, save, 'back to the button that asked');
}
// A dialog opened twice is closed once, and its first opener gets the focus.
{
	const p = page();
	const opener = p.$('#more-menu button[onclick="showAddSec()"]');
	p.click(opener);
	p.run("openModal('sec-modal')");
	p.run("closeModal('sec-modal')");
	assert.deepEqual(inert(p), []);
	focused(p, opener);
	p.run("closeModal('sec-modal')");
	focused(p, opener, 'closing a closed dialog moves nothing');
}
// A form opened from a dialog that stays: its opener is behind it, inert.
{
	const p = page();
	addSection(p);
	const inSection = p.focused();
	p.run("showAlert('hello')");
	assert.equal(p.byId('msg-text').textContent, 'hello');
	p.run("closeModal('sec-modal')");
	assert.ok(p.focused() !== p.byId('sec-id'));
	p.run("closeModal('msg-modal')");
	assert.ok(inSection, 'a focus was held');
}
// The focus a caller already placed inside a dialog is left where it is.
{
	const p = page();
	p.click(p.$('.btn-add'));
	p.byId('e-prio').focus();
	p.run("openModal('entry-modal')");
	focused(p, 'e-prio');
}

// The forms focus their first field after they are drawn, unless the user moved.
{
	const p = page();
	p.click(p.$('.btn-add'));
	const first = p.focused();
	p.byId('e-prio').focus();
	p.tick(80);
	focused(p, 'e-prio', 'a field clicked meanwhile keeps the focus');
	p.run("closeModal('entry-modal')");
	p.click(p.$('.btn-add'));
	p.tick(79);
	focused(p, first);
	p.tick(1);
	focused(p, 'e-trig');
}
{
	const p = page();
	p.click(p.$('.btn-add'));
	p.focused().blur();
	p.tick(80);
	focused(p, 'e-trig', 'a focus lost to the page is still given');
}
// A click on a part of a row opens the form on that part.
for (const [part, field, extra] of [
	['[data-f="trig"]', 'e-trig'],
	['[data-f="out"]', 'e-out'],
	['[data-f="prio"]', 'e-prio', { priority: 4 }],
	['[data-f="cb-word"]', 'cb-word', { is_word: false }],
	['[data-f="cb-auto"]', 'cb-auto'],
	['[data-f="cb-final"]', 'cb-final', { final_result: true }],
	['[data-f="e-action"]', 'e-trig', { action: 'x' }],
	['.e-out-cell', 'e-trig']
]) {
	const p = openPage().open(
		payload([{ name: 'a', entries: [entry('bb', 'out', extra)], _exp: true }])
	);
	p.click(p.$(part), 1);
	assert.equal(isOpen(p, 'entry-modal'), true, part);
	p.tick(79);
	if (field !== 'e-trig') assert.ok(p.focused() !== p.byId(field), 'not yet: ' + part);
	p.tick(1);
	focused(p, field, part);
	if (field !== 'e-out' && field !== 'e-trig') continue;
	const range = p.doc.selection.getRangeAt(0);
	assert.ok(range.startContainer === p.byId(field), 'the caret is in the field');
	assert.equal(range.collapsed, true);
	assert.equal(range.startOffset, p.byId(field).childNodes.length, 'after its text');
}

// The message box closes on Enter or Escape, not on other keys or while composing.
for (const [key, held, closes] of [
	['Enter', {}, true],
	['Escape', {}, true],
	[' ', {}, false],
	['Enter', { isComposing: true }, false],
	['Escape', { keyCode: 229 }, false]
]) {
	const p = page();
	p.run("showAlert('m')");
	p.press('msg-modal', key, held);
	assert.equal(isOpen(p, 'msg-modal'), !closes, key);
}
{
	const p = page();
	p.run("showAlert('m')");
	p.click(p.$('#msg-modal button'));
	assert.equal(isOpen(p, 'msg-modal'), false);
}

// The confirmation: Escape cancels, Enter answers yes outside its buttons.
const asked = () => {
	const p = page();
	p.choose(p.$('.e-more'), 'delete');
	return p;
};
{
	const p = asked();
	const event = p.press('confirm-modal', 'Enter');
	assert.equal(event.defaultPrevented, true);
	assert.equal(p.sent('save').length, 1);
	assert.equal(isOpen(p, 'confirm-modal'), false);
}
{
	const p = asked();
	const event = p.press('confirm-cancel', 'Enter');
	assert.equal(event.defaultPrevented, false, 'the button answers its own Enter');
	assert.equal(p.sent('save').length, 0);
	assert.equal(isOpen(p, 'confirm-modal'), true);
	p.press('confirm-modal', 'a');
	for (const held of [{ isComposing: true }, { keyCode: 229 }])
		p.press('confirm-modal', 'Enter', held);
	assert.equal(isOpen(p, 'confirm-modal'), true);
	p.press('confirm-modal', 'Escape');
	assert.equal(isOpen(p, 'confirm-modal'), false);
	p.run('runConfirm()');
	assert.equal(p.sent('save').length, 0, 'a canceled question has no action left');
}
// A click beside a dialog closes it; beside the confirmation it cancels.
for (const id of ['msg-modal', 'sec-modal', 'entry-modal', 'confirm-modal']) {
	const p = page();
	const opened = {
		'msg-modal': () => p.run("showAlert('m')"),
		'sec-modal': () => addSection(p),
		'entry-modal': () => p.click(p.$('.btn-add')),
		'confirm-modal': () => p.choose(p.$('.e-more'), 'delete')
	};
	opened[id]();
	p.click(p.byId(id).querySelector('.modal'), 0);
	assert.equal(isOpen(p, id), true, 'a click inside keeps it: ' + id);
	p.click(id, 0);
	assert.equal(isOpen(p, id), false, id);
	p.run('runConfirm()');
	assert.equal(p.sent('save').length, 0, id);
}
// An alternative of a question runs it once, and only the shown ones do.
{
	const p = page();
	p.run("showConfirm('q', () => persist(), { alternatives: [{ label: 'x', run: () => {} }] })");
	p.click('confirm-alt-1', 0);
	assert.equal(isOpen(p, 'confirm-modal'), false);
	p.run('runConfirm()');
	assert.equal(p.sent('save').length, 0, 'the main action is dropped with it');
	p.run("showConfirm('q', () => persist())");
	assert.equal(p.byId('confirm-alt-1').hidden, true);
	p.click('confirm-alt-1', 0);
	assert.equal(isOpen(p, 'confirm-modal'), false);
	assert.equal(p.sent('save').length, 0);
}
// A dropped question leaves no alternative behind.
for (const drop of ['cancelConfirm()', 'runConfirm()']) {
	const p = page();
	p.run("showConfirm('q', () => {}, { alternatives: [{ label: 'x', run: () => persist() }] })");
	p.run(drop);
	p.click('confirm-alt-1', 0);
	assert.equal(p.sent('save').length, 0, drop);
}
// A warning names the dialog; an ordinary question does not.
{
	const p = page();
	const dialog = () => p.$('#confirm-modal [role="alertdialog"]');
	p.run("showConfirm('q <b>bold</b>', () => {}, { isWarning: true, okLabel: 'Go' })");
	assert.equal(dialog().getAttribute('aria-labelledby'), 'confirm-title');
	assert.equal(p.byId('confirm-title').hidden, false);
	assert.equal(p.byId('confirm-ok').textContent, 'Go');
	assert.equal(p.$('#confirm-text b').textContent, 'bold');
	p.run("showConfirm('q', () => {})");
	assert.equal(dialog().hasAttribute('aria-labelledby'), false);
	assert.equal(p.byId('confirm-title').hidden, true);
}

// The section form: Enter saves, Escape closes, a button keeps its own Enter.
{
	const p = page();
	addSection(p);
	p.byId('sec-id').value = 'd';
	for (const held of [{ isComposing: true }, { keyCode: 229 }]) {
		p.press('sec-id', 'Enter', held);
		p.press('sec-id', 'Escape', held);
	}
	assert.equal(isOpen(p, 'sec-modal'), true);
	const cancel = p.$('#sec-modal button[onclick="closeModal(\'sec-modal\')"]');
	assert.equal(p.press(cancel, 'Enter').defaultPrevented, false);
	assert.equal(p.sent('save').length, 0);
	assert.equal(p.press('sec-id', 'Enter').defaultPrevented, true);
	assert.equal(p.sent('save').length, 1);
	assert.equal(isOpen(p, 'sec-modal'), false);
	addSection(p);
	p.press('sec-id', 'Escape');
	assert.equal(isOpen(p, 'sec-modal'), false);
}
// The entry form ignores the Escape of an input method.
{
	const p = page();
	p.click(p.$('.btn-add'));
	for (const held of [{ isComposing: true }, { keyCode: 229 }])
		p.press('entry-modal', 'Escape', held);
	p.press('entry-modal', 'Enter');
	assert.equal(isOpen(p, 'entry-modal'), true);
}

// Only the trigger field tells the host that it records the keys, once per change.
{
	const p = page();
	const told = () => p.sent('window_focus').map((d) => d.focused);
	p.click(p.$('.btn-add'));
	p.byId('e-out').focus();
	p.byId('e-trig').focus();
	const before = told().length;
	assert.equal(told().at(-1), true);
	p.fire('e-trig', 'focusin', {});
	assert.equal(told().length, before, 'said once');
	p.byId('e-out').focus();
	assert.equal(told().at(-1), false);
	const after = told().length;
	p.fire('e-out', 'focusout', {});
	p.byId('e-prio').focus();
	assert.equal(told().length, after);
	// The window losing the focus releases the field; an element's blur does not.
	p.byId('e-trig').focus();
	p.fire('e-prio', 'blur', {});
	assert.equal(told().at(-1), true);
	p.fire(p.win, 'blur', {});
	assert.equal(told().at(-1), false);
	p.fire('e-trig', 'focusin', {});
	p.fire(p.doc, 'blur', {});
	assert.equal(told().at(-1), false);
	assert.deepEqual(told().slice(-2), [true, false]);
}

// The page says it is ready and asks for the drafts once the data is there.
{
	const p = openPage();
	assert.deepEqual(
		p.host.map((m) => [m.action, m.data]),
		[['ready', {}]]
	);
	p.open(payload([]));
	assert.equal(p.sent('store_read').length, 1);
}

console.log('hotstring editor dialogs keep and return the focus');
