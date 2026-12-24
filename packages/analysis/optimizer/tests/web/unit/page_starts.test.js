// packages/analysis/optimizer/tests/web/unit/page_starts.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Page Start Layout Tests
 * DESCRIPTION:
 * Holds the list a search can start from (the library and the layouts open in
 * « Éditer ») and the editor's hand-over of one of them: chosen as soon as it
 * is listed, said in words, the fixed keys of the previous start cleared.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { change, fire, openPage, plain, said } = require('../support/optimizer_page.js');
const { storedKeys } = require('../support/stored_keys.js');

const MINE = 'editor_1';

// ====================================
// ======= 1/ Helpers =================
// ====================================

/** Publishes layouts as « Éditer » does: copies of BÉPO under their own names. */
function publish(page, ...layouts) {
	const bepo = page.window.LAYOUT_ANALYSIS_DATA.layouts.find((layout) => layout.id === 'bepo');
	page.window.LAYOUT_ANALYSIS_FILES.publishEditorLayouts(
		layouts.map(([id, name]) => ({ ...JSON.parse(JSON.stringify(bepo)), id, name }))
	);
}

const groups = (page) =>
	page.$('lo-start').children.map((group) => ({
		tag: group.localName,
		label: group.label,
		options: group.children.map((option) => [option.value, option.textContent])
	}));
const handed = (name) => said('layout_optimizer.start.handed', { name });
const launch = (page) => page.root.querySelector('.lo-launch');
const pressed = (page) => page.$('lo-pin-board').querySelectorAll('[aria-pressed="true"]').length;
const startFocus = (page) =>
	page.document.focusCalls.filter((call) => call.id === 'lo-start').map((call) => plain(call));
const startScrolls = (page) =>
	page.document.scrollCalls
		.filter((call) => call.node.id === 'lo-start')
		.map((call) => plain(call.options));

const LIBRARY_GROUP = {
	tag: 'optgroup',
	label: said('layout_optimizer.start.library_group'),
	options: [
		['azerty', 'AZERTY (FR)'],
		['bepo', 'bépo'],
		['colemak', 'Colemak'],
		['ergol', 'Ergo-L'],
		['qwerty', 'QWERTY (US)']
	]
};

// ====================================
// ======= 2/ The list ================
// ====================================

test('the list offers the library by name and starts from AZERTY', () => {
	const page = openPage();

	assert.deepEqual(groups(page), [LIBRARY_GROUP]);
	assert.equal(page.$('lo-start').value, 'azerty');
});

test('the layouts of « Éditer » come first, under their own heading', () => {
	const page = openPage();

	publish(page, [MINE, 'My draft'], ['editor_2', 'Another']);

	assert.deepEqual(groups(page), [
		{
			tag: 'optgroup',
			label: said('layout_optimizer.start.editor_group'),
			options: [
				[MINE, 'My draft'],
				['editor_2', 'Another']
			]
		},
		LIBRARY_GROUP
	]);
});

test('the start chosen stays chosen when the editor’s list changes', () => {
	const page = openPage();
	change(page.$('lo-start'), 'colemak');

	publish(page, [MINE, 'My draft']);

	assert.equal(page.$('lo-start').value, 'colemak');
});

test('a start whose layout is closed in « Éditer » goes back to AZERTY', () => {
	const page = openPage();
	publish(page, [MINE, 'My draft']);
	change(page.$('lo-start'), MINE);

	publish(page);

	assert.equal(page.$('lo-start').value, 'azerty');
	assert.deepEqual(groups(page), [LIBRARY_GROUP]);
});

test('a saved start from « Éditer » is chosen once its tab is listed', async () => {
	const { choices: STORED } = await storedKeys();
	const page = openPage({ local: { [STORED]: JSON.stringify({ start: MINE }) } });
	assert.equal(page.$('lo-start').value, 'azerty');

	publish(page, [MINE, 'My draft']);

	assert.equal(page.$('lo-start').value, MINE);
	assert.equal(page.$('lo-status').dataset.handed, undefined);
});

// ====================================
// ======= 3/ The hand-over ===========
// ====================================

test('the site’s hand-over chooses the layout, says so and brings the list to view', async () => {
	const { handOff: HANDOFF } = await storedKeys();
	const page = openPage({ session: { [HANDOFF]: MINE } });
	assert.equal(page.$('lo-start').value, 'azerty');
	assert.equal(page.$('lo-status').dataset.handed, undefined);

	publish(page, [MINE, 'My draft']);

	assert.equal(page.$('lo-start').value, MINE);
	assert.equal(page.$('lo-status').textContent, handed('My draft'));
	assert.equal(launch(page).classList.contains('is-ready'), true);
	assert.deepEqual(startFocus(page), [{ id: 'lo-start', options: { preventScroll: true } }]);
	assert.deepEqual(startScrolls(page), [{ block: 'nearest' }]);
});

test('a hand-over is announced once, however often the list changes', () => {
	const page = openPage();
	publish(page, [MINE, 'My draft']);
	page.api.setStart(MINE);

	publish(page, [MINE, 'My draft'], ['editor_2', 'Another']);

	assert.equal(startFocus(page).length, 1);
	assert.equal(startScrolls(page).length, 1);
});

test('a hand-over is said again in the language that arrives', () => {
	const page = openPage();
	publish(page, [MINE, 'My draft']);
	page.api.setStart(MINE);
	page.window._i18n_strings['layout_optimizer.start.handed'] = 'Départ : {name}';

	fire(page.document, 'i18n:applied');

	assert.equal(page.$('lo-status').textContent, 'Départ : My draft');
});

test('the host’s start waits for the editor’s list, then is chosen', () => {
	const page = openPage();

	page.api.setStart(MINE);
	assert.equal(page.$('lo-start').value, 'azerty');

	publish(page, [MINE, 'My draft']);
	assert.equal(page.$('lo-start').value, MINE);
	assert.equal(page.$('lo-status').textContent, handed('My draft'));
});

test('a new start frees the keys fixed on the previous one and redraws the board', async () => {
	const { choices: STORED } = await storedKeys();
	const page = openPage({
		local: { [STORED]: JSON.stringify({ pinnedCodes: ['KeyA', 'KeyS'] }) }
	});
	publish(page, [MINE, 'My draft']);
	assert.equal(pressed(page), 2);

	page.api.setStart(MINE);

	assert.equal(pressed(page), 0);
	assert.deepEqual(page.local.json(STORED).pinnedCodes, []);
	assert.equal(page.local.json(STORED).start, MINE);
});

test('handing over the start already chosen keeps its fixed keys', () => {
	const page = openPage();
	publish(page, [MINE, 'My draft']);
	change(page.$('lo-start'), MINE);
	page.$('lo-pin-board').querySelector('[aria-pressed="false"]').click();
	assert.equal(pressed(page), 1);

	page.api.setStart(MINE);

	assert.equal(pressed(page), 1);
	assert.equal(page.$('lo-status').textContent, handed('My draft'));
});

test('only a layout of « Éditer » can be handed over', () => {
	const page = openPage();

	for (const id of ['bepo', 'my_editor_1', 7, undefined])
		assert.throws(() => page.api.setStart(id), {
			message: `layout_optimizer: ${id} is not a layout of the editor`
		});
	assert.equal(page.$('lo-start').value, 'azerty');
});
