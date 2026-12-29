// tools/test/test-mutation-editor-store-history.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Undo and Redo
 * DESCRIPTION:
 * On the real editor page every saved change is one step: the buttons name it,
 * taking it back saves the library as it was, the folds stay as they are, and
 * the shortcuts answer outside text fields and dialogs only.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	loadPage,
	openEditor,
	library,
	entry,
	edit,
	plain
} = require('./lib/mutation-editor-store-page.cjs');

const name = (page, which) => page.byId('hs-' + which).getAttribute('aria-label');
const off = (page, which) => page.byId('hs-' + which).getAttribute('aria-disabled') === 'true';
const click = (page, which) => page.byId('hs-' + which).click();
const shape = (page) =>
	page.data().map((s) => [s.name, (s.entries || []).map((e) => [e.trigger, e.output])]);

/** Runs a change on the model and saves it, as the page's actions do. */
const change = (page, code) => page.run(code + '; persist()');

/** Checks a change is named, undone and redone. */
function step(page, label, apply) {
	const before = shape(page);
	apply();
	const after = shape(page);
	assert.equal(name(page, 'undo'), 'Undo: ' + label);
	assert.equal(off(page, 'undo'), false);
	const saves = page.sent('save').length;
	click(page, 'undo');
	assert.deepEqual(shape(page), before, `${label}: taken back`);
	assert.equal(page.sent('save').length, saves + 1, `${label}: the undo is saved`);
	assert.equal(name(page, 'redo'), 'Redo: ' + label);
	click(page, 'redo');
	assert.deepEqual(shape(page), after, `${label}: replayed`);
	assert.equal(name(page, 'undo'), 'Undo: ' + label);
}

// ====================================
// ====================================
// ======= 1/ The Buttons =============
// ====================================
// ====================================

{
	const page = openEditor();
	const order = page.byId('hdr').children.map((child) => child.className || child.id);
	const group = order.indexOf('hs-history');
	assert.ok(group > 0);
	assert.equal(page.byId('hdr').children[group + 1].id, 'compact-btn');
	for (const which of ['undo', 'redo']) {
		const button = page.byId('hs-' + which);
		for (const wanted of ['hs-history-button', 'btn', 'btn-sm', 'btn-s'])
			assert.ok(button.classList.contains(wanted), wanted);
		assert.equal(off(page, which), true, 'nothing to take back yet');
	}
	assert.equal(name(page, 'undo'), 'Undo');
	assert.equal(name(page, 'redo'), 'Redo');

	// A library sent again starts a new history, with one pair of buttons.
	change(page, "D.sections[0].entries[0].output = 'x'");
	assert.equal(off(page, 'undo'), false);
	page.init(library());
	assert.equal(page.all('.hs-history').length, 1);
	assert.equal(off(page, 'undo'), true);
}
{
	// A save before the library has arrived is not a step.
	const page = loadPage();
	page.run('LIBRARY_HISTORY.record()');
	page.key(page.document.body, 'z', { ctrlKey: true });
	assert.equal(page.sent('save').length, 0);
}

// ====================================
// ====================================
// ======= 2/ Every Kind of Change ====
// ====================================
// ====================================

