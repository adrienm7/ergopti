// tools/test/test-mutation-user-workflows-fields.cjs

/**
 * ==============================================================================
 * MODULE: User Workflows Field Tests
 * DESCRIPTION:
 * The controls of a workflow step: which control each field type draws, with
 * its label, bounds, choices and hint, what an edit stores or clears, the tray
 * rows of a menu command, and the type switch of a target or a condition.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const {
	CATALOGUE,
	openPage,
	outline,
	plain,
	workflow
} = require('./support/mutation-user-workflows-page.cjs');

const HINT = '  small "<editor.placeholder_hint>"';
const NONE = '    option [value=] "<editor.none>"';
const OPTIONAL = ' <editor.optional>';

/** The lines of a step's fields, without their section. */
const fieldsOf = (page, id = 'step-1') =>
	outline(page.byId(id).querySelector('.step-fields'))
		.slice(1)
		.map((line) => line.slice(2));

/** The lines of a field: its label, then its control. */
const field = (id, name, ...control) => [
	'p.field',
	`  label [for=${id}] "<field.${name}>"`,
	...control
];

/** The same for a field the step may leave out. */
const optional = (id, name, ...control) => [
	'p.field',
	`  label [for=${id}] "<field.${name}>${OPTIONAL}"`,
	...control
];

/** Translated options of an enum. */
const values = (...names) => names.map((name) => `    option [value=${name}] "<value.${name}>"`);

/** Lines moved right by two levels of the outline's step. */
const nested = (lines) => lines.map((line) => '  ' + line);

/** Opens a page on one step, which the page then edits. */
function openStep(step, data = {}, extra = {}) {
	return openPage([workflow([step], extra)], data);
}

// ==========================================
// ==========================================
// ======= 1/ One control per type ==========
// ==========================================
// ==========================================

test('a text takes a line or an area, with its hint when it takes variables', () => {
	assert.deepEqual(
		fieldsOf(openStep({ kind: 'focus_app', app: 'Firefox' })),
		field('f-1-app', 'app', '  input#f-1-app [type=text; value=Firefox]', HINT)
	);
	assert.deepEqual(
		fieldsOf(openStep({ kind: 'notify', text: 'hi' })),
		field('f-1-text', 'text', '  textarea#f-1-text [rows=2; value=hi]', HINT)
	);
	assert.deepEqual(fieldsOf(openStep({ kind: 'shell', command: 'true' })), [
		...field('f-1-command', 'command', '  textarea#f-1-command [rows=2; value=true]'),
		...optional('f-1-into', 'into', '  input#f-1-into [type=text; value=]')
	]);
});

test('an absent text draws an empty control', () => {
	assert.deepEqual(
		fieldsOf(openStep({ kind: 'notify' })),
		field('f-1-text', 'text', '  textarea#f-1-text [rows=2; value=]', HINT)
	);
	assert.deepEqual(
		fieldsOf(openStep({ kind: 'send_keys', combo: 'ctrl+b' })),
		field('f-1-combo', 'combo', '  input#f-1-combo [type=text; value=ctrl+b]')
	);
});

test('only a text field takes an area or a variable hint', () => {
	const kinds = {
		odd: {
			fields: {
				into: { type: 'variable', required: true, multiline: true, placeholders: true }
			}
		}
	};
	assert.deepEqual(
		fieldsOf(openStep({ kind: 'odd', into: 'x' }, { catalogue: { ...CATALOGUE, kinds } })),
		field('f-1-into', 'into', '  input#f-1-into [type=text; value=x]')
	);
});

test('a number has its bounds, from the catalogue, the timings or the field', () => {
	assert.deepEqual(fieldsOf(openStep({ kind: 'mouse_click', x: 4, y: 0, count: 2 })), [
		...field('f-1-x', 'x', '  input#f-1-x [max=100000; min=0; step=1; type=number; value=4]'),
		...field('f-1-y', 'y', '  input#f-1-y [max=100000; min=0; step=1; type=number; value=0]'),
		...optional(
			'f-1-button',
			'button',
			'  select#f-1-button [selected=0]',
			NONE,
			...values('left', 'right', 'middle')
		),
		...optional(
			'f-1-count',
			'count',
			'  input#f-1-count [max=3; min=1; step=1; type=number; value=2]'
		)
	]);
	assert.deepEqual(
		fieldsOf(openStep({ kind: 'wait', duration_ms: 5 }, { timings: { wait_max_ms: 77 } })),
		field(
			'f-1-duration_ms',
			'duration_ms',
			'  input#f-1-duration_ms [max=77; min=0; step=1; type=number; value=5]'
		)
	);
	const kinds = {
		plain: { fields: { count: { type: 'integer', required: false, min: 2, max: 8 } } }
	};
	assert.deepEqual(
		fieldsOf(openStep({ kind: 'plain' }, { catalogue: { ...CATALOGUE, kinds } })),
		optional('f-1-count', 'count', '  input#f-1-count [max=8; min=2; step=1; type=number; value=]')
	);
});

