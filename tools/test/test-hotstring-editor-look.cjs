// tools/test/test-hotstring-editor-look.cjs

/**
 * ==============================================================================
 * MODULE: Test — Displays, Menus and Side Form of the Hotstring Editor
 * DESCRIPTION:
 * The list stays in reach while the form beside it is filled, which a form over
 * the list never met: a deletion or an undo moved the hotstring being edited, and
 * the save would have written over its neighbor. Holds that, the question before
 * a changed form is left, the lines of each « … », and what the host is asked to
 * remember.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openPage, payload, entry, strings } = require('./lib/mutation-editor-page.cjs');

const said = (key) => strings['editor.hotstrings.' + key];
const isOpen = (p, id) => p.byId(id).classList.contains('on');

/** Gives the window a size in the size of its text, as views.js measures it. */
function resize(p, width, height = 60) {
	const rem = p.byId('room-unit').getBoundingClientRect().width / 10;
	const { body } = p.doc;
	body.getBoundingClientRect = () => ({ width: width * rem, height: height * rem });
	body.resized();
}

const WIDE = 80;
const NARROW = 40;

const library = () => [
	{
		name: 'a',
		description: 'Alpha',
		entries: ['one', 'two', 'three'].map((trigger) => entry(trigger, `${trigger}!`)),
		_exp: true
	},
	{ name: 'b', description: 'Beta', entries: [entry('four', 'four!')], _exp: true }
];

/** The page in a wide window, unless told otherwise. */
function open(extra, width = WIDE) {
	const p = openPage().open(payload(library(), extra));
	resize(p, width);
	return p;
}

const triggers = (p) => p.$$('.trig-lbl').map((label) => label.textContent);
const marked = (p) => p.$$('.is-open .trig-lbl').map((label) => label.textContent);
const saved = (p) =>
	p
		.sent('save')
		.at(-1)
		.sections.a.entries.map(({ trigger, output }) => [trigger, output]);
const write = (p, text) => {
	p.byId('e-out').textContent = text;
};
const save = (p) => p.run('saveEntry(false)');

// ====================================
// ======= 1/ The Side Form ===========
// ====================================

