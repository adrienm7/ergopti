// tools/test/mutation/onboarding-wizard-page.test.js

/**
 * ==============================================================================
 * MODULE: Onboarding Wizard Page Tests
 * DESCRIPTION:
 * One configuration page of the wizard: its texts, catalogue labels, gesture
 * registration and checklist.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import harness from './lib/onboarding-dom.cjs';
import helpers from './lib/onboarding-page.cjs';

const { snap, makePage, answer } = harness;
const { on, label, item, kids } = helpers;

test('a page draws its texts and its question', () => {
	const strings = {
		'x.title': 'Title',
		'x.desc': 'Desc',
		'x.question': 'Question',
		'x.hint': 'Hint',
		'x.note': 'Note',
		'onboarding.yes': 'Yes',
		'onboarding.no': 'No'
	};
	const definition = makePage('x', {
		master: { path: 'm', default: false },
		hint_key: 'x.hint',
		note_key: 'x.note'
	});
	const page = on(definition, { data: { strings } });
	const ids = ['title', 'desc', 'question-label', 'yes-label', 'no-label', 'hint', 'note'];
	assert.deepEqual(
		ids.map((id) => page.text('page-' + id)),
		['Title', 'Desc', 'Question', 'Yes', 'No', 'Hint', 'Note']
	);
	for (const id of ['page-question', 'page-hint', 'page-note'])
		assert.equal(page.hidden(id), false);
	for (const id of ['consent', 'hotstrings-off', 'controls', 'register', 'magic', 'checklist']) {
		assert.equal(page.hidden('page-' + id), true, id);
	}
	assert.equal(page.text('page-consent'), '');
	assert.equal(page.el('page-yes').checked, false);
	assert.equal(page.el('page-no').checked, true);
	answer(page, true);
	assert.equal(page.el('page-yes').checked, true);
	assert.equal(page.el('page-no').checked, false);
});

test('a page with no switch and nothing to import asks nothing', () => {
	const page = on(makePage('x'));
	assert.equal(page.hidden('page-question'), true);
	for (const id of ['page-hint', 'page-note']) {
		assert.equal(page.hidden(id), true);
		assert.equal(page.text(id), '');
	}
	assert.equal(on(makePage('x', { groups: [{}] })).hidden('page-question'), false);
});

test('the hotstrings-off warning needs both its key and hotstrings left off', () => {
	const master = { path: 'hs', default: false };
	const hotstrings = makePage('hotstrings', { master, hotstrings_off_key: 'x.off' });
	const page = on(hotstrings);
	assert.equal(page.text('page-hotstrings-off'), 'x.off');
	assert.equal(on(hotstrings, { data: { current: { hs: true } } }).text('page-hotstrings-off'), '');
	assert.equal(on(makePage('hotstrings', { master })).text('page-hotstrings-off'), '');
});

test('the question starts at the switch, the host state, or what is configured', () => {
	const groups = [{ items: [item('a')] }];
	const yes = (definition, current) =>
		on(makePage('x', definition), { data: { current } }).el('page-yes').checked;
	const master = { path: 'm', default: true };
	assert.equal(yes({ master, groups }, {}), true);
	assert.equal(yes({ master, groups }, { m: false, a: true }), false);
	assert.equal(yes({ master, groups }, { m: 'true' }), false);
	const state = { path: 's', default: false };
	assert.equal(yes({ state, groups }, { s: true }), true);
	assert.equal(yes({ state, groups }, { a: true }), false);
	assert.equal(yes({ groups }, {}), false);
	assert.equal(yes({ groups }, { a: true }), true);
	const locked = [{ items: [item('k', { customised_value: 'own' })] }];
	assert.equal(yes({ groups: locked }, { k: 'other' }), true);
	assert.equal(yes({ groups: locked }, {}), false);
});

test('labels resolve keys, literals, data translations and templates', () => {
	const segments = [
		{ key: 'seg.key' },
		{ text: ' lit ' },
		{ text_ref: 'ref' },
		{ text_ref: 'untranslated' },
		{ text_ref: 'unknown' },
		{ template: 'seg.tpl', args: [label('A'), [{ key: 'seg.key' }, { text: '!' }]] }
	];
	const texts = { ref: { en: 'Ref', fr: 'Réf' }, untranslated: { fr: 'x' } };
	const strings = { 'seg.key': 'Key', 'seg.tpl': '<{1}|{2}|{1}>' };
	const definition = makePage('x', { groups: [{ label: segments, items: [] }] });
	const page = on(definition, { texts, data: { strings } });
	assert.equal(
		kids(page, 'page-checklist-body')[0].attrs['aria-label'],
		'Key lit Refuntranslatedunknown<A|Key!|A>'
	);
});

/** What a checklist box shows. */
const checkbox = (checked, mixed, disabled) => ({
	tag: 'input',
	type: 'checkbox',
	checked,
	indeterminate: mixed,
	disabled
});
/** What a checklist row shows. */
const checkRow = (input, parts, header) => ({
	tag: 'label',
	class: header ? 'check-row checklist-group-header' : 'check-row',
	kids: [input, { tag: 'span', class: 'check-label', ...parts }]
});

