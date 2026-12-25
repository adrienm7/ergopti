// tools/test/ui-pages/pages/workflow-model-steps.test.cjs

/**
 * ==============================================================================
 * MODULE: Workflow Model Step Tests
 * DESCRIPTION:
 * What the workflow model accepts and refuses in the steps of a workflow: the
 * closed key sets, every field type with its bounds, targets and conditions,
 * nested lists, and the reason and JSON Pointer of the first refusal.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const {
	CATALOGUE,
	TIMINGS,
	VOCABULARY,
	loadModel,
	plain,
	workflow
} = require('../support/mutation-user-workflows-page.cjs');

const Model = loadModel();
const CONTEXT = { vocabulary: VOCABULARY, timings: TIMINGS };
const NOTIFY = { kind: 'notify', text: 'hi' };
const FRONT = { type: 'app_front', app: 'x' };

/** The refusal of a list of steps, or null when it is accepted. */
function refusal(steps, { limits = {}, extra = {}, ...changes } = {}) {
	const catalogue = { ...CATALOGUE, ...changes, limits: { ...CATALOGUE.limits, ...limits } };
	const result = plain(Model.validateWorkflow(workflow(steps, extra), catalogue, CONTEXT));
	if (result.ok) {
		assert.deepEqual(result, { ok: true });
		return null;
	}
	return `${result.reason} ${result.path}`;
}

/** Checks each [step, expected refusal] pair on its own. */
function eachStep(cases, options) {
	for (const [step, expected] of cases)
		assert.equal(refusal([step], options), expected, JSON.stringify(step));
}

/** Runs one check of a catalogue with a single step kind. */
const withField = (spec, value) =>
	refusal([{ kind: 'probe', field: value }], { kinds: { probe: { fields: { field: spec } } } });

test('a step is an object with a known kind', () => {
	eachStep([
		[NOTIFY, null],
		[null, 'not_object /steps/0'],
		[5, 'not_object /steps/0'],
		['notify', 'not_object /steps/0'],
		[[], 'not_object /steps/0'],
		[{}, 'missing_field /steps/0/kind'],
		[{ kind: 5 }, 'bad_type /steps/0/kind'],
		[{ kind: 'dance' }, 'unknown_kind /steps/0/kind'],
		[{ kind: 'constructor' }, 'unknown_kind /steps/0/kind']
	]);
	assert.equal(refusal([NOTIFY, NOTIFY, null]), 'not_object /steps/2');
});

test('an unknown key is refused, the first in order, its name escaped', () => {
	eachStep([
		[{ ...NOTIFY, zeta: 1, alpha: 1, mid: 1 }, 'unknown_key /steps/0/alpha'],
		[{ ...NOTIFY, 'a/b~c/d~': 1 }, 'unknown_key /steps/0/a~1b~0c~1d~0'],
		[{ kind: 'notify', extra: 1 }, 'unknown_key /steps/0/extra']
	]);
});

test('the first missing or bad field is named in the order of the names', () => {
	eachStep([
		[{ kind: 'notify' }, 'missing_field /steps/0/text'],
		[{ kind: 'mouse_move', y: 1 }, 'missing_field /steps/0/x'],
		[{ kind: 'mouse_move', x: 1 }, 'missing_field /steps/0/y'],
		[{ kind: 'capture', mode: 'none', into: '1x' }, 'bad_identifier /steps/0/into'],
		[{ kind: 'capture', mode: 'none' }, 'bad_enum /steps/0/mode'],
		[{ kind: 'capture', mode: 'full' }, null]
	]);
	const kinds = {
		probe: { fields: { 'b/~': { type: 'text', required: true } } }
	};
	assert.equal(refusal([{ kind: 'probe' }], { kinds }), 'missing_field /steps/0/b~1~0');
});

test('a note is a short line, on any step', () => {
	const limits = { name_bytes: 5 };
	eachStep(
		[
			[{ ...NOTIFY, note: 'hello' }, null],
			[{ ...NOTIFY, note: 'hello!' }, 'too_long /steps/0/note'],
			[{ ...NOTIFY, note: '' }, 'bad_text /steps/0/note'],
			[{ ...NOTIFY, note: 'a\nb' }, 'bad_text /steps/0/note'],
			[{ ...NOTIFY, note: 5 }, 'bad_type /steps/0/note']
		],
		{ limits, extra: { name: 'Alpha' } }
	);
});

test('a shortcut is one the grammar reads', () => {
	eachStep([
		[{ kind: 'send_keys', combo: 'ctrl+enter' }, null],
		[{ kind: 'send_keys', combo: 'enter' }, 'bad_shortcut /steps/0/combo'],
		[{ kind: 'send_keys', combo: 5 }, 'bad_type /steps/0/combo']
	]);
});

