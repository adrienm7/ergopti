// tools/test/test-mutation-user-workflows-window.cjs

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
	workflow
} = require('./support/mutation-user-workflows-page.cjs');

const SHELL = { kind: 'shell', command: 'true' };
const NOTIFY = { kind: 'notify', text: 'hi' };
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

// ==========================================
// ==========================================
// ======= 4/ Approval banner ===============
// ==========================================
// ==========================================

test('the banner shows only on an imported, unapproved workflow with a shell step', () => {
	const shown = (extra, approved = {}, steps = [NOTIFY, SHELL]) =>
		!openPage([workflow(steps, extra)], { approved }).byId('import-banner').hidden;
	const imported = { origin: 'import' };
	assert.equal(shown(imported), true);
	assert.equal(shown({ origin: 'local' }), false);
	assert.equal(shown(imported, { wf_a: true }), false);
	assert.equal(shown(imported, { wf_b: true }), true);
	assert.equal(shown(imported, { wf_a: 'digest' }), true, 'only true is an approval');
	assert.equal(shown(imported, {}, [NOTIFY]), false);
	assert.equal(shown(imported, {}, []), false);
});

test('a shell step is found in every nested list', () => {
	const shown = (...steps) =>
		!openPage([workflow(steps, { origin: 'import' })]).byId('import-banner').hidden;
	const condition = { type: 'app_front', app: 'x' };
	assert.equal(shown({ kind: 'if', condition, then: [SHELL] }), true);
	assert.equal(shown({ kind: 'if', condition, then: [], else: [NOTIFY, SHELL] }), true);
	assert.equal(shown({ kind: 'if', condition, then: [NOTIFY], else: [NOTIFY] }), false);
	assert.equal(shown({ kind: 'repeat', count: 2, steps: [NOTIFY, SHELL] }), true);
	assert.equal(shown({ kind: 'repeat', count: 2, steps: [NOTIFY] }), false);
	assert.equal(
		shown({ ...NOTIFY, steps: [SHELL] }),
		false,
		'a stray list no step kind runs asks for nothing'
	);
});

// ==========================================
// ==========================================
// ======= 5/ Host entry points =============
// ==========================================
// ==========================================

test('onSaved tells the save, and takes the approvals it carries', () => {
	const page = openPage([workflow([SHELL], { origin: 'import' })]);
	page.window.onSaved({ ok: true });
	assert.deepEqual(page.status(), ['<editor.saved>', false]);
	assert.equal(page.byId('import-banner').hidden, false);
	page.window.onSaved({ ok: true, approved: { wf_a: true } });
	assert.equal(page.byId('import-banner').hidden, true);
	page.window.onSaved({ ok: true });
	assert.equal(page.byId('import-banner').hidden, true, 'an answer without approvals keeps them');
});

test('onSaved names a refusal and where it is', () => {
	const page = openPage([workflow()]);
	page.window.onSaved({ ok: false, reason: 'bad_text', path: '/workflows/0/name' });
	assert.deepEqual(page.status(), ['<editor.invalid <refusal.bad_text> /workflows/0/name>', true]);
	page.window.onSaved({ ok: true });
	assert.deepEqual(page.status(), ['<editor.saved>', false]);
	page.window.onSaved({ ok: false, reason: 'not_object' });
	assert.deepEqual(page.status(), ['<editor.invalid <refusal.not_object> />', true]);
});

test('an import is stamped, renamed when its id is taken, and selected', () => {
	const workflows = [workflow()];
	const page = openPage(workflows, {}, { random: [0.5, 0.25] });
	page.window.onImported({
		ok: true,
		workflows: [
			workflow([], { name: 'Same id' }),
			workflow([], { id: 'wf_new', name: 'New id', origin: 'import' }),
			workflow([], { id: 'wf_new', name: 'Twin' })
		]
	});
	assert.deepEqual(
		plain(workflows).map((w) => [w.id, w.name, w.origin]),
		[
			['wf_a', 'Alpha', 'local'],
			['wf_i', 'Same id', 'import'],
			['wf_new', 'New id', 'import'],
			['wf_9', 'Twin', 'import']
		]
	);
	assert.deepEqual(page.status(), ['<editor.imported 3>', false]);
	assert.equal(page.byId('input-name').value, 'Twin');
});

test('a refused import is told and changes nothing', () => {
	const workflows = [workflow()];
	const page = openPage(workflows);
	page.window.onImported({ ok: false, reason: 'bad_type', path: '/workflows', workflows: [{}] });
	assert.deepEqual(page.status(), ['<editor.invalid <refusal.bad_type> /workflows>', true]);
	page.window.onImported({ ok: false, reason: 'not_object', workflows: [{}] });
	assert.deepEqual(page.status(), ['<editor.invalid <refusal.not_object> />', true]);
	assert.deepEqual(workflows, [workflow()]);
});