test('the checklist draws groups, rows and counts, inactive while No', () => {
	const groups = [
		{
			label: label('Group'),
			items: [
				item('a', { recommended: true }),
				item('b', { value_label: label('does') }),
				item('c', { customised_value: 'mine', value_label: label('act') })
			],
			groups: [{ items: [item('d', { recommended: 'yes' })] }]
		},
		{ label: label('Empty') }
	];
	const strings = {
		'onboarding.checklist.summary': '{1}/{2}',
		'onboarding.checklist.inactive': 'Inactive',
		'onboarding.checklist.customised': '{1} (yours)'
	};
	const current = { c: 'mine' };
	const page = on(makePage('x', { master: { path: 'm', default: false }, groups }), {
		data: { strings, current }
	});
	const off = checkbox(false, false, true);
	assert.equal(page.hidden('page-checklist'), false);
	assert.equal(page.text('page-checklist-summary'), '0/4');
	assert.equal(page.text('page-checklist-inactive'), 'Inactive');
	assert.equal(page.hidden('page-checklist-inactive'), false);
	assert.deepEqual(kids(page, 'page-checklist-body'), [
		{
			tag: 'div',
			class: 'checklist-group depth-0',
			attrs: { role: 'group', 'aria-label': 'Group' },
			kids: [
				checkRow(off, { text: 'Group' }, true),
				checkRow(off, { text: 'a' }),
				checkRow(off, {
					kids: [
						{ tag: 'kbd', class: 'item-trigger', text: 'b' },
						{ tag: 'b', class: 'value-separator', text: ' → ' },
						{ tag: 'samp', class: 'item-action', text: 'does' }
					]
				}),
				checkRow(off, { text: 'c (yours)' }),
				{ tag: 'div', class: 'checklist-group depth-1', kids: [checkRow(off, { text: 'd' })] }
			]
		},
		{
			tag: 'div',
			class: 'checklist-group depth-0',
			attrs: { role: 'group', 'aria-label': 'Empty' },
			kids: [checkRow(off, { text: 'Empty' }, true)]
		}
	]);
	answer(page, true);
	assert.equal(page.text('page-checklist-summary'), '0/4');
	const first = page.el('page-checklist-body').kids[0].kids[1].kids[0];
	first.checked = true;
	first.fire('change');
	assert.equal(page.text('page-checklist-summary'), '1/4');
	assert.equal(page.hidden('page-checklist-inactive'), true);
	const [group, empty] = page.el('page-checklist-body').kids;
	const boxOf = (node) => snap(node.kids[0]);
	assert.deepEqual(boxOf(group.kids[0]), checkbox(false, true, false));
	assert.deepEqual(boxOf(group.kids[1]), checkbox(true, false, false));
	assert.deepEqual(boxOf(group.kids[2]), checkbox(false, false, false));
	assert.deepEqual(boxOf(group.kids[3]), checkbox(false, false, true));
	assert.deepEqual(boxOf(group.kids[4].kids[0]), checkbox(false, false, false));
	assert.deepEqual(boxOf(empty.kids[0]), checkbox(false, false, false));
});