// The form stands beside the list, which stays alive; its hotstring is marked.
{
	const p = open();
	p.click(p.$$('.trig-lbl')[1], 0);
	assert.equal(isOpen(p, 'entry-modal'), true);
	assert.equal(Boolean(p.byId('app').inert), false, 'the list stays in reach');
	assert.equal(p.$('#entry-modal .modal').getAttribute('aria-modal'), 'false');
	assert.deepEqual(marked(p), ['two']);
	p.click(p.$$('.trig-lbl')[2], 0);
	assert.equal(isOpen(p, 'confirm-modal'), false, 'nothing changed, nothing asked');
	assert.deepEqual(marked(p), ['three']);
	p.run("closeModal('entry-modal')");
	assert.deepEqual(marked(p), []);
}
// Another hotstring deleted meanwhile: the save goes to the one in the form.
{
	const p = open();
	p.click(p.$$('.trig-lbl')[1], 0);
	write(p, 'changed');
	p.choose(p.$$('.e-more')[0], 'delete');
	p.click('confirm-ok', 0);
	assert.deepEqual(triggers(p), ['two', 'three', 'four']);
	assert.deepEqual(marked(p), ['two']);
	save(p);
	assert.deepEqual(saved(p), [
		['three', 'three!'],
		['two', 'changed']
	]);
}
// The hotstring of an unchanged form deleted: the form goes with it.
{
	const p = open();
	p.click(p.$$('.trig-lbl')[1], 0);
	p.choose(p.$$('.e-more')[1], 'delete');
	p.click('confirm-ok', 0);
	assert.equal(isOpen(p, 'entry-modal'), false);
}
// The hotstring of a changed form deleted: what was typed becomes a new one.
{
	const p = open();
	p.click(p.$$('.trig-lbl')[1], 0);
	write(p, 'kept');
	p.choose(p.$$('.e-more')[1], 'delete');
	p.click('confirm-ok', 0);
	assert.equal(isOpen(p, 'entry-modal'), true);
	save(p);
	assert.deepEqual(saved(p), [
		['one', 'one!'],
		['three', 'three!'],
		['two', 'kept']
	]);
}
// The host sends the library again, in another order: the form follows by name.
{
	const p = open();
	p.click(p.$$('.trig-lbl')[0], 0);
	write(p, 'followed');
	const [a, b] = library();
	a.entries.reverse();
	p.win.updateData(p.read(`(${JSON.stringify(payload([b, a]))})`));
	save(p);
	assert.deepEqual(saved(p), [
		['one', 'followed'],
		['three', 'three!'],
		['two', 'two!']
	]);
}
// A changed form is never left without a question; « Cancel » keeps it whole.
{
	const p = open();
	p.click(p.$$('.trig-lbl')[0], 0);
	write(p, 'mine');
	p.click(p.$$('.trig-lbl')[1], 0);
	assert.equal(p.byId('confirm-text').textContent, said('discard_confirm'));
	assert.equal(p.byId('confirm-ok').textContent, said('discard'));
	p.click('confirm-cancel', 0);
	assert.equal(p.byId('e-out').textContent, 'mine');
	assert.deepEqual(marked(p), ['one']);
	p.click('add-btn', 0);
	p.click('confirm-ok', 0);
	assert.equal(p.byId('e-out').textContent, '');
	assert.deepEqual(marked(p), [], 'a new hotstring is no row yet');
}
// A click on the empty part of the form beside the list is no click beside a dialog.
for (const [width, stays] of [
	[WIDE, true],
	[NARROW, false]
]) {
	const p = open({}, width);
	p.click(p.$$('.trig-lbl')[0], 0);
	p.click('entry-modal', 0);
	assert.equal(isOpen(p, 'entry-modal'), stays);
}
// Over the list, in a narrow window, the list is out of reach.
{
	const p = open({}, NARROW);
	p.click(p.$$('.trig-lbl')[0], 0);
	assert.equal(p.byId('app').inert, true);
	assert.equal(p.$('#entry-modal .modal').getAttribute('aria-modal'), 'true');
	assert.deepEqual(marked(p), []);
}
// The room is judged in the size of the text: at its limit, then just past it.
{
	const p = open();
	const has = (name) => p.doc.body.classList.contains(name);
	for (const [width, height, small, narrow, short, side] of [
		[40, 25, true, true, true, false],
		[40.5, 25.5, false, false, false, false],
		[59.5, 60, false, false, false, false],
		// The form takes its room from the list.
		[60, 60, false, true, false, true],
		[68, 60, false, true, false, true],
		[68.5, 60, false, false, false, true]
	]) {
		resize(p, width, height);
		assert.deepEqual(
			['is-small', 'is-narrow', 'is-short', 'has-side-room', 'side-form'].map(has),
			[small, narrow, short, side, side],
			`${width} × ${height}`
		);
	}
}
// A row shows enough of a long text to tell which it is, and never half a command.
{
	const p = open();
	const shown = (view, text) =>
		p.run(`VIEWS.take({ view: ${JSON.stringify(view)} }); VIEWS.shorten(${JSON.stringify(text)})`);
	const long = 'word '.repeat(60);
	assert.equal(shown('list', long), 'word '.repeat(28).trimEnd() + ' …');
	assert.equal(shown('compact', long), 'word '.repeat(12).trimEnd() + ' …');
	assert.equal(shown('full', long), long);
	assert.equal(shown('list', 'a'.repeat(140)), 'a'.repeat(140), 'at the limit, nothing is cut');
	assert.equal(shown('list', 'a'.repeat(141)), 'a'.repeat(140) + ' …');
	assert.equal(shown('list', 'a'.repeat(139) + '{Left}{Left}'), 'a'.repeat(139) + '{Left} …');
	for (const line of ['{Enter}', '{return}', '\n']) {
		assert.equal(shown('text', ['one', 'two', 'three'].join(line)), `one${line}two …`);
		assert.equal(shown('compact', ['one', 'two'].join(line)), 'one …');
	}
	assert.equal(shown('compact', '😀'.repeat(61)), '😀'.repeat(60) + ' …');
	assert.equal(shown('list', ''), '');
}
// The window gets narrow, then wide, while the form is open: it moves and keeps its text.
{
	const p = open();
	p.click(p.$$('.trig-lbl')[0], 0);
	write(p, 'mine');
	resize(p, NARROW);
	assert.equal(p.byId('app').inert, true);
	assert.equal(p.doc.body.classList.contains('side-form'), false);
	resize(p, WIDE);
	assert.equal(Boolean(p.byId('app').inert), false);
	assert.equal(p.doc.body.classList.contains('side-form'), true);
	assert.equal(p.byId('e-out').textContent, 'mine');
	assert.deepEqual(marked(p), ['one']);
}
// « Form beside » turned off: over the list, whatever the room, and remembered.
{
	const p = open();
	p.click('side-form', 0);
	assert.deepEqual(p.sent('save_pref'), [{ key: 'side_form', value: false }]);
	p.click(p.$$('.trig-lbl')[0], 0);
	assert.equal(p.byId('app').inert, true);
	assert.equal(open({ side_form: false }).doc.body.classList.contains('side-form'), false);
}
// A library with no section asks for one first.
{
	const p = openPage().open(payload([]));
	p.click('add-btn', 0);
	assert.equal(isOpen(p, 'sec-modal'), true);
}

