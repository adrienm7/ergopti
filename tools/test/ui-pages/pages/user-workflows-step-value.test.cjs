// tools/test/ui-pages/pages/user-workflows-step-value.test.cjs

/**
 * ==============================================================================
 * MODULE: Values of Action Steps
 * DESCRIPTION:
 * The control of an action step's value, the walk of nested steps, the renaming
 * of imported workflows and what an import must approve.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { test } = require('node:test');
const { shared } = require('../../../lib/paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');

/** A small element: what the module sets and the tests read. */
function element(tag) {
	return {
		tag,
		children: [],
		attributes: {},
		listeners: {},
		append(...nodes) {
			this.children.push(...nodes);
		},
		appendChild(node) {
			this.children.push(node);
		},
		setAttribute(name, value) {
			this.attributes[name] = value;
		},
		addEventListener(type, listener) {
			this.listeners[type] = listener;
		}
	};
}

const sandbox = withMutant({ document: { createElement: element } });
sandbox.window = sandbox;
vm.createContext(sandbox);
for (const file of ['program_parameter.js', 'user_workflows/step_value.js'])
	vm.runInContext(fs.readFileSync(shared(`ui/${file}`), 'utf8'), sandbox, { filename: file });
const { control, missing, adopt, needsApproval, answers, forget } = sandbox.ErgoptiStepValue;
const plain = (value) => (value === undefined ? value : JSON.parse(JSON.stringify(value)));

const ACTIONS = [
	{ id: 'run_wf', parameter: 'workflow' },
	{ id: 'run_prog', parameter: 'program' },
	{ id: 'menu', parameter: 'menu_item' },
	{ id: 'cmd', parameter: 'command' },
	{ id: 'apple', parameter: 'apple_shortcut' },
	{ id: 'key', parameter: 'key' },
	{ id: 'plain' }
];
const action = (id, extra) => ({ kind: 'run_action', action: id, ...extra });

/** A page that records what the control stores and asks. */
function page(extra = {}) {
	const changed = [];
	const asked = [];
	return {
		changed,
		asked,
		page: {
			actions: ACTIONS,
			workflows: [
				{ id: 'a', name: 'Alpha' },
				{ id: 'b', name: 'Beta' }
			],
			menuItems: [{ value: 'm/x', label: 'Row X' }],
			executableSyntax: 'posix',
			translate: (key) => `<${key}>`,
			changed: (step, value) => changed.push(value),
			ask: (step, id) => asked.push(id),
			...extra
		}
	};
}

test('an action without a value, or unknown here, has no control', () => {
	for (const step of [action('plain'), action('gone'), { kind: 'wait' }])
		assert.equal(control(step, 'f', page().page), null);
});

test('the first step still missing its value is named by its path', () => {
	const steps = [
		{ kind: 'notify' },
		action('plain'),
		action('cmd', { parameter: 'x' }),
		{ kind: 'if', then: [{ kind: 'wait' }], else: [action('key')] },
		action('cmd')
	];
	assert.equal(missing(steps, ACTIONS), '4.else.1');
	steps[3].else[0].parameter = 'k';
	assert.equal(missing(steps, ACTIONS), '5');
	steps[4].parameter = '';
	assert.equal(missing(steps, ACTIONS), null);
	assert.equal(missing([{ kind: 'repeat', steps: [action('key')] }], ACTIONS), '1.1');
	assert.equal(missing([{ kind: 'if', then: [action('key')] }], ACTIONS), '1.then.1');
	assert.equal(missing([{ kind: 'notify', action: 'cmd' }], ACTIONS), null);
});

test('the select of a workflow keeps what is stored', () => {
	const read = (step) => {
		const made = page();
		const row = control(step, 'f', made.page);
		const [label, select] = row.children;
		assert.equal(row.className, 'field');
		assert.deepEqual([row, label, select, ...select.children].map((node) => node.tag).slice(0, 4), [
			'p',
			'label',
			'select',
			'option'
		]);
		assert.equal(label.htmlFor, 'f');
		assert.equal(label.textContent, '<workflows.field.parameter>');
		assert.equal(select.id, 'f');
		return { select, made, options: select.children.map((o) => [o.value, o.textContent]) };
	};
	const none = read(action('run_wf'));
	assert.deepEqual(none.options, [
		['', '<workflows.editor.none>'],
		['a', 'Alpha'],
		['b', 'Beta']
	]);
	assert.equal(none.select.value, '');
	const held = read(action('run_wf', { parameter: 'b' }));
	assert.deepEqual(held.options, [
		['a', 'Alpha'],
		['b', 'Beta']
	]);
	assert.equal(held.select.value, 'b');
	const gone = read(action('run_wf', { parameter: 'zz' }));
	assert.deepEqual(gone.options[0], ['zz', 'zz']);
	assert.equal(gone.options.length, 3);
	gone.select.value = 'a';
	gone.select.listeners.change();
	assert.deepEqual(gone.made.changed, ['a']);
});

