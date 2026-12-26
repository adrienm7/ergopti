// tools/test/ui-pages/pages/user-workflows-steps.test.cjs

/**
 * ==============================================================================
 * MODULE: User Workflows Step List Tests
 * DESCRIPTION:
 * The step lists of the workflow editor: how a step is drawn at any depth,
 * moved from its buttons or by a drag, removed, and added with valid starting
 * values.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const {
	CATALOGUE,
	dispatch,
	openPage,
	outline,
	plain,
	workflow
} = require('../support/mutation-user-workflows-page.cjs');

const NOTE = (text) => ({ kind: 'notify', text });
const FRONT = { type: 'app_front', app: 'x' };

/** The texts of a list of notify steps, joined. */
const texts = (steps) => steps.map((step) => step.text).join('');

/** @returns {Element} One of the buttons of a drawn step. */
const button = (page, id, name) => page.byId(id).querySelector('.btn-' + name);

/** Opens a page on notify steps with the given one-letter texts. */
function openLetters(letters) {
	const steps = [...letters].map(NOTE);
	return { steps, page: openPage([workflow(steps)]) };
}

/** The step that owns the focused button, and which button it is. */
const focus = (page) => {
	const focused = page.document.focused;
	if (!focused || !focused.isConnected) return null;
	let at = focused;
	while (!at.classList.contains('step')) at = at.parentNode;
	return [at.id, focused.className];
};

// ==========================================
// ==========================================
// ======= 1/ Drawing =======================
// ==========================================
// ==========================================

test('a step is drawn with its number, its kind and its translated tools', () => {
	const { page } = openLetters('abc');
	assert.deepEqual(outline(page.byId('step-2')).slice(0, 7), [
		'li#step-2.step [draggable=true]',
		'  fieldset.step-box',
		'    legend.step-title "2 · <step.notify>"',
		'    p.step-tools',
		'      button.btn-up [type=button] "<editor.move_up>"',
		'      button.btn-down [type=button] "<editor.move_down>"',
		'      button.btn-remove [type=button] "<editor.remove_step>"'
	]);
	const movable = ['step-1', 'step-2', 'step-3'].map((id) => [
		!button(page, id, 'up').disabled,
		!button(page, id, 'down').disabled
	]);
	assert.deepEqual(movable, [
		[false, true],
		[true, true],
		[true, false]
	]);
});

test('nested steps are numbered as the runner reports them', () => {
	const page = openPage([
		workflow([
			{ kind: 'if', condition: FRONT, then: [NOTE('a'), NOTE('b')], else: [NOTE('c')] },
			{ kind: 'repeat', count: 2, steps: [{ kind: 'repeat', count: 3, steps: [NOTE('d')] }] }
		])
	]);
	assert.deepEqual(
		page.document
			.querySelectorAll('.step')
			.map((step) => [step.id, step.querySelector('.step-title').textContent]),
		[
			['step-1', '1 · <step.if>'],
			['step-1-then-1', '1.then.1 · <step.notify>'],
			['step-1-then-2', '1.then.2 · <step.notify>'],
			['step-1-else-1', '1.else.1 · <step.notify>'],
			['step-2', '2 · <step.repeat>'],
			['step-2-1', '2.1 · <step.repeat>'],
			['step-2-1-1', '2.1.1 · <step.notify>']
		]
	);
	assert.deepEqual(
		page.document.querySelectorAll('.add-step').map((row) => row.querySelector('select').id),
		['add-1-then-', 'add-1-else-', 'add-2-1-', 'add-2-', 'add-root']
	);
});

test('the add row offers every kind of the catalogue, in its order', () => {
	const page = openPage([workflow()]);
	assert.deepEqual(outline(page.byId('steps')), [
		'ol#steps.steps',
		'  li.add-step',
		'    label [for=add-root] "<editor.add_step>"',
		'    select#add-root [selected=0]',
		...Object.keys(CATALOGUE.kinds).map((kind) => `      option [value=${kind}] "<step.${kind}>"`),
		'    button [type=button] "<editor.add>"'
	]);
});

// ==========================================
// ==========================================
// ======= 2/ Moving and removing ===========
// ==========================================
// ==========================================

test('Up and Down move a step by one and keep the focus on the same button', () => {
	const { steps, page } = openLetters('abcd');
	page.click(button(page, 'step-2', 'down'));
	assert.equal(texts(steps), 'acbd');
	assert.deepEqual(focus(page), ['step-3', 'btn-down']);
	assert.deepEqual(page.status(), ['<editor.moved 3>', false]);
	page.click(button(page, 'step-3', 'up'));
	assert.equal(texts(steps), 'abcd');
	assert.deepEqual(focus(page), ['step-2', 'btn-up']);
	assert.deepEqual(page.status(), ['<editor.moved 2>', false]);
	assert.deepEqual(page.titles().length, 4);
	assert.equal(page.byId('f-2-text').value, 'b');
});

