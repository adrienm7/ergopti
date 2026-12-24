// tools/test/ui-pages/pages/user-workflows-window.test.cjs

/**
 * ==============================================================================
 * MODULE: User Workflows Window Tests
 * DESCRIPTION:
 * The workflow editor window around its steps: the translated texts, the list
 * and its buttons, the approval banner, every message posted to the host and
 * every entry point the host calls.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const {
	CATALOGUE,
	STRINGS,
	dispatch,
	loadPage,
	openPage,
	outline,
	plain,
	workflow,
	SHELL,
	NOTIFY
} = require('../support/mutation-user-workflows-page.cjs');

const ACTION_BUTTONS = ['btn-duplicate', 'btn-delete', 'btn-export', 'btn-run', 'btn-stop'];

/** The workflow list, as lines. */
const listOf = (page) => outline(page.byId('workflow-list')).slice(1);

/** The two lines one row of the list takes. */
const listRow = (name, selected) => [
	'  li',
	`    button.workflow-item [aria-current=${selected}; type=button] "${name}"`
];

/** Which of the state-dependent buttons can be pressed. */
const enabled = (page) => ACTION_BUTTONS.filter((id) => !page.byId(id).disabled);

/** Three workflows, told apart by their names. */
const three = () => ['A', 'B', 'C'].map((name) => workflow([], { id: 'wf_' + name, name }));

// ==========================================
// ==========================================
// ======= 1/ Texts and first data ==========
// ==========================================
// ==========================================

test('the page asks for its data once, as soon as it is loaded', () => {
	assert.deepEqual(loadPage().messages, [{ action: 'ready' }]);
});

test('before its data, the window is an empty one with nothing to act on', () => {
	const page = loadPage();
	page.window.onRunEnd({ op: 'done' });
	assert.deepEqual(enabled(page), []);
	page.window.onImported({ ok: true, workflows: [] });
	assert.deepEqual(listOf(page), []);
	assert.equal(page.byId('list-empty').hidden, false);
	assert.equal(page.byId('editor').hidden, true);
	assert.deepEqual(enabled(page), []);
	page.take();
	dispatch(page.document, 'keydown', { key: 'Escape' });
	assert.deepEqual(page.take(), []);
});

test('the static texts, the page title and the labels are translated', () => {
	const page = openPage([]);
	assert.equal(page.document.title, '<editor.window_title>');
	assert.equal(page.byId('btn-new').textContent, '<editor.new>');
	assert.equal(page.byId('btn-save').textContent, '<editor.save>');
	assert.equal(
		page.document.querySelector('.toolbar').getAttribute('aria-label'),
		'<editor.toolbar>'
	);
});

test('a text without a translation stays as it is; a label falls back to its key', () => {
	const page = openPage([]);
	page.init({ strings: { 'workflows.editor.new': 'Neuf' } });
	assert.equal(page.byId('btn-new').textContent, 'Neuf');
	assert.equal(page.byId('btn-save').textContent, '<editor.save>');
	assert.equal(page.document.title, '<editor.window_title>');
	assert.equal(
		page.document.querySelector('.toolbar').getAttribute('aria-label'),
		'workflows.editor.toolbar'
	);
});

test('data without optional parts opens a new empty document', () => {
	const page = loadPage({ random: [0.5] });
	page.window.initData({ catalogue: { ...CATALOGUE, schema_version: 7 } });
	page.take();
	assert.equal(page.byId('btn-new').textContent, '');
	assert.deepEqual(listOf(page), []);
	assert.deepEqual(enabled(page), []);
	assert.equal(page.byId('editor').hidden, true);

	page.window.initData({
		strings: STRINGS,
		catalogue: { ...CATALOGUE, schema_version: 7 },
		vocabulary: { keys: [], modifiers: [] },
		timings: {}
	});
	page.click('btn-new');
	page.take();
	page.click('btn-save');
	assert.deepEqual(page.take(), [
		{
			action: 'save',
			doc: {
				schema_version: 7,
				workflows: [{ id: 'wf_i', name: '<editor.new_name 1>', origin: 'local', steps: [] }]
			}
		}
	]);
});

test('the first workflow opens; an empty document shows the empty notice', () => {
	const page = openPage(three());
	assert.deepEqual(listOf(page), [
		...listRow('A', true),
		...listRow('B', false),
		...listRow('C', false)
	]);
	assert.equal(page.byId('list-empty').hidden, true);
	assert.equal(page.byId('editor').hidden, false);
	assert.equal(page.byId('input-name').value, 'A');
	assert.deepEqual(enabled(page), ['btn-duplicate', 'btn-delete', 'btn-export', 'btn-run']);

	page.init({ doc: { schema_version: 1, workflows: [] } });
	assert.deepEqual(listOf(page), []);
	assert.equal(page.byId('list-empty').hidden, false);
	assert.equal(page.byId('editor').hidden, true);
	assert.deepEqual(enabled(page), []);
});

