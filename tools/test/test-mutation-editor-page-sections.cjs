// tools/test/test-mutation-editor-page-sections.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — Sections and Selected Entries
 * DESCRIPTION:
 * Runs the whole editor page: a section added, renamed, deleted and moved by the
 * mouse or the keyboard, a refused section form, and the ticked hotstrings moved
 * or deleted together.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openPage, entry, payload, strings } = require('./lib/mutation-editor-page.cjs');

const said = (key) => strings['editor.hotstrings.' + key];
const three = () => [
	{ name: 'a', description: 'Alpha', entries: [entry('a1', '1'), entry('a2', '2')], _exp: true },
	{ name: 'b', description: 'Beta', entries: [entry('b1', '3')], _exp: true },
	{ name: 'c', entries: [] }
];
const page = (sections = three(), extra = {}) => openPage().open(payload(sections, extra));
const isOpen = (p, id) => p.byId(id).classList.contains('on');
const ok = (p) => p.click('confirm-ok', 0);
const cancel = (p) => p.click('confirm-cancel', 0);
const order = (p) => p.sent('save').at(-1).sections_order;
const titles = (p) => p.$$('.sec-title').map((b) => b.textContent);
const addSection = (p) => p.click(p.$('#more-menu button[onclick="showAddSec()"]'));
const saveSection = (p) => p.click(p.$('#sec-modal button[onclick="saveSec()"]'));

// A new section: an empty form, the identifier first.
{
	const p = page();
	p.byId('sec-id').value = 'old';
	p.byId('sec-desc').value = 'old';
	addSection(p);
	assert.equal(isOpen(p, 'sec-modal'), true);
	assert.equal(p.byId('sec-modal-title').textContent, said('sec_modal_title_new'));
	assert.equal(p.byId('sec-id').value, '');
	assert.equal(p.byId('sec-desc').value, '');
	assert.equal(p.byId('sec-id').disabled, false);
	p.byId('sec-desc').focus();
	p.byId('sec-id').focus();
	p.byId('sec-id').value = 'd_1';
	p.byId('sec-desc').value = '  Delta  ';
	saveSection(p);
	assert.equal(isOpen(p, 'sec-modal'), false);
	assert.deepEqual(order(p), ['a', 'b', 'c', 'd_1']);
	assert.deepEqual(p.sent('save').at(-1).sections.d_1, { description: 'Delta', entries: [] });
	assert.deepEqual(titles(p), ['Alpha', 'Beta', 'c', 'Delta']);
	assert.equal(p.$$('.caret')[3].getAttribute('aria-expanded'), 'true', 'a new section is open');
}
// Without a description the identifier names it; spaces around it are dropped.
{
	const p = page();
	addSection(p);
	p.byId('sec-id').value = ' d ';
	saveSection(p);
	assert.equal(p.sent('save').at(-1).sections.d.description, 'd');
}
// A refused identifier says why, keeps what was typed and gets the focus.
{
	const p = page();
	addSection(p);
	for (const [typed, message] of [
		['', said('err_id_required')],
		['  ', said('err_id_required')],
		['A b', said('err_id_invalid')],
		['é', said('err_id_invalid')],
		['ab-', said('err_id_invalid')],
		['b', said('err_id_exists').replace('%s', 'b')]
	]) {
		p.byId('sec-id').value = typed;
		p.byId('sec-desc').value = 'kept';
		p.byId('sec-desc').focus();
		saveSection(p);
		assert.equal(isOpen(p, 'sec-modal'), true, typed);
		assert.equal(p.byId('sec-id-err').textContent, message, typed);
		assert.equal(p.byId('sec-id-err').classList.contains('on'), true);
		assert.equal(p.byId('sec-id').classList.contains('field-error'), true);
		assert.ok(p.focused() === p.byId('sec-id'), typed);
		assert.equal(p.byId('sec-id').value, typed);
		assert.equal(p.byId('sec-desc').value, 'kept');
	}
	assert.equal(p.sent('save').length, 0);
	p.click(p.$('#sec-modal button[onclick="closeModal(\'sec-modal\')"]'));
	assert.equal(p.byId('sec-id-err').textContent, '');
	assert.equal(p.byId('sec-id').classList.contains('field-error'), false);
}
// The reasons are in English without their translations.
{
	const bare = Object.fromEntries(
		Object.entries(strings).filter(([key]) => !key.startsWith('editor.hotstrings.err_id'))
	);
	const p = openPage({ strings: bare }).open(payload(three()));
	addSection(p);
	const reason = (typed) => {
		p.byId('sec-id').value = typed;
		saveSection(p);
		return p.byId('sec-id-err').textContent;
	};
	assert.equal(reason(''), 'The identifier is required.');
	assert.equal(reason('-'), 'Invalid identifier: lowercase letters, digits and underscores only.');
	assert.equal(reason('a'), '« a » already exists.');
}