/** The two fields of a program control. */
function program(step) {
	const made = page();
	const box = control(step, 'f', made.page);
	const [legend, pathRow, argumentRow] = box.children;
	assert.deepEqual(
		[legend, pathRow, ...pathRow.children, argumentRow.children[1]].map((node) => node.tag),
		['legend', 'p', 'label', 'input', 'textarea']
	);
	assert.equal(argumentRow.children[0].textContent, '<workflows.editor.program_arguments>');
	return { box, legend, made, path: pathRow.children[1], lines: argumentRow.children[1], pathRow };
}

test('a program is shown as its path and arguments, stored once valid', () => {
	const stored = JSON.stringify({
		version: 1,
		executable: '/bin/a',
		arguments: ['-x', 'y z']
	});
	const step = action('run_prog', { parameter: stored });
	const shown = program(step);
	assert.equal(shown.box.tag, 'fieldset');
	assert.equal(shown.box.className, 'nested');
	assert.equal(shown.legend.textContent, '<workflows.field.parameter>');
	assert.equal(shown.path.id, 'f');
	assert.equal(shown.path.type, 'text');
	assert.equal(shown.path.spellcheck, false);
	assert.equal(shown.lines.spellcheck, false);
	assert.equal(shown.lines.rows, 2);
	assert.equal(shown.lines.id, 'f-arguments');
	assert.equal(shown.pathRow.children[0].textContent, '<workflows.editor.program_path>');
});

test('the fields of a stored program and of a step without one', () => {
	const parameter = sandbox.ProgramParameter.encode('/bin/a', ['-x', 'y z'], 'posix');
	const stored = program(action('run_prog', { parameter }));
	assert.equal(stored.path.value, '/bin/a');
	assert.equal(stored.lines.value, '-x\ny z');
	const empty = program(action('run_prog'));
	assert.equal(empty.path.value, '');
	assert.equal(empty.lines.value, '');
});

test('what is typed for an invalid program is kept until it is valid or forgotten', () => {
	const step = action('run_prog');
	const first = program(step);
	first.path.value = 'relative';
	first.lines.value = 'one\ntwo';
	first.path.listeners.change();
	assert.deepEqual(first.made.changed, ['']);
	const redrawn = program(step);
	assert.equal(redrawn.path.value, 'relative');
	assert.equal(redrawn.lines.value, 'one\ntwo');
	forget(step);
	assert.equal(program(step).path.value, '');
	first.lines.listeners.change();
	redrawn.path.value = '/bin/b';
	redrawn.lines.value = '';
	redrawn.lines.listeners.change();
	const expected = sandbox.ProgramParameter.encode('/bin/b', [], 'posix');
	assert.deepEqual(redrawn.made.changed, [expected]);
	assert.equal(program(step).path.value, '', 'a valid value drops what was typed');
});

test('a prompted value is shown in full beside its button', () => {
	const text = (step, extra) => {
		const made = page(extra);
		const row = control(step, 'f', made.page);
		const [label, shown, choose] = row.children;
		assert.equal(label.textContent, '<workflows.field.parameter>');
		return { shown, choose, made };
	};
	const none = text(action('cmd'));
	assert.equal(none.choose.tag, 'button');
	assert.equal(none.shown.tag, 'output');
	assert.equal(none.shown.textContent, '<workflows.editor.no_value>');
	assert.equal(none.choose.type, 'button');
	assert.equal(none.choose.id, 'f-choose');
	assert.equal(none.choose.textContent, '<workflows.editor.choose_value>');
	assert.equal(none.choose.attributes['aria-describedby'], 'f');
	none.choose.listeners.click();
	assert.deepEqual(none.made.asked, ['f-choose']);
	for (const [id, parameter, shown] of [
		['key', 'ctrl+a', 'ctrl+a'],
		['key', '{"name":"n"}', '{"name":"n"}'],
		['cmd', '{"command":"ls -l","name":"n"}', 'ls -l'],
		['apple', '{"name":"Mail"}', 'Mail'],
		['cmd', '{"other":1}', '{"other":1}'],
		['cmd', 'not json', 'not json'],
		['menu', 'm/x', 'Row X'],
		['menu', 'm/x:on', 'Row X : on'],
		['menu', 'm/x:off', 'Row X : off'],
		['menu', 'm/x:toggle', 'Row X : toggle'],
		['menu', 'm/x:onward', 'm/x:onward'],
		['menu', 'm/y:on', 'm/y:on']
	])
		assert.equal(text(action(id, { parameter })).shown.textContent, shown, parameter);
});