test('a placeholder is filled by its number, and kept when it has no value', () => {
	const page = openPage([], {
		strings: { ...STRINGS, 'workflows.editor.imported': '{1}, {01}, {2}, {12}, {x}, {}, 1' }
	});
	page.window.onImported({ ok: true, workflows: [] });
	assert.deepEqual(page.status(), ['0, 0, {2}, {12}, {x}, {}, 1', false]);
});

// ==========================================
// ==========================================
// ======= 2/ List and its buttons ==========
// ==========================================
// ==========================================

test('a press on a row selects its workflow', () => {
	const page = openPage(three());
	page.click(page.byId('workflow-list').querySelectorAll('button')[1]);
	assert.deepEqual(listOf(page), [
		...listRow('A', false),
		...listRow('B', true),
		...listRow('C', false)
	]);
	assert.equal(page.byId('input-name').value, 'B');
});

test('typing a name renames the selected workflow, in the list too', () => {
	const workflows = three();
	const page = openPage(workflows);
	page.byId('input-name').value = 'Renamed';
	dispatch(page.byId('input-name'), 'input');
	assert.deepEqual(
		workflows.map((w) => w.name),
		['Renamed', 'B', 'C']
	);
	assert.deepEqual(listOf(page).slice(0, 2), listRow('Renamed', true));
});

test('New adds an empty local workflow, selects it and focuses its name', () => {
	const workflows = [workflow()];
	const page = openPage(workflows, {}, { random: [0.123456789] });
	page.click('btn-new');
	assert.deepEqual(plain(workflows[1]), {
		id: 'wf_' + (0.123456789).toString(36).slice(2, 10),
		name: '<editor.new_name 2>',
		origin: 'local',
		steps: []
	});
	assert.match(workflows[1].id, /^wf_[0-9a-z]{8}$/);
	assert.deepEqual(listOf(page), [
		...listRow('Alpha', false),
		...listRow('<editor.new_name 2>', true)
	]);
	assert.equal(page.byId('input-name').value, '<editor.new_name 2>');
	assert.equal(page.document.focusedId, 'input-name');
});

test('a new id already in the document is drawn again', () => {
	const taken = 'wf_' + (0.5).toString(36).slice(2, 10);
	const workflows = [workflow([], { id: 'wf_other' }), workflow([], { id: taken })];
	const page = openPage(workflows, {}, { random: [0.5, 0.5, 0.25] });
	page.click('btn-new');
	assert.deepEqual(page.draws, []);
	assert.equal(workflows[2].id, 'wf_' + (0.25).toString(36).slice(2));
});

test('Duplicate adds an independent copy under a new id and selects it', () => {
	const workflows = [
		workflow([{ ...NOTIFY }], { images: { pic: 'AA' } }),
		workflow([], { id: 'z' })
	];
	const page = openPage(workflows, {}, { random: [0.5] });
	page.click('btn-duplicate');
	assert.deepEqual(plain(workflows[2]), {
		id: 'wf_i',
		name: '<editor.copy_name Alpha>',
		origin: 'local',
		steps: [NOTIFY],
		images: { pic: 'AA' }
	});
	assert.equal(page.byId('input-name').value, '<editor.copy_name Alpha>');
	page.change('f-1-text', 'changed');
	assert.deepEqual(workflows[0], workflow([NOTIFY], { images: { pic: 'AA' } }));
});

test('Delete asks in its own button, then deletes on the second press', () => {
	const workflows = three();
	const page = openPage(workflows);
	const button = page.byId('btn-delete');
	page.click(button);
	assert.equal(button.textContent, '<editor.confirm_delete A>');
	assert.equal(button.dataset.armed, 'true');
	assert.equal(workflows.length, 3);
	page.click(button);
	assert.equal(button.textContent, '<editor.delete>');
	assert.equal(button.dataset.armed, 'false');
	assert.deepEqual(
		workflows.map((w) => w.name),
		['B', 'C']
	);
	assert.deepEqual(page.status(), ['<editor.deleted A>', false]);
	assert.equal(page.byId('input-name').value, 'B');
	page.click(button);
	assert.equal(workflows.length, 2, 'the next deletion asks again');
});

test('leaving the Delete button cancels its request', () => {
	const workflows = three();
	const page = openPage(workflows);
	const button = page.byId('btn-delete');
	page.click(button);
	dispatch(button, 'blur');
	assert.equal(button.textContent, '<editor.delete>');
	assert.equal(button.dataset.armed, 'false');
	page.click(button);
	assert.equal(workflows.length, 3);
	assert.equal(button.textContent, '<editor.confirm_delete A>');
});

