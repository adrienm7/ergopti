// tools/test/mutation/onboarding-wizard-operations.test.js

/**
 * ==============================================================================
 * MODULE: Onboarding Wizard Operations Tests
 * DESCRIPTION:
 * The configuration writes the wizard sends on Finish: switches, sub-switches,
 * controls, checklist items, file gates and the trigger character.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import harness from './lib/onboarding-dom.cjs';

const { open, makePage, toPage, answer, finish } = harness;

/** Finishes on one page after `act`, and returns the writes. */
function writes(definition, current = {}, act = () => {}, data = {}) {
	const page = open({ pages: [definition], data: { current, ...data } });
	toPage(page);
	act(page);
	return finish(page).operations;
}

const item = (path, extra) => ({ path, value: true, default: false, label: [], ...extra });
const op = (path, value) => ({ path, value });
const yes = (page) => answer(page, true);
const no = (page) => answer(page, false);

/** Ticks the row at `index` of the first group. */
const tick = (index, checked) => (page) => {
	const group = page.el('page-checklist-body').kids[0];
	const box = group.kids[index].kids[0];
	box.checked = checked;
	box.fire('change');
};
const all =
	(...steps) =>
	(page) =>
		steps.forEach((step) => step(page));

test('No writes the category switch and nothing else', () => {
	const definition = makePage('x', {
		master: { path: 'm', default: true },
		groups: [{ items: [item('a', { recommended: true })] }]
	});
	assert.deepEqual(writes(definition, {}, all(yes, no)), [op('m', false)]);
	assert.deepEqual(writes(makePage('x', { groups: [{ items: [item('a')] }] })), []);
});

test('items are written only where they differ from what is in force', () => {
	const definition = makePage('x', {
		groups: [
			{
				items: [
					item('a', { value: 'on', default: 'off' }),
					item('b', { value: 'on', default: 'off' }),
					item('c')
				]
			}
		]
	});
	const current = { a: 'on', c: true };
	assert.deepEqual(writes(definition, current), []);
	assert.deepEqual(writes(definition, current, all(tick(0, false), tick(1, true))), [
		op('a', 'off'),
		op('b', 'on')
	]);
});

test('a member item adds to or removes from the list without losing others', () => {
	const definition = makePage('x', {
		groups: [
			{
				items: [
					item('list', { member: 'mm', value: 'mm', default: [] }),
					item('other', { member: 'q', value: 'q', default: 'z' })
				]
			}
		]
	});
	const current = { list: ['zz', 'aa'] };
	assert.deepEqual(writes(definition, current, yes), []);
	assert.deepEqual(writes(definition, current, all(yes, tick(0, true))), [
		op('list', ['aa', 'mm', 'zz'])
	]);
	assert.deepEqual(writes(definition, { list: ['zz', 'mm', 'aa'] }, tick(0, false)), [
		op('list', ['aa', 'zz'])
	]);
	assert.deepEqual(writes(definition, current, all(yes, tick(1, true))), [op('other', ['q', 'z'])]);
});

test('a file gate is on while any item below it is ticked', () => {
	const definition = makePage('x', {
		groups: [
			{
				path: 'gate',
				value: 'on',
				default: 'off',
				groups: [{ items: [item('a')] }]
			}
		]
	});
	const nested = (checked) => (page) => {
		const box = page.el('page-checklist-body').kids[0].kids[0].kids[0].kids[0];
		box.checked = checked;
		box.fire('change');
	};
	assert.deepEqual(writes(definition, {}, all(yes, nested(true))), [
		op('a', true),
		op('gate', 'on')
	]);
	assert.deepEqual(writes(definition, { gate: 'on', a: true }, nested(false)), [
		op('a', false),
		op('gate', 'off')
	]);
	assert.deepEqual(writes(definition, { gate: 'on', a: true }), []);
});

const sub = (independent) =>
	makePage('x', {
		master: { path: 'm', default: false },
		sub_switch: { path: 'sub', independent, items: ['a', 'b'] },
		groups: [{ items: [item('a'), item('b'), item('free')] }]
	});

test('a sub-switch turns off with a switch in force, or always when independent', () => {
	assert.deepEqual(writes(sub(false)), [op('m', false)]);
	assert.deepEqual(writes(sub(false), { m: true }, no), [op('m', false), op('sub', false)]);
	assert.deepEqual(writes(sub(false), { m: 'true' }, no), [op('m', false)]);
	assert.deepEqual(writes(sub(true)), [op('m', false), op('sub', false)]);
});

test('a sub-switch turns on only when one of its items is newly imported', () => {
	assert.deepEqual(writes(sub(true), {}, yes), [op('m', true)]);
	assert.deepEqual(writes(sub(false), { a: true }, yes), [op('m', true)]);
	assert.deepEqual(writes(sub(false), {}, all(yes, tick(2, true))), [
		op('m', true),
		op('free', true)
	]);
	assert.deepEqual(writes(sub(false), {}, all(yes, tick(0, true))), [
		op('m', true),
		op('sub', true),
		op('a', true)
	]);
});