test('a step moved to the end keeps the focus on its Up button', () => {
	const { steps, page } = openLetters('abc');
	page.click(button(page, 'step-2', 'down'));
	assert.equal(texts(steps), 'acb');
	assert.deepEqual(focus(page), ['step-3', 'btn-up']);
});

test('a step can be moved to the first place', () => {
	const { steps, page } = openLetters('abc');
	page.click(button(page, 'step-2', 'up'));
	assert.equal(texts(steps), 'bac');
	assert.deepEqual(page.status(), ['<editor.moved 1>', false]);
});

test('a move past either end of the list changes nothing', () => {
	const { steps, page } = openLetters('ab');
	dispatch(button(page, 'step-1', 'up'), 'click');
	dispatch(button(page, 'step-2', 'down'), 'click');
	assert.equal(texts(steps), 'ab');
	assert.deepEqual(page.status(), ['', false]);
});

test('a move is told with the whole number of the step, nested or beyond nine', () => {
	const { steps, page } = openLetters('abcdefghijkl');
	page.click(button(page, 'step-11', 'up'));
	assert.equal(texts(steps), 'abcdefghikjl');
	assert.deepEqual(page.status(), ['<editor.moved 10>', false]);
	assert.deepEqual(focus(page), ['step-10', 'btn-up']);
	page.click(button(page, 'step-10', 'down'));
	assert.deepEqual(page.status(), ['<editor.moved 11>', false]);

	const nested = [NOTE('a'), NOTE('b'), NOTE('c')];
	const inner = openPage([
		workflow([NOTE('z'), { kind: 'repeat', count: 1, steps: nested }, NOTE('y')])
	]);
	inner.click(button(inner, 'step-2-1', 'down'));
	assert.equal(texts(nested), 'bac');
	assert.deepEqual(inner.status(), ['<editor.moved 2.2>', false]);
	assert.deepEqual(focus(inner), ['step-2-2', 'btn-down']);
});

test('Remove takes out that step alone', () => {
	const { steps, page } = openLetters('abc');
	page.click(button(page, 'step-2', 'remove'));
	assert.equal(texts(steps), 'ac');
	assert.deepEqual(page.titles(), ['1 · <step.notify>', '2 · <step.notify>']);
	assert.equal(page.byId('f-2-text').value, 'c');
});

test('a late press on a step another workflow replaced finds nothing to focus', () => {
	const steps = [NOTE('a'), NOTE('b')];
	const page = openPage([workflow(steps), workflow([], { id: 'wf_b', name: 'Empty' })]);
	const down = button(page, 'step-1', 'down');
	const add = page.byId('add-root').parentNode.querySelector('button');
	page.click(page.byId('workflow-list').querySelectorAll('button')[1]);
	dispatch(down, 'click');
	assert.equal(texts(steps), 'ba');
	assert.deepEqual(page.status(), ['<editor.moved 2>', false]);
	dispatch(add, 'click');
	assert.deepEqual(
		steps.map((step) => step.kind),
		['notify', 'notify', 'send_keys']
	);
	assert.equal(focus(page), null);
	assert.deepEqual(page.titles(), []);
});

// ==========================================
// ==========================================
// ======= 3/ Drag and drop =================
// ==========================================
// ==========================================

test('a step dropped on another of its list takes its place', () => {
	const { steps, page } = openLetters('abcd');
	const dataTransfer = {};
	const start = dispatch(page.byId('step-1'), 'dragstart', { dataTransfer });
	assert.equal(dataTransfer.effectAllowed, 'move');
	assert.equal(start.stopped, true);
	assert.equal(dispatch(page.byId('step-3'), 'dragover').defaultPrevented, true);
	const drop = dispatch(page.byId('step-3'), 'drop');
	assert.equal(drop.defaultPrevented, true);
	assert.equal(drop.stopped, true);
	assert.equal(texts(steps), 'bcad');
	assert.equal(page.byId('f-3-text').value, 'a');

	assert.equal(
		dispatch(page.byId('step-1'), 'dragover').defaultPrevented,
		false,
		'the drag ended with the drop'
	);
	dispatch(page.byId('step-4'), 'dragstart', { dataTransfer });
	dispatch(page.byId('step-1'), 'drop');
	assert.equal(texts(steps), 'dbca');
});