test('a closed list offers its values, plus none when it is optional', () => {
	const open = openStep({ kind: 'open', target_kind: 'url', value: 'x' });
	assert.deepEqual(
		fieldsOf(open).slice(0, 6),
		field(
			'f-1-target_kind',
			'target_kind',
			'  select#f-1-target_kind [selected=1]',
			...values('app', 'url', 'file')
		)
	);
	const missing = openStep({ kind: 'open', value: 'x' });
	assert.equal(missing.byId('f-1-target_kind').selectedIndex, -1);
	const click = openStep({
		kind: 'click_target',
		target: { type: 'text', text: 'OK' },
		button: 'right'
	});
	assert.deepEqual(
		fieldsOf(click).slice(-6),
		optional(
			'f-1-button',
			'button',
			'  select#f-1-button [selected=2]',
			NONE,
			...values('left', 'right', 'middle')
		).slice(1)
	);
});

test('an action step offers the actions of the host by their labels', () => {
	const actions = [
		{ id: 'copy', label: 'Copy it' },
		{ id: 'paste', label: 'Paste it' }
	];
	assert.deepEqual(
		fieldsOf(openStep({ kind: 'run_action', action: 'paste' }, { actions })),
		field(
			'f-1-action',
			'action',
			'  select#f-1-action [selected=1]',
			'    option [value=copy] "Copy it"',
			'    option [value=paste] "Paste it"'
		)
	);
});

test('an image target offers the images of the workflow, by their names', () => {
	const step = { kind: 'wait_for', target: { type: 'image', image: 'two' }, timeout_ms: 100 };
	const control = (page) => outline(page.byId('f-1-target-image'));
	assert.deepEqual(control(openStep(step, {}, { images: { one: 'AA', two: 'BB' } })), [
		'select#f-1-target-image [selected=1]',
		'  option [value=one] "one"',
		'  option [value=two] "two"'
	]);
	assert.deepEqual(control(openStep(step)), ['select#f-1-target-image [selected=-1]']);
});

test('a list of steps draws its own box, and an absent one is created', () => {
	const step = { kind: 'if', condition: { type: 'app_front', app: 'x' }, then: [] };
	const page = openStep(step);
	assert.deepEqual(plain(step.else), []);
	const boxes = page.byId('step-1').querySelector('.step-fields').children;
	assert.deepEqual(
		boxes.map((box) => outline(box).slice(0, 4)),
		[
			[
				'fieldset.nested',
				'  legend "<field.condition>"',
				'  p.field',
				'    label [for=f-1-condition-type] "<field.type>"'
			],
			[
				'fieldset.nested',
				'  legend "<field.then>"',
				'  ol.steps',
				'    li.add-step'
			],
			['fieldset.nested', '  legend "<field.else>"', '  ol.steps', '    li.add-step']
		]
	);
	const kept = { kind: 'repeat', count: 2, steps: [{ kind: 'notify', text: 'a' }] };
	const repeat = openStep(kept);
	assert.deepEqual(plain(kept.steps), [{ kind: 'notify', text: 'a' }]);
	assert.equal(repeat.byId('f-1-1-text').value, 'a');
});

// ==========================================
// ==========================================
// ======= 2/ Editing =======================
// ==========================================
// ==========================================

test('an edit stores the text or the number typed', () => {
	const step = { kind: 'mouse_click', x: 1, y: 2 };
	const page = openStep(step);
	page.change('f-1-x', '42');
	page.change('f-1-button', 'middle');
	page.change('f-1-count', '3');
	assert.deepEqual(step, { kind: 'mouse_click', x: 42, y: 2, button: 'middle', count: 3 });
	const text = { kind: 'focus_app', app: 'a' };
	openStep(text).change('f-1-app', '12');
	assert.deepEqual(text, { kind: 'focus_app', app: '12' });
});

test('clearing a field removes it when it is optional, empties it when required', () => {
	const click = { kind: 'mouse_click', x: 1, y: 2, button: 'left', count: 3 };
	const page = openStep(click);
	page.change('f-1-button', '');
	page.change('f-1-count', '');
	assert.deepEqual(Object.keys(click), ['kind', 'x', 'y']);
	const text = { kind: 'focus_app', app: 'a' };
	openStep(text).change('f-1-app', '');
	assert.deepEqual(text, { kind: 'focus_app', app: '' });
});

