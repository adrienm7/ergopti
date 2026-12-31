// tools/test/test-mutation-editor-page-entries.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — Adding, Changing and Removing Hotstrings
 * DESCRIPTION:
 * Runs the whole editor page: a hotstring added, edited and deleted, a refused
 * form that keeps what was typed, a trigger already taken, and the order the
 * entries are kept in.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openPage, entry, payload, strings } = require('./lib/mutation-editor-page.cjs');

const said = (key) => strings['editor.hotstrings.' + key];
const two = () => [
	{ name: 'a', description: 'Alpha', entries: [entry('b', '2'), entry('d', '4')], _exp: true },
	{ name: 'n', entries: [entry('n1', 'x')], _exp: true }
];
const page = (sections = two(), extra = {}) => openPage().open(payload(sections, extra));
const edit = (p, i) => p.click(p.$$('.trig-lbl')[i]);
const add = (p, i = 0) => p.click(p.$$('.btn-add')[i]);
const button = (p, call) => p.click(p.$(`#entry-modal button[onclick="${call}"]`));
const save = (p) => button(p, 'saveEntry(false)');
const ok = (p) => p.click('confirm-ok', 0);
const cancel = (p) => p.click('confirm-cancel', 0);
const isOpen = (p, id) => p.byId(id).classList.contains('on');
const library = (p) => {
	const sent = p.sent('save').at(-1);
	return sent.sections_order.map((name) => sent.sections[name].entries.map((e) => e.trigger));
};
const rows = (p) => p.$$('.trig-lbl').map((b) => b.textContent);
const counts = (p) => p.$$('.sec-cnt').map((s) => s.textContent);
const fillNew = (p, trigger, output) => {
	p.type('e-trig', trigger);
	p.type('e-out', output);
};

// A new hotstring takes its place in order and the form closes.
{
	const p = page();
	add(p);
	assert.equal(isOpen(p, 'entry-modal'), true);
	assert.equal(
		p.byId('entry-modal-title').textContent,
		said('add_entry_title').replace('%s', 'Alpha')
	);
	fillNew(p, 'c', 'three');
	save(p);
	assert.equal(isOpen(p, 'entry-modal'), false);
	assert.equal(p.sent('save').length, 1);
	assert.deepEqual(library(p), [['b', 'c', 'd'], ['n1']]);
	assert.deepEqual(rows(p), ['b', 'c', 'd', 'n1']);
	assert.deepEqual(counts(p), ['3', '1']);
	assert.equal(p.sent('close').length, 0);
}
// A section without a description is named by its identifier.
{
	const p = page();
	add(p, 1);
	assert.equal(p.byId('entry-modal-title').textContent, said('add_entry_title').replace('%s', 'n'));
}

// Edited in place: the other entries stay, the renamed one moves in order.
{
	const p = page();
	edit(p, 0);
	assert.equal(
		p.byId('entry-modal-title').textContent,
		said('edit_entry_title').replace('%s', 'Alpha')
	);
	assert.equal(p.byId('e-trig').textContent, 'b');
	assert.equal(p.byId('e-out').textContent, '2');
	p.byId('e-trig').textContent = 'e';
	save(p);
	assert.deepEqual(library(p), [['d', 'e'], ['n1']]);
	assert.equal(p.sent('save').at(-1).sections.a.entries[1].output, '2');
	edit(p, 2);
	assert.equal(
		p.byId('entry-modal-title').textContent,
		said('edit_entry_title').replace('%s', 'n')
	);
	// Saving an entry under its own trigger asks nothing.
	save(p);
	assert.equal(isOpen(p, 'confirm-modal'), false);
	assert.equal(p.sent('save').length, 2);
}

