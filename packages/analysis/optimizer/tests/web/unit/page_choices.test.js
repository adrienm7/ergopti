// packages/analysis/optimizer/tests/web/unit/page_choices.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Page Choices Tests
 * DESCRIPTION:
 * Holds the controls of the « Prepare » view that say how to search: the
 * keyboard, the method and its « i », the switches of what may move and the
 * thumb keys', the QWERTY presets, the tabs of the position constraints, the
 * change penalty and the summary of the score settings.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { change, fire, openPage, plain, said } = require('../support/optimizer_page.js');

const STORED = 'ergopti.layout_optimizer.v1';
const SCORE = 'ergopti.layout_analysis.v1';
const PROFILES = 'ergopti.layout_analysis.profiles.v2';
const KEYBOARDS = [
	'iso',
	'iso_angle',
	'ansi',
	'jis',
	'abnt',
	'ortho',
	'corne',
	'planck',
	'ergodox',
	'moonlander',
	'kinesis_advantage'
];
const THUMB_KEYBOARDS = ['jis', 'corne', 'planck', 'ergodox', 'moonlander', 'kinesis_advantage'];
const SWITCHES = [
	'moveDigits',
	'digitsOutsideNumberRow',
	'lettersOnNumberRow',
	'movePunctuation',
	'moveSymbols',
	'altgr',
	'deadKeyLayer'
];
const TABS = ['pins', 'shortcuts', 'zones'];

const keyboardName = (id) => said(`layout_analysis.keyboard.${id}`);
const switchOf = (page, id) => page.$(`lo-switch-${id}`);
const arrives = (page) => fire(page.document, 'i18n:applied');

// ====================================
// ======= 1/ Keyboard and method =====
// ====================================

test('the keyboards are the model’s, by name, and the page opens on ISO', () => {
	const page = openPage();

	assert.deepEqual(
		page.$('lo-keyboard').options.map((option) => [option.value, option.textContent]),
		KEYBOARDS.map((id) => [id, keyboardName(id)])
	);
	assert.equal(page.$('lo-keyboard').value, 'iso');
});

test('the keyboard and the method chosen stay chosen when the language arrives', () => {
	const page = openPage();
	change(page.$('lo-keyboard'), 'ortho');
	change(page.$('lo-method'), 'tabu');

	arrives(page);

	assert.equal(page.$('lo-keyboard').value, 'ortho');
	assert.equal(page.$('lo-method').value, 'tabu');
});

test('the methods are the search’s own, in words, the default one marked', () => {
	const page = openPage();
	const { O } = page;

	assert.deepEqual(
		page.$('lo-method').options.map((option) => [option.value, option.textContent]),
		plain(O.METHODS).map((id) => {
			const name = said(`layout_optimizer.method.${id}.plain`);
			return [
				id,
				id === O.DEFAULT_METHOD ? said('layout_optimizer.method.default', { name }) : name
			];
		})
	);
	assert.equal(page.$('lo-method').value, O.DEFAULT_METHOD);
});

test('the method chosen is explained with its own figures, its « i » after its label', () => {
	const page = openPage();
	const notes = () => page.root.querySelectorAll('#lo-method-info');

	for (const [id, figures] of [
		['late_acceptance', { history: 50 }],
		['tabu', { candidates: 24 }]
	]) {
		change(page.$('lo-method'), id);
		const [note] = notes();

		assert.equal(
			page.$('lo-method-help').textContent,
			said(`layout_optimizer.method.${id}.help`, figures)
		);
		assert.equal(notes().length, 1);
		assert.equal(
			note.getAttribute('aria-label'),
			said('layout_optimizer.method.info_label', {
				name: said(`layout_optimizer.method.${id}.label`)
			})
		);
		assert.equal(note.dataset.note, said(`layout_optimizer.method.${id}.info`, figures));
		assert.equal(
			note.parentElement.children.indexOf(note),
			note.parentElement.children.findIndex((node) => node.htmlFor === 'lo-method') + 1
		);
	}
});

// ====================================
// ======= 2/ What may move ===========
// ====================================