test('a header ticks and clears everything below it except locked keys', () => {
	const groups = [
		{
			label: label('G'),
			items: [item('a'), item('k', { customised_value: 'mine' })],
			groups: [{ items: [item('d')] }]
		},
		{ label: label('H'), items: [item('e')] }
	];
	const page = on(makePage('x', { groups }), { data: { current: { k: 'mine' } } });
	const body = () => page.el('page-checklist-body').kids;
	const boxes = () => {
		const [g, h] = body();
		return [g.kids[0], g.kids[1], g.kids[2], g.kids[3].kids[0], h.kids[0], h.kids[1]].map(
			(row) => row.kids[0]
		);
	};
	const state = () =>
		boxes()
			.map((b) => (b.indeterminate ? '-' : b.checked ? 'x' : ' '))
			.join('');
	const tick = (index, checked) => {
		const target = boxes()[index];
		target.checked = checked;
		target.fire('change');
	};
	assert.equal(page.text('page-checklist-summary'), 'onboarding.checklist.summary');
	tick(0, true);
	assert.equal(state(), '-x x  ');
	tick(0, false);
	assert.equal(state(), '      ');
	tick(1, true);
	assert.equal(state(), '-x    ');
	tick(3, true);
	assert.equal(state(), '-x x  ');
	tick(5, true);
	assert.equal(state(), '-x xxx');
	assert.equal(page.el('page-checklist-body').own, '');
});

test('the recommendation applies on the first Yes only, never over a selection', () => {
	const groups = [
		{ items: [item('a', { recommended: true }), item('b'), item('c', { recommended: 'yes' })] }
	];
	const page = on(makePage('x', { groups }));
	const rows = () => page.el('page-checklist-body').kids[0].kids.map((row) => row.kids[0]);
	const checked = () => rows().map((b) => b.checked);
	answer(page, true);
	assert.deepEqual(checked(), [true, false, false]);
	rows()[0].checked = false;
	rows()[0].fire('change');
	answer(page, false);
	answer(page, true);
	assert.deepEqual(checked(), [false, false, false]);
	const kept = on(makePage('x', { groups }), { data: { current: { b: true } } });
	answer(kept, true);
	assert.deepEqual(
		kept.el('page-checklist-body').kids[0].kids.map((row) => row.kids[0].checked),
		[false, true, false]
	);
});

const register = (id, capability) => {
	const page = on(makePage(id, { master: { path: 'm', default: false } }), {
		data: { capabilities: { gesture_registration: capability } }
	});
	return page;
};

test('gesture registration shows on the gestures page of a capable host, on Yes', () => {
	const page = register('gestures', true);
	assert.equal(page.hidden('page-register'), true);
	assert.equal(page.text('register-section'), '');
	answer(page, true);
	assert.equal(page.hidden('page-register'), false);
	const ids = ['section', 'auto', 'auto-hint', 'manual', 'manual-hint'];
	assert.deepEqual(
		ids.map((id) => page.text('register-' + id)),
		['section', 'auto', 'auto_hint', 'manual', 'manual_hint'].map(
			(key, i) => 'onboarding.gestures.register_' + (i === 0 ? 'section' : key)
		)
	);
	for (const [id, capability] of [
		['other', true],
		['gestures', false]
	]) {
		const hidden = register(id, capability);
		answer(hidden, true);
		assert.equal(hidden.hidden('page-register'), true);
	}
});

test("only a locked key is greyed, and it is named as set only when it is the user's", () => {
	const groups = [
		{ items: [item('plain'), item('key', { value: 'rec', customised_value: 'mine' })] }
	];
	const current = { plain: true, key: 'rec' };
	const strings = { 'onboarding.checklist.customised': '{1} (yours)' };
	const page = on(makePage('x', { groups }), { data: { current, strings } });
	const rows = page.el('page-checklist-body').kids[0].kids;
	assert.deepEqual(
		rows.map((row) => [row.textContent, row.kids[0].checked, row.kids[0].disabled]),
		[
			['plain', true, false],
			['key', true, true]
		]
	);
});

test('No counts nothing ticked, whatever is configured', () => {
	const groups = [{ items: [item('a')] }];
	const strings = { 'onboarding.checklist.summary': '{1}/{2}' };
	const definition = makePage('x', { master: { path: 'm', default: false }, groups });
	const page = on(definition, { data: { strings, current: { a: true } } });
	assert.equal(page.text('page-checklist-summary'), '0/1');
	answer(page, true);
	assert.equal(page.text('page-checklist-summary'), '1/1');
});

test('a page with nothing to import writes no summary', () => {
	const page = on(makePage('x'));
	assert.equal(page.text('page-checklist-summary'), '');
	assert.equal(page.hidden('page-checklist-inactive'), true);
});