// A form without a trigger or a replacement says why and keeps what was typed.
{
	const p = page();
	add(p);
	p.type('e-out', 'kept');
	save(p);
	assert.equal(isOpen(p, 'entry-modal'), true);
	assert.equal(p.sent('save').length, 0);
	assert.equal(p.byId('trig-err').textContent, said('err_trigger_empty'));
	assert.equal(p.byId('trig-err').classList.contains('on'), true);
	assert.equal(p.byId('e-trig').classList.contains('field-error'), true);
	assert.equal(p.byId('e-out').textContent, 'kept');
	p.byId('e-out').focus();
	p.tick(0);
	assert.ok(p.focused() === p.byId('e-trig'), 'the field to correct');
	// Typing clears the reason.
	p.type('e-trig', 'x');
	assert.equal(p.byId('trig-err').textContent, '');
	assert.equal(p.byId('trig-err').classList.contains('on'), false);
	assert.equal(p.byId('e-trig').classList.contains('field-error'), false);
	p.byId('e-out').textContent = '   ';
	save(p);
	assert.equal(p.byId('out-err').textContent, said('err_output_empty'));
	assert.equal(p.byId('out-err').classList.contains('on'), true);
	assert.equal(p.byId('e-out').classList.contains('field-error'), true);
	assert.equal(p.byId('e-trig').textContent, 'x');
	p.byId('e-trig').focus();
	p.tick(0);
	assert.ok(p.focused() === p.byId('e-out'));
	p.type('e-out', 'y');
	assert.equal(p.byId('out-err').textContent, '');
	assert.equal(p.byId('e-out').classList.contains('field-error'), false);
	// Closed with a refusal shown, reopened clean.
	p.byId('e-out').textContent = '';
	save(p);
	button(p, "closeModal('entry-modal')");
	assert.equal(p.byId('out-err').textContent, '');
	assert.equal(p.byId('e-out').classList.contains('field-error'), false);
}
// An action entry may type nothing.
{
	const p = page(two(), { actions: [{ value: 'shot', label: 'Shot' }] });
	add(p);
	p.type('e-trig', 'x');
	p.byId('e-action').value = 'a:shot';
	save(p);
	assert.equal(p.sent('save').at(-1).sections.a.entries.at(-1).output, '');
}
// The reasons are in English without their translations.
{
	const bare = Object.fromEntries(
		Object.entries(strings).filter(([key]) => !key.startsWith('editor.hotstrings.err_'))
	);
	const p = openPage({ strings: bare }).open(payload(two()));
	add(p);
	save(p);
	assert.equal(p.byId('trig-err').textContent, 'The trigger is required.');
	p.type('e-trig', 'x');
	save(p);
	assert.equal(p.byId('out-err').textContent, 'The replacement is required.');
}

// Ctrl+Shift+Enter saves and opens an empty form of the same section.
for (const held of ['ctrlKey', 'metaKey']) {
	const p = page();
	add(p, 1);
	fillNew(p, 'm', 'one');
	assert.equal(p.press('e-out', 'Enter', { shiftKey: true, [held]: true }).defaultPrevented, true);
	assert.equal(isOpen(p, 'entry-modal'), true);
	assert.equal(p.byId('e-trig').textContent, '');
	assert.equal(p.byId('e-out').textContent, '');
	assert.equal(p.byId('entry-modal-title').textContent, said('add_entry_title').replace('%s', 'n'));
	p.byId('e-out').focus();
	p.tick(49);
	assert.ok(p.focused() === p.byId('e-out'));
	fillNew(p, 'o', 'two');
	save(p);
	assert.deepEqual(library(p), [
		['b', 'd'],
		['m', 'n1', 'o']
	]);
}
{
	const p = page();
	add(p);
	fillNew(p, 'm', 'one');
	p.press('e-out', 'Enter', { shiftKey: true, ctrlKey: true });
	p.tick(50);
	assert.ok(p.focused() === p.byId('e-trig'), 'the next one starts at its trigger');
}

// Opened by the shortcut with auto-close, a saved hotstring closes the window.
for (const [openMode, autoClose, closes] of [
	['shortcut', true, 1],
	['shortcut', false, 0],
	['menu', true, 0]
]) {
	const p = page(two(), { open_mode: openMode, auto_close: autoClose });
	add(p);
	fillNew(p, 'x', 'y');
	save(p);
	assert.equal(p.sent('close').length, closes, openMode + ' ' + autoClose);
}