// Typing an identifier keeps only the characters it may hold.
{
	const p = page();
	addSection(p);
	const id = p.byId('sec-id');
	const caret = [];
	id.setSelectionRange = (from, to) => caret.push([from, to]);
	const typed = (value, at) => {
		id.value = value;
		id.selectionStart = at;
		p.fire(id, 'input', {});
		return id.value;
	};
	p.click(p.$('#sec-modal button[onclick="saveSec()"]'));
	assert.equal(typed('ab_1', 4), 'ab_1');
	assert.equal(p.byId('sec-id-err').textContent, '', 'typing clears the reason');
	assert.equal(id.classList.contains('field-error'), false);
	assert.deepEqual(caret, [], 'nothing to correct, the caret is left alone');
	assert.equal(typed('Ab-c', 3), 'abc');
	assert.equal(typed('é', 0), '');
	assert.deepEqual(caret, [
		[2, 2],
		[0, 0]
	]);
	const refused = (key, init) => p.press(id, key, init).defaultPrevented;
	for (const key of ['a', 'Z', '7', '_', 'Backspace', 'Delete', 'ArrowLeft', 'ArrowRight'])
		assert.equal(refused(key), false, key);
	for (const key of ['ArrowUp', 'ArrowDown', 'Home', 'End', 'Tab', 'Escape'])
		assert.equal(refused(key), false, key);
	for (const key of ['-', ' ', 'é', '.', 'F5', 'Shift']) assert.equal(refused(key), true, key);
	assert.equal(refused('-', { ctrlKey: true }), false);
	assert.equal(refused('-', { metaKey: true }), false);
	assert.equal(refused('-', { isComposing: true }), false);
	assert.equal(refused('-', { keyCode: 229 }), false);
}

// Renaming keeps the identifier and its entries.
{
	const p = page();
	p.click(p.$$('.sec-title')[0]);
	assert.equal(isOpen(p, 'sec-modal'), true);
	assert.equal(p.byId('sec-modal-title').textContent, said('sec_modal_title_rename'));
	assert.equal(p.byId('sec-id').value, 'a');
	assert.equal(p.byId('sec-id').disabled, true);
	assert.equal(p.byId('sec-desc').value, 'Alpha');
	p.tick(80);
	assert.ok(p.focused() === p.byId('sec-desc'), 'the description is what changes');
	p.byId('sec-desc').value = 'Anew';
	saveSection(p);
	assert.deepEqual(order(p), ['a', 'b', 'c']);
	assert.equal(p.sent('save').at(-1).sections.a.description, 'Anew');
	assert.equal(p.sent('save').at(-1).sections.a.entries.length, 2);
	// Emptied, the identifier names it again; a later new section can be typed.
	p.click(p.$$('.sec-title')[1]);
	p.byId('sec-desc').value = ' ';
	saveSection(p);
	assert.equal(p.sent('save').at(-1).sections.b.description, 'b');
	addSection(p);
	assert.equal(p.byId('sec-id').disabled, false);
}
{
	const p = page();
	p.click(p.$$('.sec-title')[2]);
	assert.equal(p.byId('sec-desc').value, '');
}
// A new section's identifier gets the focus once the dialog is drawn.
{
	const p = page();
	addSection(p);
	p.byId('sec-id').blur();
	p.byId('sec-desc').blur();
	p.tick(79);
	assert.ok(p.focused() === p.doc.body);
	p.tick(1);
	assert.ok(p.focused() === p.byId('sec-id'));
}

// Deleting a section asks first.
{
	const p = page();
	p.choose(p.$$('.sec-more')[1], 'delete');
	assert.equal(
		p.byId('confirm-text').textContent,
		said('confirm_del_section').replace('%s', 'Beta')
	);
	cancel(p);
	assert.equal(p.sent('save').length, 0);
	p.choose(p.$$('.sec-more')[2], 'delete');
	assert.equal(p.byId('confirm-text').textContent, said('confirm_del_section').replace('%s', 'c'));
	ok(p);
	assert.deepEqual(order(p), ['a', 'b']);
}
// Its « … » opens no form: the click stays on the button.
{
	const p = page();
	p.click(p.$('.sec-more'), 0);
	assert.equal(p.byId('row-menu').hidden, false);
	assert.equal(isOpen(p, 'sec-modal'), false);
}

