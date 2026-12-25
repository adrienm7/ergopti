// tools/test/mutation/onboarding-control-example.test.js

/**
 * ==============================================================================
 * MODULE: Onboarding Control Example Behaviour Tests
 * DESCRIPTION:
 * The example under a page's question: when a control counts as configured, how
 * a language control follows the wizard, its list, and what is drawn.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { El, load, snap, plain } from './lib/onboarding-dom.cjs';

const example = (typed, shown) => ({ typed, shown });
const CONTROL = {
	id: 'lang',
	kind: 'language',
	example_labels: { typed_key: 'typed', shown_key: 'shown' },
	choices: [
		{
			value: 'en',
			name: 'English',
			example: example('a :', 'a:'),
			writes: [{ path: 'typo.lang' }, { path: 'typo.more' }]
		},
		{ value: 'fr', name: 'Français', example: example('b:', 'b :'), writes: [{ path: 'x' }] }
	]
};
const t = (key) => key.toUpperCase();
const drawn = (lang, typed, shown) => [
	{ tag: 'dt', text: 'TYPED' },
	{ tag: 'dd', kids: [{ tag: 'bdi', attrs: { lang }, text: typed }] },
	{ tag: 'dt', text: 'SHOWN' },
	{ tag: 'dd', kids: [{ tag: 'bdi', attrs: { lang }, text: shown }] }
];

/** The module in a fresh page. */
function fresh() {
	const page = load();
	page.example = page.context.OnboardingControlExample;
	page.box = () => snap(page.el('page-example')).kids || [];
	return page;
}

test('a control is configured by its master being on or any path of its first choice', () => {
	const { example: module } = fresh();
	const master = { master: { path: 'm' } };
	assert.equal(module.configured(master, CONTROL, { m: true }), true);
	assert.equal(module.configured(master, CONTROL, { m: 'true' }), false);
	assert.equal(module.configured(master, CONTROL, { m: false }), false);
	assert.equal(module.configured({}, CONTROL, { m: true }), false);
	assert.equal(module.configured({}, CONTROL, { 'typo.more': 'en' }), true);
	assert.equal(module.configured(master, CONTROL, { 'typo.lang': 'fr' }), true);
	assert.equal(module.configured({}, CONTROL, { x: 1 }), false);
});

test('a language control follows the wizard until the user chooses', () => {
	const { example: module } = fresh();
	const state = { controls: { lang: null } };
	const other = { id: 'other', kind: 'choice', choices: CONTROL.choices };
	const page = { controls: [other, CONTROL] };
	module.followLocale(page, state, 'fr', {});
	assert.deepEqual(plain(state), { controls: { lang: 'fr' }, followed: { lang: 'fr' } });
	module.followLocale(page, state, 'de', {});
	assert.deepEqual(plain(state), { controls: { lang: 'de' }, followed: { lang: 'de' } });
	state.controls.lang = 'en';
	module.followLocale(page, state, 'es', {});
	assert.deepEqual(plain(state), { controls: { lang: 'en' }, followed: { lang: 'de' } });
});

test('a configured language control keeps the value in force', () => {
	const { example: module } = fresh();
	const state = { controls: { lang: 'en' } };
	module.followLocale({ controls: [CONTROL] }, state, 'fr', { 'typo.lang': 'en' });
	assert.deepEqual(plain(state), { controls: { lang: 'en' } });
	module.followLocale({}, state, 'fr', {});
	assert.deepEqual(plain(state), { controls: { lang: 'en' } });
});

test('each language control remembers what it followed', () => {
	const { example: module } = fresh();
	const state = { controls: {} };
	const second = { ...CONTROL, id: 'second' };
	module.followLocale({ controls: [CONTROL, second] }, state, 'fr', {});
	assert.deepEqual(plain(state.followed), { lang: 'fr', second: 'fr' });
});

test('the box shows the chosen value of each control that has an example', () => {
	const page = fresh();
	const box = page.el('page-example');
	const plainControl = { id: 'plain', choices: [] };
	const second = { ...CONTROL, id: 'second' };
	const shown = { controls: [plainControl, CONTROL, second] };
	box.textContent = 'stale';
	page.example.draw(t, shown, { controls: { lang: 'fr', second: 'en' } });
	assert.deepEqual(snap(box).kids, [...drawn('fr', 'b:', 'b :'), ...drawn('en', 'a :', 'a:')]);
	assert.equal(box.own, '');
	assert.equal(page.hidden('page-example'), false);
});

test('a value outside the choices leaves the box empty and hidden', () => {
	const page = fresh();
	page.example.draw(t, { controls: [CONTROL] }, { controls: { lang: 'fr' } });
	page.example.draw(t, { controls: [CONTROL] }, { controls: { lang: 'xx' } });
	assert.deepEqual(page.box(), []);
	assert.equal(page.hidden('page-example'), true);
	page.example.draw(t, {}, { controls: {} });
	assert.equal(page.hidden('page-example'), true);
});

test('the list offers the languages and redraws the example on a change', () => {
	const page = fresh();
	const group = new El('div');
	const state = { controls: { lang: 'fr' } };
	const shown = { controls: [CONTROL] };
	page.example.addList(group, 'Language', CONTROL, state, false);
	assert.deepEqual(snap(group), {
		tag: 'div',
		class: 'language-list',
		kids: [
			{
				tag: 'label',
				class: 'question-label',
				htmlFor: 'control-lang',
				text: 'Language'
			},
			{
				tag: 'select',
				id: 'control-lang',
				value: 'fr',
				disabled: false,
				kids: [
					{ tag: 'option', value: 'en', text: 'English' },
					{ tag: 'option', value: 'fr', text: 'Français' }
				]
			}
		]
	});
	page.example.draw(t, shown, state);
	const list = group.kids[1];
	list.value = 'en';
	list.fire('change');
	assert.equal(state.controls.lang, 'en');
	assert.deepEqual(page.box(), drawn('en', 'a :', 'a:'));
});

test('a list can be disabled', () => {
	const page = fresh();
	const group = new El('div');
	page.example.addList(group, 'Language', CONTROL, { controls: { lang: 'en' } }, true);
	assert.equal(group.kids[1].disabled, true);
});
