// tools/test/test-mutation-editor-page-s2-list.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — The Drawn List, the Selection and the Saved File
 * DESCRIPTION:
 * Runs the whole editor page: what the list draws again with new data, a slow
 * drawing replaced by a newer one, the dialogs of a section and of an entry,
 * the selection bar, and what a save hands the host.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openPage, entry, payload, strings } = require('./lib/mutation-editor-page.cjs');

// A catalogue whose every text differs from the page's English fallbacks.
const marked = Object.fromEntries(Object.entries(strings).map(([k, v]) => [k, `${k}: ${v}`]));
const said = (key) => marked['editor.hotstrings.' + key];
const section = (name, entries, extra = {}) => ({ name, entries, _exp: true, ...extra });
const two = () => [
	section('a', [entry('b', '2'), entry('d', '4')], { description: 'Alpha' }),
	section('n', [entry('n1', 'x')])
];
const page = (sections = two(), extra = {}) =>
	openPage({ strings: marked }).open(payload(sections, extra));
const box = (p, i) => p.click(p.$$('.entry-cb')[i], 0);
const ok = (p) => p.click('confirm-ok', 0);
const lastSave = (p) => p.sent('save').at(-1);
const triggers = (p) =>
	lastSave(p).sections_order.map((name) =>
		lastSave(p).sections[name].entries.map((e) => e.trigger)
	);
const save = (p) => p.click(p.$('#entry-modal button[onclick="saveEntry(false)"]'));
const addEntry = (p) => p.click(p.$$('.btn-add')[0]);

// A redraw brings the category chips and the Back button up to date.
{
	const p = page([section('a', [entry('b', '2'), entry('d', '4')])]);
	const chips = () => p.$$('#category-chips .chip').map((c) => c.textContent);
	assert.deepEqual([p.byId('category-chips').hidden, chips()], [true, ['#a']]);
	p.win.updateData(p.run('JSON.parse(' + JSON.stringify(JSON.stringify(payload(two()))) + ')'));
	assert.deepEqual([p.byId('category-chips').hidden, chips()], [false, ['#Alpha', '#n']]);
	for (const row of [0, 1]) {
		p.click(p.$$('.trig-lbl')[row]);
		p.run("closeModal('entry-modal')");
	}
	assert.equal(p.byId('nav-back').disabled, false);
	p.run('D.sections[0].entries.splice(0, 1); render()');
	assert.equal(p.byId('nav-back').disabled, true, 'the place before is gone');
}

// An empty library clears the rows of the one before.
{
	const p = page();
	p.run('D.sections = []; render()');
	assert.equal(p.byId('secs-container').innerHTML, '');
	assert.equal(p.byId('empty').style.display, 'block');
}

// The markup of a section: an empty one shows, a folded one carries no state.
{
	const p = page([section('e', []), section('f', [entry('t', 'x')], { _exp: false })]);
	assert.equal(p.$$('.sec-card').length, 2);
	const elementsOnly = (node) => node.childNodes.every((child) => child.nodeType === 1);
	assert.ok(elementsOnly(p.byId('secs-container')));
	const [open, folded] = p.$$('.sec-head');
	assert.deepEqual([open.className, folded.className], ['sec-head open', 'sec-head']);
	assert.deepEqual(
		p.$$('.caret').map((c) => c.className),
		['caret open icon icon-forward', 'caret icon icon-forward']
	);
	assert.equal(p.$('.drag-handle').getAttribute('title'), said('drag_handle_title'));
	assert.equal(p.$('.btn-add').textContent, said('btn_add_entry'));
	p.run('togSec(1); D.sections[1].entries.push({ trigger: "u", output: "y" }); render()');
	assert.ok(elementsOnly(p.$$('.entries')[1]), 'nothing between the rows');
}

// A drawing replaced before its turn draws nothing more.
(async () => {
	const many = Array.from({ length: 60 }, (_, i) => entry('k' + String(i).padStart(2, '0'), 'v'));
	const p = page([section('a', many)]);
	p.win.onSearch('k');
	assert.equal(p.$$('.entry-row').length, 40);
	p.run('D.sections = []; render()');
	await p.settle();
	assert.equal(p.$$('.entry-row').length, 0);
})();

// A section is renamed with the focus on its name, and deleted alone.
{
	const p = page([...two(), section('z', [])]);
	p.run('showEditSec(0)');
	p.tick(1000);
	assert.ok(p.focused() === p.byId('sec-desc'));
	// A click on the dialog's background before its first field has it for good.
	p.run("closeModal('sec-modal'); showEditSec(0)");
	p.focused().blur();
	p.tick(1000);
	assert.ok(p.focused() === p.byId('sec-desc'));
	p.run("closeModal('sec-modal'); delSec(0)");
	assert.equal(p.text('confirm-text'), said('confirm_del_section').replace('%s', 'Alpha'));
	ok(p);
	assert.deepEqual(lastSave(p).sections_order, ['n', 'z']);
}

// Deleting one entry asks by its trigger.
{
	const p = page();
	p.choose(p.$('.e-more'), 'delete');
	assert.equal(p.text('confirm-text'), said('confirm_del_entry').replace('%s', 'b'));
}

