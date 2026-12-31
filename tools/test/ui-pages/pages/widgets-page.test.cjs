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
const fs = require('node:fs');
const vm = require('node:vm');
const { test } = require('node:test');
const { shared } = require('../../../lib/paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');
const { Document, dispatch, plain } = require('../support/mutation-user-workflows-document.cjs');

const readUi = (name) => fs.readFileSync(shared('ui', ...name.split('/')), 'utf8');
const STATE = JSON.parse(
	JSON.parse(fs.readFileSync(shared('tests', 'corpus', 'metrics', 'widget_vectors.json'), 'utf8'))
		.page.state
);
const STRINGS = {
	'widgets.minutes': '{n} min',
	'widgets.whole_hours': '{h} h',
	'widgets.hours': '{h} h {m}',
	'widgets.percent': '{n} %',
	'widgets.full': 'most: {n}'
};
const SCHEMES = {
	'(prefers-color-scheme: dark)': 'dark',
	'(prefers-contrast: more), (forced-colors: active)': 'contrast'
};

/** @returns {object} The page, up to its « ready » message. */
function loadPage() {
	const document = new Document(readUi('widgets/index.html'));
	document.documentElement = { lang: 'en' };
	document.createElementNS = (_, tag) => document.createElement(tag);
	Object.defineProperty(document, 'activeElement', {
		get() {
			return this.focused && this.focused.isConnected ? this.focused : null;
		}
	});
	const messages = [];
	const painted = new Map();
	const looks = {};
	const sandbox = withMutant({
		document,
		matchMedia: (query) => {
			const look = { matches: false, addEventListener: (_, listener) => (look.change = listener) };
			looks[SCHEMES[query]] = look;
			return look;
		},
		paintWidget: (holder, drawing, colors, opacity) =>
			painted.set(holder, { drawing, colors, opacity }),
		webkit: {
			messageHandlers: {
				widgets_bridge: { postMessage: (message) => messages.push(plain(message)) }
			}
		},
		_i18n_strings: STRINGS
	});
	sandbox.window = sandbox;
	const context = vm.createContext(sandbox);
	for (const file of ['host_bridge.js', 'widgets/script.js'])
		vm.runInContext(readUi(file), context, { filename: file });
	const byId = (id) => document.getElementById(id);
	const page = {
		document,
		byId,
		painted,
		looks,
		take: () => messages.splice(0),
		receive(extra = {}) {
			sandbox.receiveWidgets({ state: JSON.stringify({ ...STATE, ...extra }) });
			return page;
		},
		cards: (list) => byId(list).children,
		buttons: (list, card = 0) => byId(list).children[card].querySelectorAll('button'),
		/** The select of each setting shown, by its label. */
		settings(card = 0) {
			const fields = byId('mine').children[card].querySelectorAll('.field');
			return Object.fromEntries(
				fields
					.filter((field) => !field.hidden)
					.map((field) => [field.children[0].textContent, field.children[1]])
			);
		},
		offers: (select) => select.children.map((option) => option.textContent),
		shown: (...ids) => ids.filter((id) => !byId(id).hidden)
	};
	return page;
}

/** @returns {object} The page once the host answered. */
function openPage(extra) {
	const page = loadPage();
	page.take();
	return page.receive(extra);
}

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
		assert.equal(page.byId('state').textContent, `widgets.state_${state}`);
		assert.deepEqual(page.shown('state'), ['state']);
	}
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
