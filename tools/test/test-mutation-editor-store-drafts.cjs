// tools/test/test-mutation-editor-store-drafts.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Drafts
 * DESCRIPTION:
 * The real editor page keeps a replacement without its trigger as a draft, in
 * the editor's own file and never among the hotstrings, lists it, reopens it in
 * the form, and ends it once the hotstring is saved or the draft deleted.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openEditor, library, plain, STRINGS } = require('./lib/mutation-editor-store-page.cjs');

const hidden = (page, id) => page.byId(id).hidden;
const texts = (page, selector) => page.all(selector).map((e) => e.textContent);

/** Opens a new hotstring of a section and types its replacement only. */
function write(page, si, output) {
	page.run(`showAddEntry(${si})`);
	page.type('e-out', output);
}

/** Keeps a replacement as a draft of a section. */
function draft(page, si, output) {
	write(page, si, output);
	page.byId('save-draft').click();
}

// ====================================
// ====================================
// ======= 1/ Save as draft ===========
// ====================================
// ====================================

{
	const page = openEditor();
	// A field of the form reports before any form has been opened.
	page.type('e-out', 'early');
	assert.equal(hidden(page, 'save-draft-item'), true);
}
{
	const page = openEditor(library(), null);
	assert.equal(page.sent('store_read').length, 1, 'the file is asked for once');
	write(page, 0, 'later');
	assert.equal(hidden(page, 'save-draft-item'), true, 'no store yet, no draft');
}
{
	const page = openEditor();
	assert.equal(hidden(page, 'drafts'), true);
	assert.equal(page.$('#drafts-title'), null, 'no heading without drafts');
	page.run('showAddEntry(1)');
	assert.equal(hidden(page, 'save-draft-item'), true, 'nothing typed yet');
	page.type('e-out', '   ');
	assert.equal(hidden(page, 'save-draft-item'), true, 'spaces are no text');
	page.type('e-out', 'later');
	assert.equal(hidden(page, 'save-draft-item'), false);
	page.type('e-trig', 'ltr');
	assert.equal(hidden(page, 'save-draft-item'), true, 'it has a trigger');
	page.type('e-trig', '');
	assert.equal(hidden(page, 'save-draft-item'), false);
	page.run('showAddEntry(1)');
	assert.equal(hidden(page, 'save-draft-item'), true, 'a form opened again is empty');
	page.type('e-out', 'later');
	page.run('showEditEntry(0, 0)');
	assert.equal(hidden(page, 'save-draft-item'), true, 'the other form is not a new one');
	page.type('e-trig', '');
	assert.equal(hidden(page, 'save-draft-item'), true, 'an edited hotstring is no draft');

	write(page, 1, 'later');
	const saves = page.sent('save').length;
	page.byId('save-draft').click();
	assert.equal(page.open('entry-modal'), false, 'the form closes');
	assert.equal(page.sent('save').length, saves, 'a draft never reaches the hotstrings');
	const kept = {
		version: 1,
		drafts: [
			{
				at: '2026-01-02T15:04:00.000Z',
				section: 'b',
				entry: {
					auto_expand: true,
					final_result: false,
					is_case_sensitive: false,
					is_case_sensitive_strict: false,
					is_word: true,
					output: 'later',
					trigger: ''
				}
			}
		],
		versions: {}
	};
	assert.equal(
		page.last('store_write').content,
		JSON.stringify(kept, null, '\t') + '\n',
		'the file is readable text ending with a line feed'
	);
	assert.equal(hidden(page, 'drafts'), false);
	assert.equal(page.byId('drafts-title').textContent, 'Drafts (1)');
	assert.equal(page.byId('drafts').firstElementChild.id, 'drafts-title', 'the heading first');

	page.now('2026-02-03T10:00:00Z');
	draft(page, 0, 'newer');
	assert.equal(page.all('#drafts-title').length, 1, 'one heading');
	assert.equal(page.byId('drafts-title').textContent, 'Drafts (2)');
	assert.deepEqual(texts(page, '.draft-open'), ['newer', 'later'], 'the latest first');
	const open = page.$('.draft-open');
	assert.equal(open.type, 'button');
	assert.equal(open.title, STRINGS['editor.hotstrings.click_to_edit']);
	const remove = page.$('.draft-del');
	assert.equal(remove.type, 'button');
	assert.equal(remove.className, 'e-del draft-del');
	assert.equal(remove.textContent, '✕');
	assert.equal(remove.getAttribute('aria-label'), 'Delete newer');
	assert.equal(page.all('#drafts-list li').length, 2);
}