test('a picked image is stored under a free identifier of its file name', () => {
	const workflows = [workflow()];
	const page = openPage(workflows);
	const long = 'abcdefghijklmnopqrstuvwxyz';
	const names = [
		['Pic_1', 'Pic_1'],
		['Pic_1', 'Pic_1_2'],
		['Pic_1', 'Pic_1_3'],
		['a b-é.png', 'a_b___png'],
		['9lives', 'i_9lives'],
		['_x', '_x'],
		['Zed', 'Zed'],
		['', 'image'],
		[long, long.slice(0, 24)],
		[long, long.slice(0, 20) + '_2']
	];
	names.forEach(([name], index) =>
		page.window.onImagePicked({ ok: true, name, data: 'D' + index })
	);
	assert.deepEqual(
		Object.entries(workflows[0].images),
		names.map(([, stored], index) => [stored, 'D' + index])
	);
	assert.equal(page.byId('images').children.length, names.length, 'each pick is drawn');
	assert.deepEqual(page.status(), ['', false]);
});

test('a refused image is told; one without a selected workflow is ignored', () => {
	const workflows = [workflow()];
	const page = openPage(workflows);
	page.window.onImagePicked({ ok: false, reason: 'bad_image', name: 'x', data: 'D' });
	assert.deepEqual(page.status(), ['<editor.invalid <refusal.bad_image> />', true]);
	assert.deepEqual(workflows, [workflow()]);
	const empty = openPage([]);
	empty.window.onImagePicked({ ok: true, name: 'x', data: 'D' });
	assert.deepEqual(empty.status(), ['', false]);
});

test('the images are drawn with their name, and removed from their button', () => {
	const workflows = [workflow([], { images: { one: 'AA', two: 'BB' } })];
	const page = openPage(workflows);
	const row = (name, data) => [
		'  li',
		`    img [alt=<editor.image_alt ${name}>; src=data:image/png;base64,${data}]`,
		`    code "${name}"`,
		'    button [type=button] "<editor.remove_image>"'
	];
	const drawn = () => outline(page.byId('images')).slice(1);
	assert.deepEqual(drawn(), [...row('one', 'AA'), ...row('two', 'BB')]);
	page.click(page.byId('images').querySelector('button'));
	assert.deepEqual(plain(workflows[0].images), { two: 'BB' });
	assert.deepEqual(drawn(), row('two', 'BB'));
	assert.deepEqual(outline(openPage([workflow()]).byId('images')), ['ul#images.images']);
});

test('the running step is highlighted alone, scrolled to and told', () => {
	const page = openPage([
		workflow([{ kind: 'if', condition: { type: 'app_front', app: 'x' }, then: [NOTIFY] }, NOTIFY])
	]);
	const running = () => page.document.querySelectorAll('.step.running').map((el) => el.id);
	page.window.onRunStep({ path: '1.then.1' });
	assert.deepEqual(running(), ['step-1-then-1']);
	assert.deepEqual(page.document.scrolled, [['step-1-then-1', { block: 'nearest' }]]);
	assert.deepEqual(page.status(), ['<editor.running_step 1.then.1>', false]);
	page.window.onRunStep({ path: '2' });
	assert.deepEqual(running(), ['step-2']);
	assert.equal(page.byId('step-2').className, 'step running');
	page.window.onRunStep({ path: '9' });
	assert.deepEqual(running(), []);
	assert.deepEqual(page.status(), ['<editor.running_step 9>', false]);
});

test('the end of a run clears the highlight, frees Run and tells the outcome', () => {
	const page = openPage([workflow([NOTIFY])]);
	page.click('btn-run');
	page.window.onRunStep({ path: '1' });
	page.window.onRunEnd({ op: 'stop', reason: 'timeout', path: '1' });
	assert.deepEqual(page.document.querySelectorAll('.step.running'), []);
	assert.deepEqual(page.status(), ['<editor.run_failed 1 <reason.timeout>>', true]);
	assert.deepEqual(enabled(page), ['btn-duplicate', 'btn-delete', 'btn-export', 'btn-run']);
	page.window.onRunEnd({ op: 'done' });
	assert.deepEqual(page.status(), ['<editor.run_done>', false]);
	page.window.onRunEnd({ op: 'stop', reason: 'aborted' });
	assert.deepEqual(page.status(), ['<editor.run_failed ? <reason.aborted>>', true]);
});