test('each switch has its label and help, in the search’s order, the thumbs last', () => {
	const page = openPage();
	const items = page.$('lo-switches').children;

	assert.deepEqual(
		items.slice(0, -1).map((item) => {
			const [label, help] = item.children;
			const input = label.querySelector('input');
			return {
				tag: item.localName,
				classes: [item.className, label.className, help.className],
				id: input.id,
				type: input.type,
				label: label.textContent,
				help: help.textContent,
				checked: input.checked
			};
		}),
		SWITCHES.map((id) => ({
			tag: 'li',
			classes: ['lo-switch-item', 'lo-switch', 'lo-muted lo-help'],
			id: `lo-switch-${id}`,
			type: 'checkbox',
			label: said(`layout_optimizer.option.${id}.label`),
			help: said(`layout_optimizer.option.${id}.help`),
			checked: false
		}))
	);
	assert.equal(items.length, SWITCHES.length + 1);
});

test('a switch starts as the search’s own default says', () => {
	const page = openPage({
		before: (window) => {
			const search = window.LAYOUT_OPTIMIZER;
			window.LAYOUT_OPTIMIZER = {
				...search,
				DEFAULT_OPTIONS: { ...search.DEFAULT_OPTIONS, altgr: true }
			};
		}
	});

	assert.deepEqual(
		SWITCHES.filter((id) => switchOf(page, id).checked),
		['altgr']
	);
});

test('the thumb switch is named, described by its help line and says why it is off', () => {
	const page = openPage();
	const input = switchOf(page, 'thumbKeys');
	const item = input.closest('li');
	const [head, help] = item.children;
	const [label, why] = head.children;

	assert.equal(input.type, 'checkbox');
	assert.equal(input.checked, false);
	assert.equal(label.htmlFor, 'lo-switch-thumbKeys');
	assert.equal(label.textContent, said('layout_optimizer.option.thumbKeys.label'));
	assert.equal(why.id, 'lo-thumb-why');
	assert.equal(why.getAttribute('aria-label'), said('layout_optimizer.option.thumbKeys.why_label'));
	assert.equal(why.dataset.note, said('layout_optimizer.option.thumbKeys.why'));
	assert.equal(help.id, 'lo-thumb-help');
	assert.equal(input.getAttribute('aria-describedby'), 'lo-thumb-help');
	assert.deepEqual(
		[item.className, head.className, label.className, help.className],
		[
			'lo-switch-item lo-switch-thumb lo-switch-off',
			'lo-switch-head',
			'lo-switch',
			'lo-muted lo-help'
		]
	);
});

test('the thumbs may be used only on a keyboard that has thumb keys', () => {
	const page = openPage();
	const thumb = () => switchOf(page, 'thumbKeys');
	const absent = said('layout_optimizer.option.thumbKeys.absent', {
		keyboards: THUMB_KEYBOARDS.map(keyboardName).join(', ')
	});

	assert.equal(thumb().disabled, true);
	assert.equal(page.$('lo-thumb-help').textContent, absent);

	change(page.$('lo-keyboard'), 'corne');
	assert.equal(thumb().disabled, false);
	assert.equal(thumb().closest('li').classList.contains('lo-switch-off'), false);
	assert.equal(page.$('lo-thumb-help').textContent, said('layout_optimizer.option.thumbKeys.help'));

	change(thumb(), true);
	change(page.$('lo-keyboard'), 'iso');
	assert.equal(thumb().disabled, true);
	assert.equal(thumb().closest('li').classList.contains('lo-switch-off'), true);
	assert.equal(thumb().checked, true, 'the choice waits for a keyboard with thumbs');
});

test('digits leave the number row only when they may move', () => {
	const page = openPage();
	const outside = switchOf(page, 'digitsOutsideNumberRow');
	assert.equal(outside.disabled, true);

	change(switchOf(page, 'moveDigits'), true);
	assert.equal(outside.disabled, false);
	assert.equal(outside.checked, false);

	change(outside, true);
	change(switchOf(page, 'moveDigits'), false);
	assert.equal(outside.disabled, true);
	assert.equal(outside.checked, false);
});

test('the switches ticked stay ticked when the language arrives', () => {
	const page = openPage();
	change(page.$('lo-keyboard'), 'corne');
	change(switchOf(page, 'altgr'), true);
	change(switchOf(page, 'thumbKeys'), true);

	arrives(page);

	assert.deepEqual(
		[...SWITCHES, 'thumbKeys'].filter((id) => switchOf(page, id).checked),
		['altgr', 'thumbKeys']
	);
	assert.equal(page.$('lo-switches').children.length, SWITCHES.length + 1);
});

// ====================================
// ======= 3/ QWERTY presets ==========
// ====================================