// ====================================
// ====================================
// ======= 2/ Reopening ===============
// ====================================
// ====================================

{
	const page = openEditor();
	draft(page, 1, 'first');
	page.now('2026-02-03T10:00:00Z');
	draft(page, 1, 'second');
	const asked = page.sent('new_clipboard').length;
	page.all('.draft-open')[1].click();
	assert.equal(page.open('entry-modal'), true);
	assert.equal(page.byId('entry-modal-title').textContent, 'Create a hotstring — Section « Bbb »');
	assert.equal(page.byId('e-out').textContent, 'first');
	assert.equal(page.byId('e-trig').textContent, '');
	assert.equal(page.sent('new_clipboard').length, asked, 'the draft brings its own text');
	assert.equal(hidden(page, 'save-draft-item'), false);

	// Saved as a draft again, it replaces itself and moves first.
	page.now('2026-03-04T10:00:00Z');
	page.type('e-out', 'first again');
	page.byId('save-draft').click();
	assert.deepEqual(
		page.written().drafts.map((d) => [d.entry.output, d.at]),
		[
			['first again', '2026-03-04T10:00:00.000Z'],
			['second', '2026-02-03T10:00:00.000Z']
		]
	);

	// Given a trigger and saved, the hotstring ends its draft.
	page.all('.draft-open')[1].click();
	page.type('e-trig', 'ltr');
	page.save();
	assert.deepEqual(
		page.data()[1].entries.map((e) => e.trigger),
		['cl★', 'ltr']
	);
	assert.deepEqual(
		page.written().drafts.map((d) => d.entry.output),
		['first again']
	);
	assert.deepEqual(texts(page, '.draft-open'), ['first again']);
	const writes = page.sent('store_write').length;
	page.run('EDITOR_STORE.formSaved()');
	assert.equal(page.sent('store_write').length, writes, 'one save ends one draft');
}
{
	// A draft left unsaved stays when another form is saved.
	const page = openEditor();
	draft(page, 0, 'keep me');
	page.$('.draft-open').click();
	page.run("closeModal('entry-modal')");
	write(page, 0, 'other');
	page.type('e-trig', 'oth');
	page.save();
	assert.deepEqual(
		page.written().drafts.map((d) => d.entry.output),
		['keep me']
	);
}
{
	// A section that no longer exists gives way to the first one.
	const content = JSON.stringify({
		version: 1,
		drafts: [{ at: '2026-01-01T00:00:00.000Z', section: 'gone', entry: { output: 'x' } }],
		versions: {}
	});
	const page = openEditor(library(), content);
	page.$('.draft-open').click();
	assert.equal(page.byId('entry-modal-title').textContent, 'Create a hotstring — Section « Aaa »');

	// Without any section, one is asked for first.
	const empty = openEditor({ sections: [] }, content);
	empty.$('.draft-open').click();
	assert.equal(empty.open('sec-modal'), true);
	assert.equal(empty.open('entry-modal'), false);
}

// ====================================
// ====================================
// ======= 3/ Deleting ================
// ====================================
// ====================================

{
	const page = openEditor({ trigger_char: 'ù', ...library() });
	draft(page, 0, '<b>★</b>');
	page.now('2026-02-03T10:00:00Z');
	draft(page, 0, 'stays');
	assert.deepEqual(texts(page, '.draft-open'), ['stays', '<b>★ (ù)</b>'], 'as the key is shown');
	page.all('.draft-del')[1].click();
	assert.equal(page.open('confirm-modal'), true);
	assert.equal(page.byId('confirm-text').textContent, 'Delete « <b>★ (ù)</b> »?');
	assert.equal(page.byId('confirm-text').firstElementChild, null, 'the text is not markup');
	assert.equal(page.written().drafts.length, 2, 'nothing is deleted before the answer');
	page.byId('confirm-ok').click();
	assert.deepEqual(
		page.written().drafts.map((d) => d.entry.output),
		['stays']
	);
	assert.equal(page.byId('drafts-title').textContent, 'Drafts (1)');
	page.run('dragSrcIdx = 0');
	page.$('.draft-del').click();
	page.byId('confirm-ok').click();
	assert.equal(hidden(page, 'drafts'), true);
	assert.equal(page.$('#drafts-title'), null);
	assert.equal(page.all('#drafts-list li').length, 0);
}