{
	const page = openEditor({ trigger_char: 'ù', ...library() });
	step(page, 'add “new★ (ù)”', () => {
		page.run('showAddEntry(0)');
		page.type('e-trig', 'new★');
		page.type('e-out', 'fresh');
		page.save();
	});
	step(page, 'edit “adr★ (ù)”', () => edit(page, 0, 0, 'road'));
	step(page, 'delete “sig★ (ù)”', () => {
		const at = page.data()[0].entries.findIndex((e) => e.trigger === 'sig★');
		page.run(`delEntry(0, ${at})`);
		page.byId('confirm-ok').click();
	});
	step(page, 'edit “adr★ (ù)”', () => change(page, 'D.sections[0].entries[0].enabled = false'));
	// A rename, and a move, are one edit of the new place.
	step(page, 'edit “home”', () => change(page, "D.sections[0].entries[0].trigger = 'home'"));
	step(page, 'edit “cl★ (ù)”', () =>
		change(page, 'D.sections[0].entries.push(D.sections[1].entries.pop())')
	);
	step(page, 'change hotstrings (1)', () =>
		change(page, "D.sections.push({ name: 'c', description: 'Ccc', entries: [] })")
	);
	step(page, 'change hotstrings (1)', () => change(page, 'D.sections.reverse()'));
	step(page, 'change hotstrings (1)', () => change(page, 'D.sections.shift()'));
}
{
	const page = openEditor();
	const added = (trigger) => `D.sections[1].entries.push(${JSON.stringify(entry(trigger, 'o'))})`;
	step(page, 'change hotstrings (2)', () => change(page, `${added('n1')}; ${added('n2')}`));
	step(page, 'change hotstrings (2)', () => change(page, 'D.sections[0].entries.splice(0, 2)'));
	step(page, 'change hotstrings (2)', () =>
		change(page, "D.sections[1].entries.forEach((e, i) => i < 2 && (e.output = 'z'))")
	);
	step(page, 'change hotstrings (3)', () =>
		change(page, `D.sections[1].entries.splice(0, 1); ${added('n3')}; ${added('n4')}`)
	);
	step(page, 'change hotstrings (3)', () =>
		change(page, `D.sections[1].entries.splice(0, 2); ${added('n5')}`)
	);
}
{
	// An import replaces the library and is one step.
	const page = openEditor();
	step(page, 'add “imp”', () =>
		page.run(`const next = JSON.parse(JSON.stringify(D.sections));
			next[0].entries.push(${JSON.stringify(entry('imp', 'ported'))});
			window.HotstringEditorPort.replace({ sections: next })`)
	);
}
{
	// What the page keeps for itself is no step.
	const page = openEditor();
	for (const field of ['_exp', 'status', 'other', 'picked', 'note', 'line', 'section']) {
		change(page, `D.sections[0].entries[0].${field} = 'view'`);
		assert.equal(off(page, 'undo'), true, `an entry's ${field}`);
		change(page, `D.sections[1].${field} = 'view'`);
		assert.equal(off(page, 'undo'), true, `a section's ${field}`);
	}
}
{
	// A section without its list of entries is taken back as an empty one.
	const page = openEditor({ sections: [{ name: 'a' }] });
	step(page, 'change hotstrings (1)', () => change(page, "D.sections[0].description = 'd'"));
}
{
	// The folds are the reader's: a step taken back keeps them.
	const page = openEditor();
	page.run('D.sections[1]._exp = true');
	change(page, "D.sections[0].entries[0].output = 'x'");
	click(page, 'undo');
	assert.deepEqual(plain(page.run('D.sections.map((s) => s._exp === true)')), [false, true]);
	page.run('D.sections[0]._exp = true; D.sections[1]._exp = false');
	click(page, 'redo');
	assert.deepEqual(plain(page.run('D.sections.map((s) => s._exp === true)')), [true, false]);
}
{
	// A missing translation shows its key rather than an empty name.
	const page = openEditor();
	delete page.window._i18n_strings['editor.hotstrings.history_edit'];
	change(page, "D.sections[0].entries[0].output = 'x'");
	assert.equal(name(page, 'undo'), 'Undo: editor.hotstrings.history_edit');
}

// ====================================
// ====================================
// ======= 3/ Shortcuts ===============
// ====================================
// ====================================

{
	const page = openEditor();
	const out = () => page.data()[0].entries[0].output;
	change(page, "D.sections[0].entries[0].output = 'x'");
	const body = page.document.body;
	const chords = [
		[{ ctrlKey: true }, 'z', 'street'],
		[{ ctrlKey: true }, 'y', 'x'],
		[{ metaKey: true }, 'z', 'street'],
		[{ ctrlKey: true, shiftKey: true }, 'Z', 'x']
	];
	for (const [modifiers, key, wanted] of chords) {
		assert.equal(page.key(body, key, modifiers), false, 'the page takes the chord');
		assert.equal(out(), wanted);
	}
	// A text field keeps its own undo.
	for (const id of ['search-input', 'e-out', 'e-trig', 'test-input']) {
		assert.equal(page.key(page.byId(id), 'z', { ctrlKey: true }), true, id);
		assert.equal(out(), 'x', id);
	}
	// Behind a dialog nothing changes.
	page.run('showAddSec()');
	assert.equal(page.key(body, 'z', { ctrlKey: true }), true);
	assert.equal(out(), 'x');
	page.run("closeModal('sec-modal')");
	assert.equal(page.key(body, 'z', { ctrlKey: true }), false);
	assert.equal(out(), 'street');
}

console.log('[OK] hotstring editor: every saved change is undone and redone by name');