test('each preset keeps its letters, and one button clears them all', () => {
	const page = openPage();
	const buttons = () => page.$('lo-qwerty-presets').children;
	const kept = () => page.local.json(STORED).qwertyPins.sort().join('');
	fire(page.$('lo-tab-shortcuts'), 'click');
	const pressed = () => page.$('lo-qwerty-board').querySelectorAll('[aria-pressed="true"]').length;

	assert.deepEqual(
		buttons().map((button) => [button.localName, button.type, button.textContent]),
		[
			['button', 'button', said('layout_optimizer.qwerty.preset.undo_cut_copy_paste')],
			['button', 'button', said('layout_optimizer.qwerty.preset.select_all_save')],
			['button', 'button', said('layout_optimizer.qwerty.clear')]
		]
	);

	buttons()[0].click();
	assert.equal(kept(), 'cvxz');
	assert.equal(pressed(), 4);

	buttons()[1].click();
	assert.equal(kept(), 'acsvxz');
	assert.equal(pressed(), 6);

	buttons()[2].click();
	assert.equal(kept(), '');
	assert.equal(pressed(), 0);
});

// ====================================
// ======= 4/ Constraint tabs =========
// ====================================

const tabState = (page) =>
	TABS.map((id) => ({
		selected: page.$(`lo-tab-${id}`).getAttribute('aria-selected'),
		tabIndex: page.$(`lo-tab-${id}`).tabIndex,
		hidden: page.$(`lo-panel-${id}`).hidden
	}));
const open = { selected: 'true', tabIndex: 0, hidden: false };
const closed = { selected: 'false', tabIndex: -1, hidden: true };

test('one tab of the constraints shows its panel and is the list’s one tab stop', () => {
	const page = openPage();
	assert.deepEqual(tabState(page), [open, closed, closed]);

	fire(page.$('lo-tab-zones'), 'click');

	assert.deepEqual(tabState(page), [closed, closed, open]);
	assert.equal(page.local.json(STORED).placeTab, 'zones');
});

test('a tab’s board is drawn when it opens', () => {
	const page = openPage();
	const keys = () => page.$('lo-qwerty-board').querySelectorAll('[aria-pressed]').length;
	assert.equal(keys(), 0);

	fire(page.$('lo-tab-shortcuts'), 'click');

	assert.ok(keys() > 26, `${keys()} keys drawn`);
});

test('an arrow key moves the focus with the tab, a click leaves it alone', () => {
	const page = openPage();

	fire(page.$('lo-tab-zones'), 'click');
	assert.deepEqual(page.document.focusCalls, []);

	fire(page.$('lo-tab-zones'), 'keydown', { key: 'ArrowRight' });
	assert.equal(page.document.activeElement.id, 'lo-tab-pins');
});

// ====================================
// ======= 5/ Change penalty ==========
// ====================================

const presets = (page) =>
	page.$('lo-change-presets').querySelectorAll('input[name="lo-change-preset"]');
const ticked = (page) =>
	presets(page)
		.filter((input) => input.checked)
		.map((input) => input.value);
const weightSaid = (weight) => said('layout_optimizer.change.weight_value', { weight });
const shown = (page) => [
	page.$('lo-change-weight').value,
	page.$('lo-change-weight-value').textContent,
	page.$('lo-change-weight').getAttribute('aria-valuetext')
];

test('the penalty’s presets are the engine’s, each with its weight, « free » chosen', () => {
	const page = openPage();
	const box = page.$('lo-change-presets');

	assert.equal(box.firstElementChild.localName, 'legend');
	assert.deepEqual(
		box.children.slice(1).map((label) => {
			const input = label.querySelector('input');
			return [label.localName, input.type, input.value, label.textContent];
		}),
		[
			['label', 'radio', 'few', said('layout_optimizer.change.preset.few', { weight: '3.0' })],
			[
				'label',
				'radio',
				'balanced',
				said('layout_optimizer.change.preset.balanced', { weight: '1.0' })
			],
			['label', 'radio', 'free', said('layout_optimizer.change.preset.free', { weight: '0.0' })]
		]
	);
	assert.deepEqual(ticked(page), ['free']);
	assert.deepEqual(shown(page), ['0', weightSaid('0.0'), weightSaid('0.0')]);
});

test('a preset sets the slider and says its weight', () => {
	const page = openPage();

	presets(page)[0].click();

	assert.deepEqual(shown(page), ['3', weightSaid('3.0'), weightSaid('3.0')]);
	assert.deepEqual(ticked(page), ['few']);
});

