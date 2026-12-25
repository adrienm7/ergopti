// tools/test/mutation/onboarding-wizard-page.controls.test.js

/**
 * ==============================================================================
 * MODULE: Onboarding Wizard Page Control Tests
 * DESCRIPTION:
 * A configuration page's persistent controls and trigger-character choice.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import harness from './lib/onboarding-dom.cjs';
import helpers from './lib/onboarding-page.cjs';

const { snap, open, makePage, toPage, answer } = harness;
const { on, item, kids } = helpers;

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