const choice = (value, ...entries) => ({
	value,
	label_key: 'c',
	writes: entries.map(([path, written]) => ({ path, value: written, default: 'd' }))
});
const control = (extra) => ({
	id: 'lay',
	kind: 'choice',
	label_key: 'l',
	reason_key: 'r',
	available: true,
	choices: [choice('one', ['p', 1], ['q', 1]), choice('two', ['p', 2], ['q', 1])],
	...extra
});
const withControl = (extra) =>
	makePage('x', { master: { path: 'm', default: true }, controls: [control(extra)] });
const pick = (index) => (page) => {
	const radio = page.el('page-controls').kids[0].kids[index + 1].kids[0];
	radio.checked = true;
	radio.fire('change');
};

test('a control writes only the paths its choice changes', () => {
	assert.deepEqual(writes(withControl(), { p: 1, q: 1 }, pick(1)), [op('m', true), op('p', 2)]);
	assert.deepEqual(writes(withControl(), { p: 2, q: 1 }), [op('m', true)]);
	assert.deepEqual(writes(withControl()), [op('m', true)]);
	assert.deepEqual(writes(withControl(), {}, pick(0)), [op('m', true), op('p', 1), op('q', 1)]);
	assert.deepEqual(writes(withControl(), {}, all(pick(0), no)), [op('m', false)]);
});

test('the value in force needs every write of a choice to hold', () => {
	const checked = (current, extra) => {
		const page = open({ pages: [withControl(extra)], data: { current } });
		toPage(page);
		return page
			.el('page-controls')
			.kids[0].kids.slice(1, 3)
			.map((row) => row.kids[0].checked);
	};
	assert.deepEqual(checked({ p: 2, q: 1 }), [false, true]);
	assert.deepEqual(checked({ p: 2, q: 9 }), [false, false]);
	assert.deepEqual(checked({ p: 2, q: 1 }, { available: false }), [false, false]);
});

test('a control the host cannot hold writes nothing', () => {
	const definition = withControl({ capability: 'cap' });
	const capabilities = { gesture_registration: false, cap: true };
	const able = writes(definition, {}, pick(0), { capabilities });
	assert.deepEqual(able, [op('m', true), op('p', 1), op('q', 1)]);
	const page = open({ pages: [definition] });
	toPage(page);
	pick(0)(page);
	assert.deepEqual(finish(page).operations, [op('m', true)]);
});

test('a ticked check control is kept and written', () => {
	const choices = [choice(false, ['n', false]), choice(true, ['n', true])];
	const definition = withControl({ kind: 'check', choices });
	const check = (page) => {
		const box = page.el('page-controls').kids[0].kids[0].kids[0];
		box.checked = true;
		box.fire('change');
		assert.notEqual(page.el('page-controls').kids[0].kids[0].kids[0], box);
	};
	assert.deepEqual(writes(definition, { n: false }, check), [op('m', true), op('n', true)]);
});

const keyed = () =>
	makePage('x', {
		master: { path: 'm', default: true },
		magic_key: {
			path: 'magic',
			default: '★',
			recommended: '§',
			max_characters: 2,
			options: [
				{ value: '★', label_key: 's' },
				{ value: ';', label_key: 't' }
			]
		}
	});
const radio = (index) => (page) => {
	const target = page.el('page-magic-options').kids[index].kids[0];
	target.checked = true;
	target.fire('change');
};
const type = (value) => (page) => {
	const input = page.el('page-magic-options').kids[2].kids[2];
	input.value = value;
	input.fire('input');
};

test('the trigger is written only once edited and different from what is in force', () => {
	const on = [op('m', true)];
	assert.deepEqual(writes(keyed()), on);
	assert.deepEqual(writes(keyed(), {}, radio(1)), [...on, op('magic', ';')]);
	assert.deepEqual(writes(keyed(), {}, radio(0)), on);
	assert.deepEqual(writes(keyed(), { magic: ';' }, radio(1)), on);
	assert.deepEqual(writes(keyed(), {}, type(' z ')), [...on, op('magic', 'z')]);
	assert.deepEqual(writes(keyed(), {}, radio(2)), [...on, op('magic', '§')]);
	assert.deepEqual(writes(keyed(), {}, all(radio(1), no)), [op('m', false)]);
});

test('a second wizard forgets the first one', () => {
	const definition = keyed();
	const page = open({ pages: [definition], data: { magic_key_default: ';' } });
	toPage(page);
	radio(0)(page);
	page.window.initData({
		platform: 'linux',
		empty_config_dir: '/e/',
		capabilities: { gesture_registration: false }
	});
	toPage(page);
	const [first, , custom] = page.el('page-magic-options').kids;
	assert.equal(first.kids[0].checked, false);
	assert.equal(custom.kids[2].value, '§');
});