test('nothing is dropped without a drag, nor in another list', () => {
	const nested = [NOTE('a'), NOTE('b')];
	const steps = [NOTE('z'), { kind: 'repeat', count: 1, steps: nested }];
	const page = openPage([workflow(steps)]);
	const refused = (id) => {
		const over = dispatch(page.byId(id), 'dragover');
		const drop = dispatch(page.byId(id), 'drop');
		return !over.defaultPrevented && !drop.defaultPrevented && !drop.stopped;
	};
	assert.equal(refused('step-1'), true);
	dispatch(page.byId('step-2-1'), 'dragstart', { dataTransfer: {} });
	assert.equal(refused('step-1'), true, 'a nested step stays in its list');
	assert.equal(texts(nested), 'ab');
	assert.equal(steps.length, 2);
	dispatch(page.byId('step-2-2'), 'drop');
	assert.equal(texts(nested), 'ba');
	assert.equal(steps.length, 2);
});

// ==========================================
// ==========================================
// ======= 4/ Adding ========================
// ==========================================
// ==========================================

/** Adds one step from the add row of a list. */
function add(page, kind, id = 'add-root') {
	page.byId(id).value = kind;
	page.click(page.byId(id).parentNode.querySelector('button'));
}

test('a new step starts with every required field, and no other', () => {
	const expected = {
		send_keys: { combo: 'ctrl+a' },
		type_text: { text: '' },
		wait: { duration_ms: 0 },
		wait_for: { target: { type: 'text', text: '' }, timeout_ms: 100 },
		open: { target_kind: 'app', value: '' },
		capture: { mode: 'full' },
		ocr: { mode: 'full', into: 'text' },
		mouse_click: { x: 0, y: 0 },
		run_action: { action: 'first_action' },
		menu_command: { item: '' },
		if: { condition: { type: 'app_front', app: '' }, then: [], else: [] },
		repeat: { count: 1, steps: [] }
	};
	for (const [kind, fields] of Object.entries(expected)) {
		const steps = [];
		const page = openPage([workflow(steps)], {
			actions: [
				{ id: 'first_action', label: 'First' },
				{ id: 'second_action', label: 'Second' }
			]
		});
		add(page, kind);
		assert.deepEqual(plain(steps), [{ kind, ...fields }], kind);
		assert.deepEqual(page.titles(), [`1 · <step.${kind}>`]);
	}
});

test('an action step without a known action starts on select_all', () => {
	const steps = [];
	const page = openPage([workflow(steps)]);
	add(page, 'run_action');
	assert.deepEqual(plain(steps), [{ kind: 'run_action', action: 'select_all' }]);
});

test('a number starts at its lowest value, a count at one or more', () => {
	const integer = (min) => ({ type: 'integer', required: true, min, max: 9 });
	const kinds = {
		zero: { fields: { count: integer(0), other: integer(0) } },
		five: { fields: { count: integer(5), other: integer(5) } }
	};
	const steps = [];
	const page = openPage([workflow(steps)], { catalogue: { ...CATALOGUE, kinds } });
	add(page, 'zero');
	add(page, 'five');
	assert.deepEqual(plain(steps), [
		{ kind: 'zero', count: 1, other: 0 },
		{ kind: 'five', count: 5, other: 5 }
	]);
});

test('a new menu command points at the first row of the tray, another kind at none', () => {
	const steps = [];
	const page = openPage([workflow(steps)], {
		menu_items: [
			{ value: 'm/reading=wide', label: 'Wide', type: 'choice' },
			{ value: 'm/logs', label: 'Logs', type: 'command' }
		]
	});
	add(page, 'menu_command');
	add(page, 'notify');
	assert.deepEqual(plain(steps), [
		{ kind: 'menu_command', item: 'm/reading', value: 'wide' },
		{ kind: 'notify', text: '' }
	]);
});

test('an added step goes last in its list and takes the focus', () => {
	const nested = [NOTE('a')];
	const steps = [{ kind: 'repeat', count: 1, steps: nested }];
	const page = openPage([workflow(steps)]);
	add(page, 'wait', 'add-1-');
	assert.deepEqual(plain(nested), [NOTE('a'), { kind: 'wait', duration_ms: 0 }]);
	assert.deepEqual(focus(page), ['step-1-2', 'btn-up']);
	add(page, 'wait');
	assert.equal(steps.length, 2);
	assert.deepEqual(focus(page), ['step-2', 'btn-up']);
});