// ====================================
// ====================================
// ======= 4/ A text kept aside =======
// ====================================
// ====================================

{
	const page = openEditor(library(), null);
	const told = [];
	page.window.told = (label) => (kept) => told.push([label, kept]);
	page.run("EDITOR_STORE.addDraft('b', 'one', told('one'))");
	page.run("EDITOR_STORE.addDraft('', 'two', told('two'))");
	assert.deepEqual(told, [], 'nothing is said before the file is known');
	assert.equal(page.sent('store_write').length, 0);
	page.store('');
	assert.deepEqual(told, [
		['one', true],
		['two', true]
	]);
	assert.deepEqual(plain(page.written().drafts), [
		{
			at: '2026-01-02T15:04:00.000Z',
			section: '',
			entry: { trigger: '', output: 'two', is_word: true, auto_expand: true }
		},
		{
			at: '2026-01-02T15:04:00.000Z',
			section: 'b',
			entry: { trigger: '', output: 'one', is_word: true, auto_expand: true }
		}
	]);
	assert.deepEqual(texts(page, '.draft-open'), ['two', 'one']);
	page.store('');
	assert.equal(told.length, 2, 'a text is kept once');
	assert.equal(hidden(page, 'drafts'), true, 'the file read again replaces what was held');
	page.run("EDITOR_STORE.addDraft('a', 'three', told('three'))");
	assert.deepEqual(told.at(-1), ['three', true]);
	assert.deepEqual(texts(page, '.draft-open'), ['three']);
}

// ====================================
// ====================================
// ======= 5/ A file not readable =====
// ====================================
// ====================================

{
	const UNREADABLE = STRINGS['editor.hotstrings.store_unreadable'];
	const good = { version: 1, drafts: [], versions: {} };
	const broken = [
		'{ broken',
		'null',
		'0',
		JSON.stringify({ ...good, version: 2 }),
		JSON.stringify({ ...good, drafts: {} }),
		JSON.stringify({ version: 1, drafts: [] }),
		JSON.stringify({ ...good, versions: null }),
		JSON.stringify({ ...good, versions: 5 }),
		JSON.stringify({ ...good, versions: [] }),
		JSON.stringify({ ...good, versions: { x: [], y: {} } }),
		{ ok: false, content: '' },
		{ ok: 'true', content: '' },
		null
	];
	for (const content of broken) {
		const label = JSON.stringify(content);
		const page = openEditor(library(), null);
		page.store(content);
		assert.equal(page.open('msg-modal'), true, `${label} is said`);
		assert.equal(page.byId('msg-text').textContent, UNREADABLE);
		assert.equal(hidden(page, 'drafts'), true, label);
		let kept = null;
		page.window.tell = (answer) => (kept = answer);
		page.run("EDITOR_STORE.addDraft('a', 'lost', tell)");
		assert.equal(kept, false, `${label}: the text is said not kept`);
		page.run("closeModal('msg-modal')");
		write(page, 0, 'text');
		assert.equal(hidden(page, 'save-draft-item'), true, label);
		page.type('e-trig', 'new');
		page.save();
		assert.equal(page.sent('save').length, 1, 'the hotstrings are saved as usual');
		assert.equal(page.sent('store_write').length, 0, `${label}: never overwritten`);
	}

	// A readable file is taken as it is, said nothing, and not rewritten.
	for (const content of ['', JSON.stringify(good), { ok: true }]) {
		const page = openEditor(library(), null);
		page.store(content);
		assert.equal(page.open('msg-modal'), false, JSON.stringify(content));
		assert.equal(page.sent('store_write').length, 0);
		write(page, 0, 'text');
		assert.equal(hidden(page, 'save-draft-item'), false);
	}
	const read = plain(openEditor().window.EDITOR_STORE.parse(''));
	assert.deepEqual(read, good);
}

console.log('[OK] hotstring editor: drafts are kept beside the hotstrings and reopened');