// A new entry of a collapsed section shows it.
{
	const p = page([{ name: 'a', entries: [] }], { default_section: 'a', open_mode: 'shortcut' });
	p.tick(300);
	fillNew(p, 'x', 'y');
	save(p);
	assert.deepEqual(rows(p), ['x']);
}

// A new entry gets a row identity where the host tracks them; an edit keeps it.
{
	const p = page([{ name: 'a', entries: [entry('b', '2', { origin_id: 'r7' })], _exp: true }], {
		row_identity: true
	});
	add(p);
	fillNew(p, 'x', 'y');
	save(p);
	add(p);
	fillNew(p, 'z', 'y');
	save(p);
	edit(p, 0);
	p.byId('e-out').textContent = 'changed';
	save(p);
	assert.deepEqual(
		p
			.sent('save')
			.at(-1)
			.sections.a.entries.map((e) => e.origin_id),
		['r7', 'new:1', 'new:2']
	);
}

// A taken trigger asks first: the form stays as it is until answered.
{
	const p = page();
	add(p, 1);
	fillNew(p, 'b', 'other');
	save(p);
	assert.equal(isOpen(p, 'confirm-modal'), true);
	assert.equal(p.sent('save').length, 0);
	assert.equal(
		p.byId('confirm-text').textContent,
		said('err_trigger_dup_msg')
			.replace(/<[^>]+>/g, '')
			.replace('%s', 'b')
			.replace('%s', 'Alpha')
	);
	assert.equal(p.byId('confirm-ok').textContent, said('btn_redefine'));
	assert.equal(p.byId('confirm-ok').style.background, 'colour-of(--theme-hue-5c3800)');
	assert.equal(p.byId('confirm-title').hidden, false);
	assert.equal(p.byId('confirm-alt-1').textContent, said('btn_save_off'));
	assert.equal(p.byId('confirm-alt-2').textContent, said('btn_turn_other_off'));
	assert.equal(p.byId('confirm-alt-1').hidden, false);
	assert.equal(p.byId('confirm-alt-2').hidden, false);
	cancel(p);
	assert.equal(isOpen(p, 'confirm-modal'), false);
	assert.equal(isOpen(p, 'entry-modal'), true);
	assert.equal(p.byId('e-out').textContent, 'other');
	save(p);
	ok(p);
	assert.equal(isOpen(p, 'entry-modal'), false);
	const sent = p.sent('save').at(-1).sections;
	assert.equal(sent.a.entries[0].output, '2', 'both are kept, the new one fires as typed');
	assert.deepEqual(
		sent.n.entries.map((e) => [e.trigger, e.enabled]),
		[
			['b', undefined],
			['n1', undefined]
		]
	);
}
for (const [alternative, mine, other] of [
	['confirm-alt-1', false, undefined],
	['confirm-alt-2', undefined, false]
]) {
	const p = page();
	add(p, 1);
	fillNew(p, 'b', 'other');
	save(p);
	p.click(alternative, 0);
	assert.equal(isOpen(p, 'confirm-modal'), false, alternative);
	const sent = p.sent('save').at(-1).sections;
	assert.equal(sent.n.entries[0].enabled, mine, alternative);
	assert.equal(sent.a.entries[0].enabled, other, alternative);
}
// A turned-off entry, on either side, raises no question.
{
	const p = page([{ name: 'a', entries: [entry('b', '2', { enabled: false })], _exp: true }]);
	add(p);
	fillNew(p, 'b', 'other');
	save(p);
	assert.equal(isOpen(p, 'confirm-modal'), false);
	const q = page();
	add(q);
	fillNew(q, 'b', 'other');
	q.click('cb-enabled', 0);
	save(q);
	assert.equal(isOpen(q, 'confirm-modal'), false);
	assert.equal(q.sent('save').length, 1);
}
// Editing one of two entries of the same trigger still asks about the other.
{
	const p = page([{ name: 'a', entries: [entry('b', '1'), entry('b', '2')], _exp: true }]);
	edit(p, 0);
	save(p);
	assert.equal(isOpen(p, 'confirm-modal'), true);
	cancel(p);
	button(p, "closeModal('entry-modal')");
	edit(p, 1);
	save(p);
	assert.equal(isOpen(p, 'confirm-modal'), true);
}
// Without translations the questions read in English, a trigger shown as text.
{
	const bare = Object.fromEntries(
		Object.entries(strings).filter(
			([key]) => !/err_trigger_dup_msg|btn_redefine|confirm_del/.test(key)
		)
	);
	const p = openPage({ strings: bare }).open(
		payload([{ name: 'a', description: '<i>A</i>', entries: [entry('<b>$&', '2')], _exp: true }])
	);
	add(p);
	p.byId('e-trig').textContent = '<b>$&';
	p.type('e-out', 'y');
	save(p);
	assert.equal(
		p.byId('confirm-text').textContent,
		'The trigger <b>$& already exists in <i>A</i>.Do you really want to redefine it?'
	);
	assert.equal(p.byId('confirm-ok').textContent, 'Redefine');
	cancel(p);
	button(p, "closeModal('entry-modal')");
	p.choose(p.$('.e-more'), 'delete');
	assert.equal(p.byId('confirm-text').textContent, 'Delete « <b>$& »?');
	cancel(p);
	p.choose(p.$('.sec-more'), 'delete');
	assert.equal(p.byId('confirm-text').textContent, 'Delete « <i>A</i> » and all its hotstrings?');
}