test('editing a shell step of an import approves it by making it local', () => {
	const shell = () => [
		{ kind: 'notify', text: 'a' },
		{ kind: 'shell', command: 'true' }
	];
	const imported = workflow(shell(), { origin: 'import' });
	const page = openPage([imported]);
	page.change('f-1-text', 'b');
	assert.equal(imported.origin, 'import', 'another step approves nothing');
	assert.equal(page.byId('import-banner').hidden, false);
	page.change('f-2-command', 'false');
	assert.equal(imported.origin, 'local');
	assert.equal(imported.steps[1].command, 'false');
	assert.equal(page.byId('import-banner').hidden, true);

	const unknown = workflow(shell(), { origin: 'elsewhere' });
	openPage([unknown]).change('f-2-command', 'false');
	assert.equal(unknown.origin, 'elsewhere', 'only an import is approved');
});

test('a late edit of a shell step whose workflow was deleted touches no other', () => {
	const step = { kind: 'shell', command: 'true' };
	const page = openPage([workflow([step], { origin: 'import' })]);
	const control = page.byId('f-1-command');
	page.click('btn-delete');
	page.click('btn-delete');
	page.change(control, 'late');
	assert.equal(step.command, 'late');
	assert.equal(page.byId('editor').hidden, true);
});

// ==========================================
// ==========================================
// ======= 3/ Menu command ==================
// ==========================================
// ==========================================

const ROWS = [
	{ value: 'm/logs', label: 'Logs', type: 'command' },
	{ value: 'm/check', label: 'Check', type: 'check' },
	{ value: 'm/toggle', label: 'Toggle', type: 'toggle' },
	{ value: 'm/feature', label: 'Feature', type: 'feature' },
	{ value: 'm/spacing=wide', label: 'Wide', type: 'choice' },
	{ value: 'm/odd=a=b', label: 'Odd', type: 'choice' },
	{ value: '=bare', label: 'Bare', type: 'choice' }
];
const ROW_OPTIONS = ROWS.map(({ value, label }) => `  option [value=${value}] "${label}"`);

test('a menu command lists the rows of the tray and selects its own', () => {
	const page = openPage(
		[
			workflow([
				{ kind: 'menu_command', item: 'm/toggle', switch: 'on' },
				{ kind: 'menu_command', item: 'm/spacing', value: 'wide' }
			])
		],
		{ menu_items: ROWS }
	);
	assert.deepEqual(outline(page.byId('f-1-item')), [
		'select#f-1-item [selected=2]',
		...ROW_OPTIONS
	]);
	assert.deepEqual(outline(page.byId('f-2-item')), [
		'select#f-2-item [selected=4]',
		...ROW_OPTIONS
	]);
	assert.deepEqual(fieldsOf(page).slice(0, 3), [
		'p.field',
		'  label [for=f-1-item] "<field.item>"',
		'  select#f-1-item [selected=2]'
	]);
});

test('a stored row the tray does not draw is listed first, for its step alone', () => {
	const steps = [
		{ kind: 'menu_command', item: 'm/gone', value: 'x' },
		{ kind: 'menu_command', item: 'm/logs' },
		{ kind: 'menu_command' }
	];
	const page = openPage([workflow(steps)], { menu_items: ROWS });
	assert.deepEqual(outline(page.byId('f-1-item')), [
		'select#f-1-item [selected=0]',
		'  option [value=m/gone=x] "m/gone=x"',
		...ROW_OPTIONS
	]);
	assert.deepEqual(outline(page.byId('f-2-item')), [
		'select#f-2-item [selected=0]',
		...ROW_OPTIONS
	]);
	assert.deepEqual(outline(page.byId('f-3-item')), [
		'select#f-3-item [selected=-1]',
		...ROW_OPTIONS
	]);
	assert.deepEqual(plain(steps[0]), { kind: 'menu_command', item: 'm/gone', value: 'x' });
});