// The Up and Down arrows of a handle move its section and say where it went.
{
	const p = page();
	assert.equal(p.press('dh-0', 'ArrowDown').defaultPrevented, true);
	assert.deepEqual(order(p), ['b', 'a', 'c']);
	assert.deepEqual(titles(p), ['Beta', 'Alpha', 'c']);
	assert.ok(p.focused() === p.byId('dh-1'));
	const moved = (name, n) =>
		said('section_moved').replace('{name}', name).replace('{n}', n).replace('{total}', '3');
	assert.equal(p.byId('move-status').textContent, moved('Alpha', '2'));
	assert.equal(p.press('dh-2', 'ArrowUp').defaultPrevented, true);
	assert.deepEqual(order(p), ['b', 'c', 'a']);
	assert.equal(p.byId('move-status').textContent, moved('c', '2'));
	const saves = p.sent('save').length;
	p.press('dh-0', 'ArrowUp');
	p.press('dh-2', 'ArrowDown');
	assert.equal(p.press('dh-1', 'Enter').defaultPrevented, false);
	assert.equal(p.sent('save').length, saves, 'the ends and other keys move nothing');
}

const dataTransfer = () => {
	const data = {};
	return { data, setData: (kind, value) => (data[kind] = value) };
};
const card = (p, i) => p.byId('sc-' + i);
const classes = (p) => p.$$('.sec-card').map((c) => c.className);

// A section dragged by its handle and dropped takes the place under it.
for (const [from, to, after] of [
	[0, 2, ['b', 'c', 'a']],
	[2, 0, ['c', 'a', 'b']],
	[1, 2, ['a', 'c', 'b']]
]) {
	const p = page();
	p.fire('dh-' + from, 'mousedown', {});
	assert.equal(card(p, from).draggable, true);
	const transfer = dataTransfer();
	p.fire(card(p, from), 'dragstart', { dataTransfer: transfer });
	assert.equal(transfer.effectAllowed, 'move');
	assert.deepEqual(transfer.data, { 'text/plain': String(from) });
	p.tick(0);
	assert.equal(card(p, from).classList.contains('dragging'), true);
	const over = p.fire(card(p, to), 'dragover', { dataTransfer: transfer });
	assert.equal(over.defaultPrevented, true);
	assert.equal(transfer.dropEffect, 'move');
	assert.deepEqual(
		classes(p).map((c) => c.includes('drag-over')),
		[0, 1, 2].map((i) => i === to)
	);
	p.fire(card(p, from), 'dragover', { dataTransfer: transfer });
	assert.ok(!classes(p).join().includes('drag-over'), 'never over itself');
	assert.equal(p.fire(card(p, to), 'drop', {}).defaultPrevented, true);
	assert.deepEqual(order(p), after, `${from} on ${to}`);
}
// Dropped on itself, or nothing dragged: nothing moves and the marks leave.
{
	const p = page();
	const transfer = dataTransfer();
	p.fire('dh-1', 'mousedown', {});
	p.fire(card(p, 1), 'dragstart', { dataTransfer: transfer });
	p.tick(0);
	card(p, 0).classList.add('drag-over');
	p.fire(card(p, 1), 'drop', {});
	assert.equal(p.sent('save').length, 0);
	assert.equal(card(p, 1).draggable, false);
	assert.ok(!classes(p).join().match(/drag/));
	p.fire(card(p, 0), 'drop', {});
	assert.equal(p.sent('save').length, 0, 'the drag is over');
	// A drag that ends outside leaves no card draggable or marked.
	p.fire('dh-0', 'mousedown', {});
	p.fire(card(p, 0), 'dragstart', { dataTransfer: transfer });
	p.tick(0);
	card(p, 2).classList.add('drag-over');
	p.fire(card(p, 0), 'dragend', {});
	assert.ok(!classes(p).join().match(/drag/));
	assert.deepEqual(
		p.$$('.sec-card').map((c) => c.draggable),
		[false, false, false]
	);
	p.fire(card(p, 2), 'drop', {});
	assert.equal(p.sent('save').length, 0);
}

/** Ticks the boxes of the rows at the given places. */
const select = (p, ...places) => places.forEach((i) => p.click(p.$$('.entry-cb')[i], 0));
const library = (p) =>
	order(p).map((name) =>
		p
			.sent('save')
			.at(-1)
			.sections[name].entries.map((e) => e.trigger)
	);
