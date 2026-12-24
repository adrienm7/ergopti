// tools/test/mutation/onboarding-wizard-page.test.js

/**
 * ==============================================================================
 * MODULE: Onboarding Wizard Page Tests
 * DESCRIPTION:
 * One configuration page of the wizard: its texts, catalogue labels, persistent
 * controls, gesture registration, trigger-character choice and checklist.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import harness from './lib/onboarding-dom.cjs';

const { snap, open, makePage, toPage, answer } = harness;

/** Opens the wizard on one page's step. */
function on(definition, options = {}) {
	const page = open({ ...options, pages: [definition] });
	toPage(page);
	return page;
}

const label = (text) => [{ text }];
const item = (path, extra) => ({
	path,
	value: true,
	default: false,
	label: label(path),
	...extra
});
const kids = (page, id) => snap(page.el(id)).kids || [];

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
	const box = (checked, mixed, disabled) => ({
		tag: 'input',
		type: 'checkbox',
		checked,
		indeterminate: mixed,
		disabled
	});
	const row = (input, parts, header) => ({
		tag: 'label',
		class: header ? 'check-row checklist-group-header' : 'check-row',
		kids: [input, { tag: 'span', class: 'check-label', ...parts }]
	});
	const off = box(false, false, true);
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
				row(off, { text: 'Group' }, true),
				row(off, { text: 'a' }),
				row(off, {
					kids: [
						{ tag: 'kbd', class: 'item-trigger', text: 'b' },
						{ tag: 'b', class: 'value-separator', text: ' → ' },
						{ tag: 'samp', class: 'item-action', text: 'does' }
					]
				}),
				row(off, { text: 'c (yours)' }),
				{ tag: 'div', class: 'checklist-group depth-1', kids: [row(off, { text: 'd' })] }
			]
		},
		{
			tag: 'div',
			class: 'checklist-group depth-0',
			attrs: { role: 'group', 'aria-label': 'Empty' },
			kids: [row(off, { text: 'Empty' }, true)]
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
	assert.deepEqual(boxOf(group.kids[0]), box(false, true, false));
	assert.deepEqual(boxOf(group.kids[1]), box(true, false, false));
	assert.deepEqual(boxOf(group.kids[2]), box(false, false, false));
	assert.deepEqual(boxOf(group.kids[3]), box(false, false, true));
	assert.deepEqual(boxOf(group.kids[4].kids[0]), box(false, false, false));
	assert.deepEqual(boxOf(empty.kids[0]), box(false, false, false));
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

const CHOICES = [
	{
		value: 'none',
		label_key: 'c.none',
		writes: [{ path: 'layout', value: 'none', default: 'none' }]
	},
	{ value: 2, label_key: 'c.two', writes: [{ path: 'layout', value: 2, default: 'none' }] }
];
const control = (id, kind, extra) => ({
	id,
	kind,
	label_key: id + '.label',
	reason_key: id + '.reason',
	available: true,
	choices: CHOICES,
	...extra
});
const controls = (list, options = {}, master = true) =>
	on(makePage('x', { master: { path: 'm', default: master }, controls: list }), options);
const groupsOf = (page) => kids(page, 'page-controls');

test('a choice control is a fieldset of radios holding the value in force', () => {
	const page = controls([control('lay', 'choice')], { data: { current: { layout: 2 } } });
	const radio = (value, checked, text) => ({
		tag: 'label',
		class: 'radio-card',
		kids: [
			{
				tag: 'input',
				type: 'radio',
				name: 'control-lay',
				value,
				checked,
				disabled: false
			},
			{ tag: 'span', class: 'radio-label', text }
		]
	});
	assert.equal(page.hidden('page-controls'), false);
	assert.deepEqual(groupsOf(page), [
		{
			tag: 'fieldset',
			class: 'control-group',
			data: { control: 'lay' },
			kids: [
				{ tag: 'legend', class: 'question-label', text: 'lay.label' },
				radio('none', false, 'c.none'),
				radio('2', true, 'c.two')
			]
		}
	]);
	const radios = () =>
		page
			.el('page-controls')
			.kids[0].kids.slice(1)
			.map((row) => row.kids[0]);
	const before = radios();
	before[0].fire('change');
	assert.equal(radios()[0], before[0], 'an unchecked radio redraws nothing');
	before[0].checked = true;
	before[0].fire('change');
	assert.deepEqual(
		radios().map((r) => r.checked),
		[true, false]
	);
	assert.notEqual(radios()[0], before[0]);
	assert.equal(page.el('page-controls').kids.length, 1);
});

test('a check control is a labelled box ticked only by true', () => {
	const choices = [
		{ value: false, writes: [{ path: 'n', value: false, default: false }] },
		{ value: true, writes: [{ path: 'n', value: true, default: false }] }
	];
	const list = [control('num', 'check', { choices })];
	const page = controls(list);
	const box = () => page.el('page-controls').kids[0].kids[0].kids[0];
	assert.deepEqual(groupsOf(page)[0], {
		tag: 'div',
		class: 'control-group',
		data: { control: 'num' },
		kids: [
			{
				tag: 'label',
				class: 'check-row',
				kids: [
					{ tag: 'input', type: 'checkbox', checked: false, indeterminate: false, disabled: false },
					{ tag: 'span', class: 'check-label', text: 'num.label' }
				]
			}
		]
	});
	box().checked = true;
	box().fire('change');
	assert.equal(box().checked, true);
	const off = controls(list, { data: { current: { n: true } } }, false);
	const disabled = off.el('page-controls').kids[0].kids[0].kids[0];
	assert.equal(disabled.checked, true);
	assert.equal(disabled.disabled, true);
});

test('a language control follows the wizard locale and shows its example', () => {
	const choices = ['en', 'fr'].map((value) => ({
		value,
		name: value.toUpperCase(),
		example: { typed: value + '-typed', shown: value + '-shown' },
		writes: [{ path: 'typo', value, default: 'en' }]
	}));
	const list = [
		control('typo', 'language', { choices, example_labels: { typed_key: 't', shown_key: 's' } })
	];
	const page = controls(list, { data: { locale: 'fr' } });
	const select = page.el('page-controls').kids[0].kids[1];
	assert.equal(page.el('page-controls').kids[0].tag, 'div');
	assert.equal(page.el('page-controls').kids[0].kids[0].textContent, 'typo.label');
	assert.equal(select.value, 'fr');
	assert.equal(select.disabled, false);
	assert.equal(kids(page, 'page-example')[1].kids[0].text, 'fr-typed');
});

test('an unavailable control is greyed and says why', () => {
	const cases = [
		[{ available: false }, undefined, 'lay.reason'],
		[{ capability: 'cap' }, undefined, 'lay.reason'],
		[{ capability: 'cap' }, false, 'lay.reason'],
		[{ capability: 'cap' }, '', 'lay.reason'],
		[{ capability: 'cap' }, 'host.why', 'host.why'],
		[{ capability: 'cap' }, true, null],
		[{ available: false, capability: 'cap' }, true, 'lay.reason']
	];
	for (const [extra, held, reason] of cases) {
		const capabilities = { gesture_registration: false, cap: held };
		const page = controls([control('lay', 'choice', extra)], { data: { capabilities } });
		const [group] = page.el('page-controls').kids;
		const radios = group.kids.filter((kid) => kid.className === 'radio-card');
		assert.deepEqual(
			radios.map((row) => row.kids[0].disabled),
			[reason !== null, reason !== null],
			String(held)
		);
		const hints = group.kids.filter((kid) => kid.tag === 'p').map(snap);
		assert.deepEqual(hints, reason ? [{ tag: 'p', class: 'hint', text: reason }] : []);
	}
});

test('a page without controls hides and empties their box', () => {
	const page = open({
		pages: [
			makePage('x', { master: { path: 'm', default: true }, controls: [control('lay', 'choice')] }),
			makePage('y')
		]
	});
	toPage(page, 1);
	assert.equal(page.hidden('page-controls'), true);
	assert.deepEqual(groupsOf(page), []);
});

const magic = (extra) => ({
	path: 'magic',
	default: '★',
	recommended: '§',
	label_key: 'k.label',
	hint_key: 'k.hint',
	custom_label_key: 'k.custom',
	max_characters: 2,
	options: [
		{ value: '★', label_key: 'k.star' },
		{ value: ';', label_key: 'k.semi' }
	],
	...extra
});
const keyed = (options = {}) =>
	on(makePage('x', { master: { path: 'm', default: true }, magic_key: magic() }), options);

/** The radios, custom field and checked value of the trigger choice. */
function choice(page) {
	const rows = page.el('page-magic-options').kids;
	const radios = rows.map((row) => row.kids[0]);
	const input = rows[rows.length - 1].kids[2];
	return {
		radios,
		input,
		checked: radios.filter((radio) => radio.checked).map((radio) => radio.value),
		pick(index) {
			radios[index].checked = true;
			radios[index].fire('change');
		},
		type(value) {
			input.value = value;
			input.fire('input');
		}
	};
}

test('the trigger choice draws its rows with the default preset chosen', () => {
	const page = keyed({ data: { magic_key_default: ';' } });
	const row = (value, text, checked, rest = []) => ({
		tag: 'label',
		class: 'radio-card',
		kids: [
			{ tag: 'input', type: 'radio', name: 'magic', value, checked },
			{ tag: 'span', class: 'radio-label', text },
			...rest
		]
	});
	const custom = row('__custom__', 'k.custom', false, [
		{
			tag: 'input',
			class: 'magic-input',
			type: 'text',
			maxLength: 4,
			value: '',
			attrs: { 'aria-labelledby': 'magic-custom-label' },
			disabled: true
		}
	]);
	custom.kids[1].id = 'magic-custom-label';
	assert.equal(page.hidden('page-magic'), false);
	assert.equal(page.text('page-magic-label'), 'k.label');
	assert.equal(page.text('page-magic-hint'), 'k.hint');
	assert.deepEqual(kids(page, 'page-magic-options'), [
		row('★', 'k.star', false),
		row(';', 'k.semi', true),
		custom
	]);
});

test('without a host default the recommendation is chosen, as custom when no preset', () => {
	const view = choice(keyed({ data: { magic_key_default: 5 } }));
	assert.deepEqual(view.checked, ['__custom__']);
	assert.equal(view.input.value, '§');
	assert.equal(view.input.disabled, false);
});

test('a configured trigger is shown, preset or not', () => {
	assert.deepEqual(choice(keyed({ data: { current: { magic: '★' } } })).checked, ['★']);
	const view = choice(keyed({ data: { current: { magic: 'z' } } }));
	assert.deepEqual(view.checked, ['__custom__']);
	assert.equal(view.input.value, 'z');
});

test('No hides the trigger choice', () => {
	const page = on(makePage('x', { master: { path: 'm', default: false }, magic_key: magic() }));
	assert.equal(page.hidden('page-magic'), true);
	assert.deepEqual(kids(page, 'page-magic-options'), []);
});

test('choosing custom starts from the current key and keeps what was typed', () => {
	const page = keyed({ data: { magic_key_default: ';' } });
	let view = choice(page);
	view.radios[0].fire('change');
	assert.deepEqual(choice(page).checked, [';']);
	view.pick(0);
	view = choice(page);
	assert.deepEqual(view.checked, ['★']);
	assert.equal(view.input.value, '');
	view.pick(2);
	view = choice(page);
	assert.deepEqual(view.checked, ['__custom__']);
	assert.equal(view.input.value, '★');
	view.type('ab');
	view.pick(1);
	view = choice(page);
	assert.deepEqual(view.checked, [';']);
	assert.equal(view.input.value, 'ab');
	assert.equal(view.input.disabled, true);
	view.pick(2);
	assert.equal(choice(page).input.value, 'ab');
});

test('a custom text equal to a preset stays custom and keeps its spaces', () => {
	const page = keyed({ data: { magic_key_default: ';' } });
	choice(page).pick(2);
	choice(page).type(' ; ');
	page.window.applyStrings({});
	assert.deepEqual(choice(page).checked, ['__custom__']);
	assert.equal(choice(page).input.value, ' ; ');
});

test('a custom key that cannot be used is refused in words until edited', () => {
	const strings = { 'onboarding.magic_key.invalid': 'Up to {1}' };
	const page = keyed({ data: { magic_key_default: ';', strings } });
	const error = page.el('page-magic-error');
	const refused = ['', '   ', 'abc', '\u0001', 'a\u001f', 'a\u007f', 'a\u009f', '\ud800', '\udfff'];
	choice(page).pick(2);
	for (const value of refused) {
		const view = choice(page);
		const focus = view.input.focused;
		view.type(value);
		page.next();
		const code = JSON.stringify(value);
		assert.equal(page.el('step-bar').attrs['aria-valuenow'], '3', code);
		assert.equal(error.textContent, 'Up to 2', code);
		assert.equal(error.className, 'field-error', code);
		assert.equal(view.input.className, 'magic-input invalid', code);
		assert.equal(view.input.attrs['aria-invalid'], 'true');
		assert.equal(view.input.attrs['aria-describedby'], 'page-magic-error');
		assert.equal(view.input.focused, focus + 1);
	}
	const view = choice(page);
	view.type('ok');
	assert.equal(error.textContent, '');
	assert.equal(error.className, 'field-error hidden');
	assert.equal(view.input.className, 'magic-input');
	assert.deepEqual(view.input.attrs, { 'aria-labelledby': 'magic-custom-label' });
});

test('printable scalars up to the limit are accepted', () => {
	const accepted = ['a', 'ab', 'a b', '~', 'a~', 'a\u00a0', '\u00e9', '\ud7ff', '\ue000', '😀😀'];
	for (const value of accepted) {
		const definition = makePage('x', {
			master: { path: 'm', default: true },
			magic_key: magic({ max_characters: 3, options: [] })
		});
		const page = on(definition);
		choice(page).type(value);
		page.next();
		assert.equal(page.el('step-bar').attrs['aria-valuenow'], '4', JSON.stringify(value));
	}
});

test('a page left alone or answered No is never blocked', () => {
	const kept = keyed({ data: { current: { magic: '' } } });
	kept.next();
	assert.equal(kept.el('step-bar').attrs['aria-valuenow'], '4');
	const refused = keyed({ data: { current: { magic: '' } } });
	choice(refused).type('');
	refused.next();
	assert.equal(refused.el('step-bar').attrs['aria-valuenow'], '3');
	answer(refused, false);
	refused.next();
	assert.equal(refused.el('step-bar').attrs['aria-valuenow'], '4');
	const proposed = on(
		makePage('x', { master: { path: 'm', default: true }, magic_key: magic({ recommended: '' }) })
	);
	proposed.next();
	assert.equal(proposed.el('step-bar').attrs['aria-valuenow'], '3');
	proposed.el('page-magic-options').textContent = '';
	proposed.next();
	assert.equal(proposed.el('step-bar').attrs['aria-valuenow'], '3');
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

test('redrawn containers hold their rows and no stray text', () => {
	const definition = makePage('x', {
		master: { path: 'm', default: true },
		controls: [control('lay', 'choice')],
		magic_key: magic(),
		groups: [{ items: [item('a')] }]
	});
	const page = on(definition);
	const ids = ['step-bar', 'page-controls', 'page-magic-options', 'page-checklist-body'];
	for (const id of ids) assert.equal(page.el(id).own, '', id);
	page.back();
	page.back();
	assert.equal(page.el('lang-list').own, '');
});