test('picking a row sets the item, with the value or the mode that row takes', () => {
	const step = { kind: 'menu_command', item: 'm/logs' };
	const page = openStep(step, { menu_items: ROWS });
	const picked = (value) => {
		page.change('f-1-item', value);
		assert.equal(page.document.focusedId, 'f-1-item', 'the redrawn select keeps the focus');
		assert.equal(page.byId('f-1-item').value, value);
		return plain(step);
	};
	const kind = 'menu_command';
	assert.deepEqual(picked('m/check'), { kind, item: 'm/check', switch: 'toggle' });
	page.change('f-1-switch', 'off');
	assert.deepEqual(picked('m/toggle'), { kind, item: 'm/toggle', switch: 'off' });
	assert.deepEqual(picked('m/spacing=wide'), { kind, item: 'm/spacing', value: 'wide' });
	assert.equal(page.byId('f-1-value').value, 'wide');
	assert.deepEqual(picked('m/feature'), { kind, item: 'm/feature', switch: 'toggle' });
	assert.deepEqual(picked('m/odd=a=b'), { kind, item: 'm/odd', value: 'a=b' });
	assert.deepEqual(picked('=bare'), { kind, item: '', value: 'bare' });
	assert.deepEqual(picked('m/toggle'), { kind, item: 'm/toggle', switch: 'toggle' });
	assert.deepEqual(picked('m/logs'), { kind, item: 'm/logs' });
});

test('a change to no row keeps the step; a late one keeps the shown workflow', () => {
	const step = { kind: 'menu_command', item: 'm/logs' };
	const page = openPage([workflow([step]), workflow([], { id: 'wf_b', name: 'Empty' })], {
		menu_items: ROWS
	});
	const control = page.byId('f-1-item');
	page.change(control, 'm/none');
	assert.deepEqual(plain(step), { kind: 'menu_command', item: 'm/logs' });
	page.click(page.byId('workflow-list').querySelectorAll('button')[1]);
	page.change(control, 'm/check');
	assert.equal(step.item, 'm/check');
	assert.equal(page.byId('input-name').value, 'Empty');
	assert.deepEqual(page.titles(), []);
});

// ==========================================
// ==========================================
// ======= 4/ Targets and conditions ========
// ==========================================
// ==========================================

test('a target draws its type, then the fields of that type', () => {
	assert.deepEqual(
		fieldsOf(
			openStep({ kind: 'wait_for', target: { type: 'text', text: 'OK' }, timeout_ms: 100 })
		).slice(0, 11),
		[
			'fieldset.nested',
			'  legend "<field.target>"',
			...nested(
				field(
					'f-1-target-type',
					'type',
					'  select#f-1-target-type [selected=1]',
					...values('image', 'text')
				)
			),
			...nested(field('f-1-target-text', 'text', '  input#f-1-target-text [type=text; value=OK]', HINT))
		]
	);
});

test('a condition draws its type, then the fields it declares', () => {
	const condition = { type: 'matches', source: 'variable', op: 'contains' };
	const page = openPage([
		workflow([{ kind: 'repeat', count: 1, steps: [{ kind: 'if', condition, then: [] }] }])
	]);
	const id = 'f-1-1-condition';
	assert.deepEqual(outline(page.byId('step-1-1').querySelector('.nested')), [
		'fieldset.nested',
		'  legend "<field.condition>"',
		...nested(
			field(
				`${id}-type`,
				'type',
				`  select#${id}-type [selected=2]`,
				...values('visible', 'app_front', 'matches')
			)
		),
		...nested(
			field(
				`${id}-source`,
				'source',
				`  select#${id}-source [selected=1]`,
				...values('clipboard', 'variable')
			)
		),
		...nested(
			optional(`${id}-variable`, 'variable', `  input#${id}-variable [type=text; value=]`)
		),
		...nested(
			field(
				`${id}-op`,
				'op',
				`  select#${id}-op [selected=1]`,
				...values('equals', 'contains', 'starts_with', 'empty')
			)
		),
		...nested(
			optional(`${id}-value`, 'value', `  textarea#${id}-value [rows=2; value=]`, HINT)
		)
	]);
	page.change(`${id}-variable`, 'seen');
	assert.equal(condition.variable, 'seen');
});

test('another type starts from its own required fields alone', () => {
	const step = {
		kind: 'if',
		condition: { type: 'app_front', app: 'x' },
		then: [],
		else: []
	};
	const page = openStep(step);
	page.change('f-1-condition-type', 'matches');
	assert.deepEqual(plain(step.condition), { type: 'matches', source: 'clipboard', op: 'equals' });
	assert.equal(page.byId('f-1-condition-op').value, 'equals');
	page.change('f-1-condition-type', 'visible');
	assert.deepEqual(plain(step.condition), {
		type: 'visible',
		target: { type: 'text', text: '' }
	});
	page.change('f-1-condition-target-type', 'image');
	assert.deepEqual(plain(step.condition.target), { type: 'image', image: '' });
	assert.equal(page.byId('f-1-condition-target-image').selectedIndex, -1);
});