// Deleting asks first; Cancel keeps the entry.
{
	const p = page([{ name: 'a', entries: [entry('a★', '1'), entry('z', '2')], _exp: true }], {
		trigger_char: '<'
	});
	const bin = () => p.choose(p.$$('.e-more')[0], 'delete');
	bin();
	assert.equal(isOpen(p, 'confirm-modal'), true);
	assert.equal(isOpen(p, 'entry-modal'), false, 'the click stays on the button');
	assert.equal(
		p.byId('confirm-text').textContent,
		said('confirm_del_entry').replace('%s', 'a★ (<)')
	);
	assert.equal(p.byId('confirm-ok').textContent, strings['common.delete']);
	assert.equal(p.byId('confirm-ok').style.background, 'var(--theme-hue-8a1a14)');
	assert.equal(p.byId('confirm-title').hidden, true);
	assert.equal(p.byId('confirm-alt-1').hidden, true);
	assert.equal(p.byId('confirm-alt-2').hidden, true);
	cancel(p);
	assert.equal(p.sent('save').length, 0);
	bin();
	ok(p);
	assert.deepEqual(library(p), [['z']]);
	assert.deepEqual(rows(p), ['z']);
	ok(p);
	assert.equal(p.sent('save').length, 1, 'a confirmation runs once');
}

// Entries are kept in French dictionary order, punctuation and case aside.
{
	const unsorted = ['z', 'été', 'e', 'é', ',f', 'Cœur', 'coeur', 'd_1', 'd1', 'aa', ''];
	const p = page([{ name: 'a', entries: unsorted.map((t) => entry(t, 't')) }]);
	const order = p.read('D.sections[0].entries.slice().sort(compareTriggers)').map((e) => e.trigger);
	assert.deepEqual(order, ['', 'aa', 'coeur', 'Cœur', 'd_1', 'd1', 'e', 'é', 'été', ',f', 'z']);
	assert.equal(p.run("compareTriggers({trigger:'A'},{trigger:'a'})"), 0);
	assert.equal(p.run("compareTriggers({trigger:'.a'},{trigger:'a'})"), 0);
	assert.equal(p.run("compareTriggers({},{trigger:''})"), 0);
}

console.log('hotstring editor adds, edits and deletes hotstrings');
