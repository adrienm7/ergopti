// tools/test/ui-pages/pages/user-workflows-host.test.cjs

/**
 * ==============================================================================
 * MODULE: Workflow Editor Approval Banner And Host Entry Points
 * DESCRIPTION:
 * The approval banner of imported shell steps and what the host calls back into
 * the workflow editor.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const {
	openPage,
	outline,
	plain,
	workflow,
	SHELL,
	NOTIFY
} = require('../support/mutation-user-workflows-page.cjs');

const ACTION_BUTTONS = ['btn-duplicate', 'btn-delete', 'btn-export', 'btn-run', 'btn-stop'];

/** Which of the state-dependent buttons can be pressed. */
const enabled = (page) => ACTION_BUTTONS.filter((id) => !page.byId(id).disabled);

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
		true,
		'a command held in any step list is shown before it can run'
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
	assert.equal(page.document.querySelectorAll('.step.running').length, 0);
	assert.deepEqual(page.status(), ['<editor.run_failed 1 <reason.timeout>>', true]);
	assert.deepEqual(enabled(page), ['btn-duplicate', 'btn-delete', 'btn-export', 'btn-run']);
	page.window.onRunEnd({ op: 'done' });
	assert.deepEqual(page.status(), ['<editor.run_done>', false]);
	page.window.onRunEnd({ op: 'stop', reason: 'aborted' });
	assert.deepEqual(page.status(), ['<editor.run_failed ? <reason.aborted>>', true]);
});
