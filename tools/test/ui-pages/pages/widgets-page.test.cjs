// tools/test/ui-pages/pages/widgets-page.test.cjs

/**
 * ==============================================================================
 * MODULE: Desktop Widgets Page Behavior
 * DESCRIPTION:
 * What the page of the desktop widgets (common/ui/widgets/) makes of the state the
 * shared engine writes, and every message it posts: its real index.html and script in
 * one vm context, with a recording host. The state is the engine's own, from the
 * vectors every system's suite replays.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { STATE, dispatch, loadPage, openPage, plain } = require('../support/widgets-page.cjs');

const WIDGET = STATE.widgets[0];
const GOAL = { kind: 'goal', metric: 'time', goal: 90, goals: [30, 60, 90] };

test('the page says it is ready, and closes even before the host answers', () => {
	const page = loadPage();
	assert.deepEqual(page.take(), ['ready']);
	dispatch(page.byId('close'), 'click');
	assert.deepEqual(page.take(), [{ action: 'cancel', session: '' }]);
	page.receive();
	dispatch(page.document, 'keydown', { key: 'Escape', isComposing: true });
	dispatch(page.document, 'keydown', { key: 'a' });
	assert.deepEqual(page.take(), []);
	dispatch(page.document, 'keydown', { key: 'Escape' });
	assert.deepEqual(page.take(), [{ action: 'cancel', session: STATE.session }]);
});

test('the gallery offers every kind, drawn by the engine, and adds the one pressed', () => {
	const page = openPage();
	assert.equal(page.cards('gallery').length, STATE.kinds.length);
	STATE.kinds.forEach((kind, i) => {
		const drawn = page.painted.get(page.cards('gallery')[i].children[0]);
		assert.deepEqual(plain(drawn), {
			drawing: kind.drawing,
			colors: kind.light,
			opacity: kind.ground.light
		});
		dispatch(page.buttons('gallery', i)[0], 'click');
	});
	assert.deepEqual(
		page.take(),
		STATE.kinds.map(({ id }) => ({ session: STATE.session, action: 'add', field: id }))
	);
});

test('only the widget of the typed words says that it shows them', () => {
	const page = openPage();
	const said = STATE.kinds.filter((_, i) =>
		page.cards('gallery')[i].textContent.includes('widgets.private_note')
	);
	assert.deepEqual(
		said.map(({ id }) => id),
		['words']
	);
});

test('each setting shows what is chosen and sends what is picked', () => {
	const page = openPage();
	const kind = STATE.kinds.find(({ id }) => id === WIDGET.kind);
	const settings = page.settings();
	for (const [label, field] of [
		['widgets.field_days', 'days'],
		['hs_config.label_color', 'hue'],
		['widgets.field_size', 'size'],
		['widgets.field_scale', 'scale'],
		['widgets.field_opacity', 'opacity']
	]) {
		assert.equal(settings[label].value, String(WIDGET[field]), field);
		const other = settings[label].children.find(({ value }) => value !== String(WIDGET[field]));
		settings[label].value = other.value;
		dispatch(settings[label], 'change');
		assert.deepEqual(page.take(), [
			{ session: STATE.session, action: 'set', id: WIDGET.id, field, value: other.value }
		]);
	}
	assert.equal(settings['widgets.field_size'].children.length, kind.sizes.length);
	assert.ok(!('widgets.field_goal' in settings), 'a speed has no goal to choose');
});

test('a goal of time is told in minutes and hours, a share in percent, a count as a number', () => {
	const goals = { widgets: [{ ...WIDGET, ...GOAL }] };
	const page = openPage(goals);
	const offers = () => page.offers(page.settings()['widgets.field_goal']);
	assert.deepEqual(offers(), ['30 min', '1 h', '1 h 30']);
	page.receive({ widgets: [{ ...WIDGET, ...GOAL, metric: 'clean', goal: 95, goals: [90, 95] }] });
	assert.deepEqual(offers(), ['90 %', '95 %']);
	page.receive({
		widgets: [{ ...WIDGET, ...GOAL, metric: 'words', goal: 1000, goals: [500, 1000] }]
	});
	assert.deepEqual(offers(), ['500', '1,000']);
});

test('a widget is moved, put above the windows and removed without the mouse', () => {
	const page = openPage();
	for (const button of page.buttons('mine')) dispatch(button, 'click');
	const above = page
		.cards('mine')[0]
		.querySelectorAll('input')
		.find(({ type }) => type === 'checkbox');
	above.checked = !WIDGET.above;
	dispatch(above, 'change');
	const { session } = STATE;
	const { id } = WIDGET;
	assert.deepEqual(page.take(), [
		...['left', 'up', 'down', 'right'].map((field) => ({ session, action: 'move', id, field })),
		{ session, action: 'remove', id },
		{ session, action: 'set', id, field: 'above', value: WIDGET.above ? '0' : '1' }
	]);
});

test('the three switches of all the widgets show the state and send the change', () => {
	const page = openPage({ hidden: true, locked: false, discreet: true });
	assert.deepEqual(
		['hidden', 'locked', 'discreet'].map((id) => page.byId(id).checked),
		[true, false, true]
	);
	page.byId('hidden').checked = false;
	page.byId('locked').checked = true;
	for (const id of ['hidden', 'locked']) dispatch(page.byId(id), 'change');
	assert.deepEqual(page.take(), [
		{ session: STATE.session, action: 'all', field: 'hidden', value: '0' },
		{ session: STATE.session, action: 'all', field: 'locked', value: '1' }
	]);
});

test('a new state keeps the cards, so an open menu stays open', () => {
	const page = openPage();
	const card = page.cards('mine')[0];
	const option = page.settings()['hs_config.label_color'].children[0];
	page.receive({ widgets: [{ ...WIDGET, hue: 'pink' }] });
	assert.equal(page.cards('mine')[0], card);
	assert.equal(page.settings()['hs_config.label_color'].children[0], option);
	assert.equal(page.settings()['hs_config.label_color'].value, 'pink');
	assert.deepEqual(page.take(), []);
});

test('the focus of a widget removed goes to the next one, then to the closing button', () => {
	const second = { ...WIDGET, id: WIDGET.id + 1 };
	const page = openPage({ widgets: [WIDGET, second] });
	page.buttons('mine', 0).at(-1).focus();
	page.receive({ widgets: [second], notice: 'removed' });
	assert.equal(page.document.activeElement, page.buttons('mine', 0).at(-1));
	assert.equal(page.byId('status').textContent, 'widgets.removed');
	page.receive({ widgets: [] });
	assert.equal(page.document.activeElement, page.byId('close'));
	assert.deepEqual(page.shown('none', 'switches'), ['none']);
});

test('statistics that are off, being read or unreadable are said, never a zero', () => {
	const page = openPage();
	assert.deepEqual(page.shown('state', 'full', 'none'), []);
	for (const state of ['off', 'loading', 'unreadable']) {
		page.receive({ state });
		assert.equal(page.byId('state').textContent, `widgets.state.${state}`);
		assert.deepEqual(page.shown('state'), ['state']);
	}
});

test('the gallery stands by theme, each under its title', () => {
	const themes = [...new Set(STATE.kinds.map(({ theme }) => theme))];
	const groups = openPage().byId('gallery').children;
	assert.ok(themes.length > 1);
	assert.deepEqual(
		groups.map((group) => [
			group.querySelector('h3').textContent,
			group.querySelectorAll('.card').length
		]),
		themes.map((theme) => [
			`widgets.theme.${theme}`,
			STATE.kinds.filter((kind) => kind.theme === theme).length
		])
	);
});

test('a widget without figures never asks for the statistics', () => {
	const kindOf = (needs) => STATE.kinds.find((kind) => kind.needs_statistics === needs).id;
	const free = { ...WIDGET, kind: kindOf(false) };
	const page = openPage({ state: 'off', widgets: [free] });
	assert.deepEqual(page.shown('state'), [], 'the desktop misses nothing');
	const above = () => page.byId('enable').parentNode.tag === 'header';
	assert.ok(!above(), 'they are offered in the gallery, where some widgets show them');
	page.receive({ state: 'off', widgets: [free, { ...WIDGET, id: 9, kind: kindOf(true) }] });
	assert.deepEqual(page.shown('state'), ['state']);
	assert.ok(above(), 'a widget waits for them');
});

test('a full desktop says so and adds no more', () => {
	const page = openPage({ is_full: true });
	assert.equal(page.byId('full').textContent, `most: ${STATE.widgets.length}`);
	assert.deepEqual(page.shown('full'), ['full']);
	assert.ok(page.buttons('gallery').every(({ disabled }) => disabled));
	page.receive({ is_full: false });
	assert.ok(page.buttons('gallery').every(({ disabled }) => !disabled));
});

test('the previews follow the appearance; more contrast comes before the scheme', () => {
	const page = openPage();
	const colors = () => plain(page.painted.get(page.cards('mine')[0].children[0]).colors);
	assert.deepEqual(colors(), WIDGET.light);
	page.looks.dark.matches = true;
	page.looks.dark.change();
	assert.deepEqual(colors(), WIDGET.dark);
	page.looks.contrast.matches = true;
	page.looks.contrast.change();
	assert.deepEqual(colors(), WIDGET.contrast);
});

test('another language writes the cards again; the state of another window is ignored', () => {
	const page = openPage();
	const card = page.cards('mine')[0];
	dispatch(page.document, 'i18n:applied');
	assert.notEqual(page.cards('mine')[0], card);
	assert.equal(page.cards('gallery').length, STATE.kinds.length);
	page.receive({ session: 'another', widgets: [] });
	assert.equal(page.cards('mine').length, STATE.widgets.length);
});

test('a preview pressed twice adds its widget, unless the desktop is full', () => {
	const page = openPage();
	const [preview] = page.cards('gallery')[0].children;
	const press = (target) => dispatch(page.document, 'dblclick', { target });
	press(preview);
	assert.deepEqual(page.take(), [
		{ session: STATE.session, action: 'add', field: STATE.kinds[0].id }
	]);
	press(page.byId('gallery-title'));
	assert.deepEqual(page.take(), []);
	page.receive({ is_full: true });
	press(preview);
	assert.deepEqual(page.take(), []);
});

test('statistics that are off are turned on in one press, in the page', () => {
	const order = (page) => page.cards('gallery').map((card) => card.querySelector('h4').textContent);
	const usual = order(openPage());
	const page = openPage({ state: 'off' });
	assert.deepEqual(page.shown('enable'), ['enable']);
	const free = usual.filter((_, i) => !STATE.kinds[i].needs_statistics);
	assert.ok(free.length > 0);
	assert.equal(order(page)[0], free[0], 'what works at once comes first');
	page.byId('enable-now').focus();
	dispatch(page.byId('enable-now'), 'click');
	assert.deepEqual(page.take(), [{ session: STATE.session, action: 'enable' }]);
	page.receive({ state: 'loading' });
	assert.deepEqual(page.shown('enable'), []);
	assert.equal(page.document.focusedId, 'gallery-title', 'the focus is not lost with the button');
	assert.deepEqual(order(page), usual);
});

test('the page goes where it was asked to, once for each time', () => {
	const page = openPage();
	page.receive({}, { aim: 1, target: 'gallery' });
	assert.equal(page.document.focusedId, 'gallery-title');
	page.byId('close').focus();
	page.receive({}, { aim: 1, target: 'gallery' });
	assert.equal(page.document.focusedId, 'close', 'a later state moves nothing');
	page.receive({}, { aim: 2, target: 'settings' });
	assert.equal(page.document.focusedId, 'mine-title');
	page.receive({}, { aim: 3, target: String(WIDGET.id) });
	assert.ok(page.document.focused === page.settings()['widgets.field_size']);
	page.byId('close').focus();
	page.receive({}, { aim: 4, target: '' });
	assert.equal(page.document.focusedId, 'close');
});