// ====================================
// ======= 2/ The Menus ===============
// ====================================

const lines = (p) => p.$$('#row-menu .menu-item').map((line) => line.textContent);

// Duplicate, turn off and on, delete: each « … » is about its own row.
{
	const p = open();
	p.click(p.$$('.e-more')[1], 0);
	assert.deepEqual(lines(p), [said('duplicate'), said('turn_off'), strings['common.delete']]);
	p.run('MENUS.close()');
	const kept = () =>
		p
			.sent('save')
			.at(-1)
			.sections.a.entries.map(({ enabled }) => enabled);
	p.choose(p.$$('.e-more')[1], 'power');
	assert.deepEqual(kept(), [undefined, false, undefined]);
	p.click(p.$$('.e-more')[1], 0);
	assert.equal(lines(p)[1], said('turn_on'));
	p.run('MENUS.close()');
	p.choose(p.$$('.e-more')[1], 'power');
	assert.deepEqual(kept(), [undefined, undefined, undefined]);
}
// A section moves without a drag or an arrow; at an end, or in a filtered list, it cannot.
{
	const p = open();
	const names = () => p.run('D.sections.map((section) => section.name)').join();
	const [up, down] = [strings['workflows.editor.move_up'], strings['workflows.editor.move_down']];
	const offered = (index) => {
		p.click(p.$$('.sec-more')[index], 0);
		const shown = lines(p);
		p.run('MENUS.close()');
		return [up, down].filter((words) => shown.includes(words));
	};
	const before = names();
	assert.deepEqual(offered(0), [down]);
	assert.deepEqual(offered(before.split(',').length - 1), [up]);
	p.choose(p.$$('.sec-more')[0], 'down');
	assert.equal(
		names(),
		before.split(',').slice(0, 2).reverse().concat(before.split(',').slice(2)).join()
	);
	assert.ok(p.focused() === p.$$('.sec-more')[1], 'the focus follows the section');
	p.run("onSearch('o')");
	p.tick(1000);
	assert.deepEqual(offered(0), []);
}
// A panel says it is open, closes on Escape or on a click elsewhere, and gives the focus back.
{
	const p = open();
	const button = p.byId('view-btn');
	const isShown = () => !p.byId('view-menu').hidden;
	p.click(button);
	assert.equal(isShown(), true);
	assert.equal(button.getAttribute('aria-expanded'), 'true');
	assert.equal(p.focused().value, 'list', 'the focus is on the choice made');
	assert.equal(p.press(p.focused(), 'Escape').defaultPrevented, true);
	assert.equal(isShown(), false);
	assert.equal(button.getAttribute('aria-expanded'), 'false');
	assert.ok(p.focused() === button);
	p.click(button);
	p.click(button);
	assert.equal(isShown(), false, 'its button closes it too');
	p.click(button);
	p.fire(p.byId('view-menu'), 'pointerdown', {});
	assert.equal(isShown(), true);
	p.fire(p.byId('content'), 'pointerdown', {});
	assert.equal(isShown(), false);
	p.click(button);
	p.click('more-btn');
	assert.equal(isShown(), false, 'one panel at a time');
	assert.equal(p.byId('more-menu').hidden, false);
}
// The check boxes of a narrow screen come and go with « Select », and leave nothing selected.
{
	const p = open();
	const button = p.byId('select-btn');
	p.click(button, 0);
	assert.equal(p.doc.body.classList.contains('selecting'), true);
	assert.equal(button.getAttribute('aria-pressed'), 'true');
	p.click(p.$('.entry-cb'), 0);
	p.click(button, 0);
	assert.equal(p.doc.body.classList.contains('selecting'), false);
	assert.equal(
		p.$$('.entry-cb').some((box) => box.checked),
		false
	);
}

console.log('hotstring editor look: displays, menus and the form beside the list hold');