// The action box stays hidden when there is no action to choose.
{
	const p = page();
	p.click(p.$('.trig-lbl'));
	assert.equal(p.byId('action-box').hidden, true);
}

// A new form has « no action » chosen, and nothing of the form before it.
{
	const template = entry('t', '{date}', { template: true });
	const p = page([section('a', [template])], { actions: [{ value: 'beep', label: 'Beep' }] });
	p.click(p.$('.trig-lbl'));
	assert.equal(p.byId('tpl-preview').hidden, false);
	p.run("closeModal('entry-modal'); CLIPBOARD_PREFILL.note('too long', false)");
	assert.equal(p.byId('clip-note').hidden, false);
	addEntry(p);
	const select = p.byId('e-action');
	assert.ok(select.picked === select.options[0], 'an option is selected');
	assert.equal(p.byId('tpl-preview').hidden, true);
	assert.equal(p.byId('cmd-help').hidden, false);
	assert.equal(p.byId('clip-source').textContent, '');
	assert.equal(p.byId('clip-note').hidden, true);
}

// « Save and new » empties the form: no draft of nothing is offered.
{
	const p = page();
	p.win.editorStore(p.run('({ ok: true, content: null })'));
	addEntry(p);
	p.type('e-out', 'text');
	assert.equal(p.byId('save-draft-item').hidden, false);
	p.click('magic-btn', 0);
	p.press('e-out', 'Enter', { ctrlKey: true, shiftKey: true });
	assert.equal(p.sent('save').length, 1);
	assert.equal(p.byId('save-draft-item').hidden, true);
}

// The host sends a new hotstring while a refused form is open: it starts clean.
{
	const p = page();
	addEntry(p);
	save(p);
	assert.equal(p.byId('trig-err').classList.contains('on'), true);
	p.open(payload(two(), { intent: { kind: 'create', trigger: 'zz', output: 'out' } }));
	p.tick(1000);
	assert.equal(p.byId('e-trig').textContent, 'zz');
	assert.equal(p.byId('trig-err').textContent, '');
	assert.equal(p.byId('trig-err').classList.contains('on'), false);
}

// The selection bar counts, and says an unchanged count once.
{
	const p = page([...two(), section('o', [entry('o1', 'y')], { description: 'Omega' })]);
	const count = () => [p.text('bulk-cnt'), p.text('bulk-status')];
	const is = (n, key) => Array(2).fill(`${n} ${said(key)}`);
	box(p, 0);
	assert.deepEqual(count(), is(1, 'bulk_selected_one'));
	const spoken = p.byId('bulk-status').firstChild;
	p.run('render()');
	box(p, 1);
	assert.ok(p.byId('bulk-status').firstChild === spoken, 'not announced again');
	box(p, 0);
	assert.deepEqual(count(), is(2, 'bulk_selected_other'));
	assert.deepEqual(
		p.$$('#bulk-sec-sel option').map((o) => o.textContent),
		[said('bulk_move_placeholder'), 'Alpha', 'n', 'Omega']
	);
	p.byId('cb-word').checked = true;
	p.run('clearBulk()');
	assert.equal(p.$$('.entry-cb:checked').length, 0);
	assert.equal(p.byId('cb-word').checked, true, 'only the rows are unchecked');
	box(p, 0);
	p.run('bulkDel()');
	assert.equal(p.text('confirm-text'), said('confirm_del_bulk').replace('%d', '1'));
}

// Entries of one trigger moved together arrive in the order of the move: the
// later section first.
for (const first of [[entry('a', '0'), entry('x', 'A')], [entry('x', 'A')]]) {
	const p = page([
		section('one', first),
		section('two', [entry('x', 'B')]),
		section('dest', [entry('z', '9')])
	]);
	box(p, first.length - 1);
	box(p, first.length);
	p.byId('bulk-sec-sel').value = '2';
	p.run('bulkMove()');
	assert.deepEqual(
		lastSave(p)
			.sections.dest.entries.filter((e) => e.trigger === 'x')
			.map((e) => e.output),
		['B', 'A']
	);
	assert.deepEqual(triggers(p)[2], ['x', 'x', 'z']);
}

// An empty key of the host's file is not written back.
{
	const p = page([
		section('a', [
			entry('p', '1', { pick: '' }),
			entry('w', '', { action: 'run_workflow', workflow: '' })
		])
	]);
	p.run('persist()');
	const [picked, ran] = lastSave(p).sections.a.entries;
	assert.equal('pick' in picked, false);
	assert.equal('workflow' in ran, false);
	assert.equal(ran.action, 'run_workflow');
}

// New data keeps what was open or folded, and a section it did not know.
{
	const p = page([{ name: 'a', entries: [entry('b', '2')] }]);
	const next = payload([section('a', [entry('b', '2')]), section('new', [entry('c', '3')])]);
	p.win.updateData(p.run('(' + JSON.stringify(next) + ')'));
	assert.deepEqual(
		p.$$('.caret').map((c) => c.getAttribute('aria-expanded')),
		['true', 'true']
	);
}

// The selection bar exports what is ticked.
{
	const p = page();
	box(p, 0);
	p.click('bulk-export', 0);
	assert.deepEqual(
		p.sent('export_file').map((f) => f.name),
		['b.json']
	);
}

console.log('hotstring editor draws, selects and saves');