test('deleting the last row selects the row before it, then nothing', () => {
	const workflows = three().slice(0, 2);
	const page = openPage(workflows);
	page.click(page.byId('workflow-list').querySelectorAll('button')[1]);
	page.click('btn-delete');
	page.click('btn-delete');
	assert.deepEqual(listOf(page), listRow('A', true));
	assert.equal(page.byId('input-name').value, 'A');
	page.click('btn-delete');
	page.click('btn-delete');
	assert.deepEqual(workflows, []);
	assert.deepEqual(listOf(page), []);
	assert.equal(page.byId('editor').hidden, true);
	assert.deepEqual(enabled(page), []);
});

test('Delete without a selection changes nothing', () => {
	const page = openPage([]);
	dispatch(page.byId('btn-delete'), 'click');
	assert.equal(page.byId('btn-delete').textContent, '<editor.delete>');
	assert.deepEqual(page.status(), ['', false]);
});

// ==========================================
// ==========================================
// ======= 3/ Messages to the host ==========
// ==========================================
// ==========================================

test('Save posts the whole document', () => {
	const page = openPage([workflow([NOTIFY])]);
	page.click('btn-save');
	assert.deepEqual(page.take(), [
		{ action: 'save', doc: { schema_version: 1, workflows: [workflow([NOTIFY])] } }
	]);
	assert.deepEqual(page.status(), ['', false]);
});

test('a document the model refuses is told, and never posted', () => {
	const page = openPage([workflow([{ kind: 'wait', duration_ms: 600001 }])]);
	for (const id of ['btn-save', 'btn-run', 'btn-export', 'btn-approve']) {
		page.window.onRunEnd({ op: 'done' });
		page.click(id);
		assert.deepEqual(page.take(), [], id);
		assert.deepEqual(
			page.status(),
			['<editor.invalid <refusal.out_of_range> /workflows/0/steps/0/duration_ms>', true],
			id
		);
		assert.equal(page.byId('btn-stop').disabled, true, id);
	}
});

test('the shortcuts are checked with the vocabulary of the host', () => {
	const page = openPage([workflow([{ kind: 'send_keys', combo: 'ctrl+enter' }])]);
	page.click('btn-save');
	assert.equal(page.take().length, 1);
	page.byId('f-1-combo').value = 'ctrl+nokey';
	dispatch(page.byId('f-1-combo'), 'change');
	page.click('btn-save');
	assert.deepEqual(page.take(), []);
	assert.deepEqual(page.status(), [
		'<editor.invalid <refusal.bad_shortcut> /workflows/0/steps/0/combo>',
		true
	]);
});

test('a test run posts the selected workflow and offers only Stop', () => {
	const workflows = three();
	const page = openPage(workflows);
	page.click(page.byId('workflow-list').querySelectorAll('button')[1]);
	page.click('btn-run');
	assert.deepEqual(page.take(), [
		{ action: 'test_run', doc: { schema_version: 1, workflows: three() }, id: 'wf_B' }
	]);
	assert.deepEqual(page.status(), ['<editor.running>', false]);
	assert.deepEqual(enabled(page), ['btn-duplicate', 'btn-delete', 'btn-export', 'btn-stop']);
	page.click('btn-stop');
	assert.deepEqual(page.take(), [{ action: 'stop' }]);
});

test('Escape stops a run, and only a run', () => {
	const page = openPage([workflow()]);
	dispatch(page.document, 'keydown', { key: 'Escape' });
	assert.deepEqual(page.take(), []);
	page.click('btn-run');
	page.take();
	dispatch(page.document, 'keydown', { key: 'Enter' });
	assert.deepEqual(page.take(), []);
	dispatch(page.document, 'keydown', { key: 'Escape' });
	assert.deepEqual(page.take(), [{ action: 'stop' }]);
	page.window.onRunEnd({ op: 'done' });
	dispatch(page.document, 'keydown', { key: 'Escape' });
	assert.deepEqual(page.take(), []);
});

test('Approve posts the document and the selected workflow', () => {
	const imported = workflow([SHELL], { origin: 'import' });
	const page = openPage([imported]);
	page.click('btn-approve');
	assert.deepEqual(page.take(), [
		{ action: 'approve_shell', doc: { schema_version: 1, workflows: [imported] }, id: 'wf_a' }
	]);
});

test('Export posts the selected workflow alone', () => {
	const page = openPage(three());
	page.click(page.byId('workflow-list').querySelectorAll('button')[2]);
	page.click('btn-export');
	assert.deepEqual(page.take(), [
		{ action: 'export', doc: { schema_version: 1, workflows: [three()[2]] } }
	]);
});

test('Import, Close and Add an image each post their request', () => {
	const page = openPage([workflow()]);
	page.click('btn-import');
	page.click('btn-close');
	page.click('btn-add-image');
	assert.deepEqual(page.take(), [
		{ action: 'import' },
		{ action: 'close' },
		{ action: 'pick_image' }
	]);
	const empty = openPage([]);
	dispatch(empty.byId('btn-add-image'), 'click');
	assert.deepEqual(empty.take(), [], 'an image needs a workflow to go in');
});