test('imported workflows are stamped, renamed on a clash, and their calls follow', () => {
	const own = [
		{ id: 'a', steps: [] },
		{ id: 'c', steps: [] }
	];
	const call = (parameter) => action('run_wf', { parameter });
	const then = [call('a'), call('b'), call('c'), action('cmd', { parameter: 'a' })];
	const imported = [
		{ id: 'a', steps: [call('a')] },
		{ id: 'b', steps: [{ kind: 'if', then }] },
		{ id: 'c', steps: [] }
	];
	const ids = ['n1', 'n2'];
	adopt(own, imported, () => ids.shift(), 'run_wf');
	assert.deepEqual(plain(own.map((w) => [w.id, w.origin ?? 'kept'])), [
		['a', 'kept'],
		['c', 'kept'],
		['n1', 'import'],
		['b', 'import'],
		['n2', 'import']
	]);
	assert.equal(own[2].steps[0].parameter, 'n1');
	assert.deepEqual(
		own[3].steps[0].then.map((step) => step.parameter),
		['n1', 'b', 'n2', 'a'],
		'another action keeps its value'
	);
});

test('commands and programs need approval, at any depth', () => {
	const catalogue = { approved_actions: ['run_prog'] };
	const nested = (step) => [{ kind: 'repeat', steps: [{ kind: 'if', else: [step] }] }];
	assert.equal(needsApproval(nested({ kind: 'shell' }), catalogue), true);
	assert.equal(needsApproval(nested(action('run_prog')), catalogue), true);
	assert.equal(needsApproval(nested(action('cmd')), catalogue), false);
	assert.equal(needsApproval([{ kind: 'notify', action: 'run_prog' }], catalogue), false);
	assert.equal(needsApproval([{ kind: 'shell' }, { kind: 'notify' }], catalogue), true);
	assert.equal(needsApproval([], catalogue), false);
});

test('an answer is for a step the edited workflow still holds, with the action asked', () => {
	const step = action('cmd');
	const asking = { step, action: 'cmd' };
	const result = { target: 'cmd' };
	const holding = { steps: [{ kind: 'notify' }, { kind: 'repeat', steps: [step] }] };
	assert.equal(answers(asking, result, holding), true);
	assert.equal(answers(asking, result, { steps: [step, { kind: 'notify' }] }), true);
	assert.equal(answers(null, result, holding), false, 'nothing was asked');
	assert.equal(answers(asking, { target: 'key' }, holding), false, 'another question');
	assert.equal(answers(asking, result, { steps: [action('cmd')] }), false, 'the step is gone');
	assert.equal(answers(asking, result, undefined), false, 'no workflow is edited');
	step.action = 'key';
	assert.equal(answers(asking, result, holding), false, 'the step runs another action now');
});

test('a step gets the focus on its first control that can take it', () => {
	const { focusStep } = sandbox.ErgoptiStepValue;
	const step = (buttons, field) => {
		const focused = [];
		const make = (name, disabled) => ({ disabled, focus: () => focused.push(name) });
		const controls = Object.fromEntries(
			Object.entries(buttons).map(([name, disabled]) => [`.btn-${name}`, make(name, disabled)])
		);
		const fields = {
			querySelector: (selector) =>
				selector === 'input, select, textarea' && field ? make('field', false) : null
		};
		return {
			focused,
			querySelector: (selector) => {
				// As the DOM, which refuses a selector that says nothing.
				if (selector === '') throw new SyntaxError('empty selector');
				return selector === '.step-fields' ? fields : (controls[selector] ?? null);
			}
		};
	};
	const taken = (node, ...preferred) => {
		focusStep(node, ...preferred);
		return node.focused;
	};
	assert.deepEqual(taken(step({ up: false, down: false }, true)), ['up']);
	assert.deepEqual(taken(step({ up: false, down: false }, true), '.btn-down'), ['down']);
	assert.deepEqual(taken(step({ up: true, down: false }, true)), ['down']);
	assert.deepEqual(taken(step({ up: false, down: true }, true), '.btn-down'), ['up']);
	assert.deepEqual(taken(step({ up: true, down: true }, true)), ['field']);
	assert.deepEqual(taken(step({ up: true, down: true }, false)), []);
});

test('a new field starts from a value its type accepts', () => {
	const { defaultValue } = sandbox.ErgoptiStepValue;
	const start = (spec, name = 'x', actions = []) =>
		JSON.parse(JSON.stringify(defaultValue(spec, name, actions)));
	assert.equal(start({ type: 'integer', min: 0 }), 0);
	assert.equal(start({ type: 'integer', min: 5 }), 5);
	assert.equal(start({ type: 'integer', min: 0 }, 'count'), 1);
	assert.equal(start({ type: 'integer', min: 3 }, 'count'), 3);
	assert.equal(start({ type: 'enum', values: ['b', 'a'] }), 'b');
	assert.equal(start({ type: 'shortcut' }), 'ctrl+a');
	assert.equal(start({ type: 'variable' }), 'text');
	assert.equal(start({ type: 'action' }, 'action', [{ id: 'copy' }, { id: 'cut' }]), 'copy');
	assert.equal(start({ type: 'action' }), 'select_all');
	assert.deepEqual(start({ type: 'steps' }), []);
	assert.deepEqual(start({ type: 'target' }), { type: 'text', text: '' });
	assert.deepEqual(start({ type: 'condition' }), { type: 'app_front', app: '' });
	assert.equal(start({ type: 'text' }), '');
});