test('an integer keeps its bounds, taken from the limits, the timings or the field', () => {
	const wait = (duration_ms) => ({ kind: 'wait', duration_ms });
	const repeat = (count) => ({ kind: 'repeat', count, steps: [] });
	eachStep([
		[wait(0), null],
		[wait(-1), 'out_of_range /steps/0/duration_ms'],
		[wait(600000), null],
		[wait(600001), 'out_of_range /steps/0/duration_ms'],
		[wait(1.5), 'bad_type /steps/0/duration_ms'],
		[wait('5'), 'bad_type /steps/0/duration_ms'],
		[repeat(1), null],
		[repeat(0), 'out_of_range /steps/0/count'],
		[repeat(1000), null],
		[repeat(1001), 'out_of_range /steps/0/count']
	]);
	const spec = { type: 'integer', min: 2, max: 4 };
	assert.equal(withField(spec, 1), 'out_of_range /steps/0/field');
	assert.equal(withField(spec, 2), null);
	assert.equal(withField(spec, 4), null);
	assert.equal(withField(spec, 5), 'out_of_range /steps/0/field');
});

test('a bound or a field type declared nowhere stops the check', () => {
	assert.throws(() => withField({ type: 'integer', min: 0, max_limit: 'toString' }, 1), {
		message: 'workflow_model: no bound named toString'
	});
	assert.throws(() => withField({ type: 'colour' }, 1), {
		message: 'workflow_model: no field type colour'
	});
	assert.throws(() => refusal([{}], { reasons: ['bad_type'] }), {
		message: 'workflow_model: undeclared reason missing_field'
	});
});

test('an enum takes one of its values', () => {
	const open = (target_kind) => ({ kind: 'open', target_kind, value: 'x' });
	eachStep([
		[open('app'), null],
		[open('file'), null],
		[open('folder'), 'bad_enum /steps/0/target_kind'],
		[open(5), 'bad_type /steps/0/target_kind']
	]);
});

test('a variable is an identifier, and only distinct names count', () => {
	const get = (into) => ({ kind: 'clipboard_get', into });
	eachStep([
		[get('_a1'), null],
		[get('1a'), 'bad_identifier /steps/0/into'],
		[get(5), 'bad_type /steps/0/into']
	]);
	const limits = { variables_max: 2 };
	assert.equal(refusal([get('a'), get('b'), get('a'), get('b')], { limits }), null);
	assert.equal(
		refusal([get('a'), get('b'), get('c')], { limits }),
		'too_many_variables /steps/2/into'
	);
});

test('an action is a lower-case name of at most 64 characters', () => {
	const refused = 'bad_identifier /steps/0/action';
	eachStep(
		[
			['a', null],
			['select_all2', null],
			['a'.repeat(64), null],
			['a'.repeat(65), refused],
			['', refused],
			['1a', refused],
			['_a', refused],
			['A', refused],
			['Aab', refused],
			['aB', refused],
			['ab!', refused],
			['!ab', refused],
			['a b', refused],
			[5, 'bad_type /steps/0/action']
		].map(([action, expected]) => [{ kind: 'run_action', action }, expected])
	);
});

test('a menu item is a menu key and a row, within 256 characters', () => {
	const refused = 'bad_menu_item /steps/0/item';
	eachStep(
		[
			['a/b', null],
			['a1_z/B.c_9.', null],
			['m/_', null],
			['m/7', null],
			['m/' + 'r'.repeat(254), null],
			['m/' + 'r'.repeat(255), refused],
			['', refused],
			['a', refused],
			['a/', refused],
			['/b', refused],
			['A/b', refused],
			['1/b', refused],
			['_a/b', refused],
			['1a/b', refused],
			['aB/b', refused],
			['a-b/c', refused],
			['a/.b', refused],
			['a/-b', refused],
			['a/b-c', refused],
			['a/b/c', refused],
			['a/b ', refused],
			[5, 'bad_type /steps/0/item']
		].map(([item, expected]) => [{ kind: 'menu_command', item }, expected])
	);
});

test('a menu command takes a mode or a value, never both', () => {
	const row = { kind: 'menu_command', item: 'a/b' };
	eachStep([
		[{ ...row, switch: 'on' }, null],
		[{ ...row, value: 'wide' }, null],
		[{ ...row, switch: 'on', value: 'wide' }, 'bad_menu_item /steps/0/value']
	]);
	const fields = { switch: { type: 'text' }, value: { type: 'text' } };
	assert.equal(
		refusal([{ kind: 'other', switch: 'on', value: 'wide' }], { kinds: { other: { fields } } }),
		null,
		'the rule belongs to a menu command'
	);
});