const move = (p, to) => {
	const list = p.byId('bulk-sec-sel');
	list.value = to;
	p.fire(list, 'change', {});
};
const deleteSelected = (p) => p.click(p.$('#bulk-bar button[onclick="bulkDel()"]'), 0);

// The selection bar counts what is ticked and offers every section.
{
	const p = page();
	const bar = p.byId('bulk-bar');
	select(p, 0);
	assert.equal(bar.style.display, 'flex');
	const one = '1 ' + said('bulk_selected_one');
	assert.equal(p.byId('bulk-cnt').textContent, one);
	assert.equal(p.byId('bulk-status').textContent, one);
	select(p, 1);
	assert.equal(p.byId('bulk-cnt').textContent, '2 ' + said('bulk_selected_other'));
	assert.equal(p.byId('bulk-status').textContent, '2 ' + said('bulk_selected_other'));
	assert.deepEqual(
		p
			.byId('bulk-sec-sel')
			.querySelectorAll('option')
			.map((o) => [o.value, o.textContent]),
		[
			['', said('bulk_move_placeholder')],
			['0', 'Alpha'],
			['1', 'Beta'],
			['2', 'c']
		]
	);
	p.click(p.$('#bulk-bar button[onclick="clearBulk()"]'), 0);
	assert.equal(bar.style.display, 'none');
	assert.equal(p.byId('bulk-status').textContent, '');
	assert.deepEqual(
		p.$$('.entry-cb').map((b) => b.checked),
		[false, false, false]
	);
}
{
	const bare = Object.fromEntries(
		Object.entries(strings).filter(([key]) => !/bulk_move_placeholder|confirm_del_bulk/.test(key))
	);
	const p = openPage({ strings: bare }).open(payload(three()));
	select(p, 0);
	assert.equal(p.byId('bulk-sec-sel').querySelectorAll('option')[0].textContent, 'Move to…');
	deleteSelected(p);
	assert.equal(p.byId('confirm-text').textContent, 'Delete 1 selected item(s)?');
}
// Moving the selection puts it in the chosen section, sorted.
{
	const p = page();
	select(p, 0, 1);
	move(p, '1');
	assert.deepEqual(library(p), [[], ['a1', 'a2', 'b1'], []]);
	assert.equal(p.byId('bulk-bar').style.display, 'none');
	assert.equal(p.byId('bulk-sec-sel').value, '');
}
// From two sections at once, to a third or to one of them: every entry is kept.
for (const [to, after] of [
	['2', [['a2'], [], ['a1', 'b1']]],
	['0', [['a1', 'a2', 'b1'], [], []]]
]) {
	const p = page();
	select(p, 0, 2);
	move(p, to);
	assert.deepEqual(library(p), after, to);
}
// The placeholder moves nothing.
{
	const p = page();
	select(p, 0);
	p.fire('bulk-sec-sel', 'change', {});
	p.run('bulkMove()');
	assert.equal(p.sent('save').length, 0);
}
// Deleting the selection asks, then removes exactly it.
{
	const sections = [
		{ name: 'a', entries: ['1', '2', '3', '4'].map((t) => entry(t, t)), _exp: true },
		{ name: 'b', entries: ['5', '6', '7'].map((t) => entry(t, t)), _exp: true }
	];
	const p = page(sections);
	select(p, 0, 2, 4, 6);
	deleteSelected(p);
	assert.equal(p.byId('confirm-text').textContent, said('confirm_del_bulk').replace('%d', '4'));
	cancel(p);
	assert.equal(p.sent('save').length, 0);
	deleteSelected(p);
	ok(p);
	assert.deepEqual(library(p), [['2', '4'], ['6']]);
	assert.equal(p.byId('bulk-bar').style.display, 'none');
}

// The « saved » notice stays until the reader's next key or click.
for (const type of ['keydown', 'pointerdown']) {
	const p = page();
	const notice = p.byId('save-toast');
	p.press('dh-0', 'ArrowDown');
	assert.equal(notice.classList.contains('show'), true);
	p.tick(60000);
	assert.equal(notice.classList.contains('show'), true, 'no timer hides it');
	// A key stopped on the way still hides it.
	p.byId('content').addEventListener(type, (e) => e.stopPropagation());
	p.fire('content', type, { key: 'x' });
	assert.equal(notice.classList.contains('show'), false, type);
	notice.classList.add('show');
	p.fire('content', type, { key: 'x' });
	assert.equal(notice.classList.contains('show'), true, 'the listener is gone');
}

console.log('hotstring editor keeps sections and selections');