test('a weight of the reader’s own ticks no preset, up to the largest one', () => {
	const page = openPage();

	for (const [weight, written, preset] of [
		['2.4', '2.4', []],
		['5', '5.0', []],
		['1', '1.0', ['balanced']]
	]) {
		change(page.$('lo-change-weight'), weight);

		assert.deepEqual(shown(page), [weight, weightSaid(written), weightSaid(written)]);
		assert.deepEqual(ticked(page), preset);
	}
});

test('the presets follow the slider’s value when the language arrives', () => {
	const page = openPage();
	change(page.$('lo-change-weight'), '2.4');

	arrives(page);

	assert.equal(presets(page).length, 3);
	assert.equal(page.$('lo-change-presets').firstElementChild.localName, 'legend');
	assert.deepEqual(ticked(page), []);
	assert.equal(page.$('lo-change-weight').value, '2.4');
});

test('the number of changed characters is typed only when the limit is on', () => {
	const page = openPage();
	assert.equal(page.$('lo-change-max').disabled, true);

	change(page.$('lo-change-limit'), true);
	assert.equal(page.$('lo-change-max').disabled, false);

	change(page.$('lo-change-limit'), false);
	assert.equal(page.$('lo-change-max').disabled, true);
});

// ====================================
// ======= 6/ Score settings ==========
// ====================================

const SETTINGS_ROWS = ['weights', 'ideal', 'shortcuts', 'forms', 'fingering'];
const rows = (page) =>
	page
		.$('lo-settings-list')
		.children.map((item) => [item.localName, item.className, item.textContent]);
/**
 * A page whose saved fingering is read: a browser reads it at DOMContentLoaded,
 * which the fixture does not send, so it is sent before the mount.
 */
function openWithFingering(local) {
	const page = openPage({ local, mount: false });
	fire(page.document, 'DOMContentLoaded');
	page.window.LAYOUT_OPTIMIZER_PAGE.mount(page.root);
	return page;
}
/** The summary expected with these settings the reader's own. */
const summary = (...custom) =>
	SETTINGS_ROWS.map((id) => {
		const label = said(`layout_analysis.${id}.title`);
		return custom.includes(id)
			? ['li', 'lo-custom-setting', said('layout_optimizer.settings.custom', { label })]
			: ['li', '', said('layout_optimizer.settings.default', { label })];
	});

test('the score settings are summed up as the model’s until the reader changes one', () => {
	const page = openPage();

	assert.deepEqual(rows(page), summary());
});

test('each score setting of the reader’s own is marked, and only it', () => {
	const probe = openPage({ mount: false });
	const { E } = probe;
	const ideal = plain(E.defaultIdealLoad());
	ideal.lp += 1;
	ideal.rp -= 1;
	const shortcuts = plain(E.defaultShortcuts());
	shortcuts.letters.a += 1;
	const forms = plain(E.defaultFormFactorWeights());
	forms['40'] += 1;
	const cases = [
		['weights', { [SCORE]: { weights: { sfb: 9 } } }],
		['ideal', { [SCORE]: { idealLoad: ideal } }],
		['shortcuts', { [SCORE]: { shortcuts } }],
		['forms', { [SCORE]: { formWeights: forms } }],
		['fingering', { [PROFILES]: { version: 2, profiles: { iso: { fingers: { KeyQ: 'lr' } } } } }]
	];

	for (const [id, stored] of cases) {
		const local = {};
		for (const [key, value] of Object.entries(stored)) local[key] = JSON.stringify(value);

		assert.deepEqual(rows(openWithFingering(local)), summary(id), id);
	}
});

test('the summary follows the keyboard, whose fingering is its own, and the Comparer', () => {
	const page = openWithFingering({
		[PROFILES]: JSON.stringify({ version: 2, profiles: { ortho: { fingers: { KeyQ: 'lr' } } } })
	});
	assert.deepEqual(rows(page), summary());

	change(page.$('lo-keyboard'), 'ortho');
	assert.deepEqual(rows(page), summary('fingering'));

	page.local.setItem(SCORE, JSON.stringify({ weights: { sfb: 9 } }));
	page.window.LAYOUT_ANALYSIS_SCORE_SETTINGS.notify();
	assert.deepEqual(rows(page), summary('weights', 'fingering'));
});