test('an image names one the workflow embeds', () => {
	const click = (image) => [{ kind: 'click_target', target: { type: 'image', image } }];
	const extra = { images: { pic: 'iVBORw0KGgoA' } };
	const at = '/steps/0/target/image';
	assert.equal(refusal(click('pic'), { extra }), null);
	assert.equal(refusal(click('other'), { extra }), `unknown_image ${at}`);
	assert.equal(refusal(click('toString'), { extra }), `unknown_image ${at}`);
	assert.equal(refusal(click('a-b'), { extra }), `bad_identifier ${at}`);
	assert.equal(refusal(click(5), { extra }), `bad_type ${at}`);
	assert.equal(refusal(click('pic')), `unknown_image ${at}`);
});

test('a target is an object of a known type with the fields of that type', () => {
	const at = '/steps/0/target';
	eachStep(
		[
			[{ type: 'text', text: 'OK' }, null],
			['text', `not_object ${at}`],
			[null, `not_object ${at}`],
			[{ text: 'OK' }, `missing_field ${at}/type`],
			[{ type: 5 }, `bad_type ${at}/type`],
			[{ type: 'toString' }, `bad_enum ${at}/type`],
			[{ type: 'visible' }, `bad_enum ${at}/type`],
			[{ type: 'text', text: 'OK', image: 'x' }, `unknown_key ${at}/image`],
			[{ type: 'text' }, `missing_field ${at}/text`],
			[{ type: 'text', text: '' }, `bad_text ${at}/text`]
		].map(([target, expected]) => [{ kind: 'click_target', target }, expected])
	);
});

test('a condition is checked by its type, down to its own target', () => {
	const at = '/steps/0/condition';
	const matches = (fields) => ({ type: 'matches', source: 'clipboard', op: 'equals', ...fields });
	eachStep(
		[
			[FRONT, null],
			[{ type: 'visible', target: { type: 'text', text: 'OK' } }, null],
			[{ type: 'visible', target: { type: 'text' } }, `missing_field ${at}/target/text`],
			[{ type: 'text', text: 'OK' }, `bad_enum ${at}/type`],
			[{ ...FRONT, fields: 1 }, `unknown_key ${at}/fields`],
			[matches({ value: 'x' }), null],
			[matches({ value: '' }), null],
			[matches({}), `value_required ${at}/value`],
			[matches({ op: 'empty' }), null],
			[matches({ source: 'variable', value: 'x' }), `variable_required ${at}/variable`],
			[matches({ source: 'variable' }), `variable_required ${at}/variable`],
			[matches({ source: 'variable', variable: 'v', value: 'x' }), null],
			[matches({ source: 'variable', variable: 'v', op: 'empty' }), null],
			[matches({ source: 'variable', variable: 'v' }), `value_required ${at}/value`]
		].map(([condition, expected]) => [{ kind: 'if', condition, then: [] }, expected])
	);
});

test('a list of steps is an array, checked at its own path', () => {
	const branch = (then, other) => ({ kind: 'if', condition: FRONT, then, else: other });
	eachStep([
		[branch([NOTIFY], [NOTIFY]), null],
		[branch({}, []), 'bad_type /steps/0/then'],
		[branch([NOTIFY, {}], []), 'missing_field /steps/0/then/1/kind'],
		[branch([], [NOTIFY, NOTIFY, {}]), 'missing_field /steps/0/else/2/kind']
	]);
	assert.equal(refusal('steps'), 'bad_type /steps');
});

test('the depth of the lists is bounded, whatever comes before', () => {
	const repeat = (...steps) => ({ kind: 'repeat', count: 1, steps });
	const limits = { depth_max: 2 };
	assert.equal(refusal([repeat(NOTIFY)], { limits }), null);
	assert.equal(refusal([repeat(repeat())], { limits }), null);
	assert.equal(refusal([repeat(repeat(NOTIFY))], { limits }), 'too_deep /steps/0/steps/0/steps/0');
	const both = { kind: 'if', condition: FRONT, then: [NOTIFY], else: [NOTIFY] };
	assert.equal(refusal([both, repeat(NOTIFY)], { limits }), null);
	assert.equal(refusal([NOTIFY], { limits: { depth_max: 0 } }), 'too_deep /steps/0');
});

test('the steps are counted across the lists, and refused at the root list', () => {
	const repeat = { kind: 'repeat', count: 1, steps: [NOTIFY, NOTIFY] };
	const limits = { steps_max: 4 };
	assert.equal(refusal([repeat, NOTIFY], { limits }), null);
	assert.equal(refusal([NOTIFY, NOTIFY, repeat], { limits }), 'too_many_steps /steps');
});
