// packages/analysis/optimizer/tests/web/unit/page_events.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Events Tests
 * DESCRIPTION:
 * What the Optimiser does when its reader acts on a control: the fields, the
 * tabs of the boards with the mouse and the keyboard, the zones, the search's
 * buttons, the chart under the pointer, and the Undo shortcut, which is the
 * page's only while its reader is in it. page_events_host.test.js covers what
 * comes from around the page: its host, its frame, the editor and the language.
 *
 * FEATURES & RATIONALE:
 * 1. The tests of the fields share one page, each acting on its own control:
 *    opening a page is most of a test's time.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { TEXT, change, fire, openPage, said } = require('../support/optimizer_page.js');

const CHOICES = 'ergopti.layout_optimizer.v1';

let opened = null;
const shared = () => (opened = opened || openPage());
const kept = (page) => page.local.json(CHOICES);

/** The characters of a board's pressed keys. */
const pressed = (page, board) =>
	page
		.$(board)
		.querySelectorAll('[aria-pressed="true"]')
		.map((key) => key.getAttribute('aria-label').split(', ')[0]);

/** Presses the key of a board that shows a character. */
function press(page, board, char) {
	page
		.$(board)
		.querySelectorAll('.keyviz-button')
		.find((key) => key.getAttribute('aria-label').startsWith(`${char}, `))
		.click();
}

const ready = (chars) => said('layout_optimizer.corpus.text_ready', { chars });

// ====================================
// ======= 1/ Fields ==================
// ====================================

test('a pasted text is read once the reader has stopped typing', async () => {
	const page = shared();
	const status = () => page.$('lo-text-status').textContent;
	change(page.$('lo-corpus'), 'custom');
	assert.equal(page.$('lo-custom').hidden, false);
	const type = (text) => {
		page.$('lo-text').value = text;
		fire(page.$('lo-text'), 'input');
	};
	type('Trop court');
	await page.clock.advance(399);
	type(TEXT);
	await page.clock.advance(399);
	assert.equal(status(), '');
	await page.clock.advance(1);
	assert.equal(status(), ready(TEXT.length));
});

test('an opened file fills the text box, and the same file can be opened again', async () => {
	const page = shared();
	const field = page.$('lo-file');
	const text = 'Portez ce vieux whisky au juge blond qui fume. '.repeat(6).trim();
	const open = async (files) => {
		field.files = files;
		field.value = 'C:\\fakepath\\texte.txt';
		fire(field, 'change');
		await page.clock.advance(1);
	};
	await open([{ name: 'texte.txt', size: text.length, text: async () => text }]);
	assert.equal(page.$('lo-text').value, text);
	assert.equal(page.$('lo-text-status').textContent, ready(text.length));
	assert.equal(field.value, '');
	// A file dialog closed without a choice changes nothing.
	await open([]);
	assert.equal(page.$('lo-text').value, text);
	assert.equal(page.$('lo-text-status').textContent, ready(text.length));
});

test('another search method explains itself', () => {
	const page = shared();
	change(page.$('lo-method'), 'annealing');
	assert.match(page.$('lo-method-help').textContent, /^layout_optimizer\.method\.annealing\.help/);
});

test('another start frees the keys fixed on the one before and shows its own board', () => {
	const page = shared();
	press(page, 'lo-pin-board', 'z');
	assert.deepEqual(pressed(page, 'lo-pin-board'), ['z']);
	change(page.$('lo-start'), 'colemak');
	assert.deepEqual(pressed(page, 'lo-pin-board'), []);
	assert.deepEqual(kept(page).pinnedCodes, []);
	press(page, 'lo-pin-board', 'f');
	assert.deepEqual(kept(page).pinnedCodes, ['KeyE']);
});

test('a keyboard with thumb keys lets characters onto them', () => {
	const page = shared();
	assert.equal(page.$('lo-switch-thumbKeys').disabled, true);
	change(page.$('lo-keyboard'), 'corne');
	assert.equal(page.$('lo-switch-thumbKeys').disabled, false);
});

test('a switch that needs another one follows it', () => {
	const page = shared();
	const outside = page.$('lo-switch-digitsOutsideNumberRow');
	assert.equal(outside.disabled, true);
	page.$('lo-switch-moveDigits').click();
	assert.equal(outside.disabled, false);
	outside.click();
	page.$('lo-switch-moveDigits').click();
	assert.deepEqual([outside.disabled, outside.checked], [true, false]);
});

test('the cost of a change is said while its slider moves, and its limit opens with its box', () => {
	const page = shared();
	page.$('lo-change-weight').value = '1.5';
	fire(page.$('lo-change-weight'), 'input');
	assert.equal(
		page.$('lo-change-weight-value').value,
		said('layout_optimizer.change.weight_value', { weight: '1.5' })
	);
	assert.equal(page.$('lo-change-max').disabled, true);
	page.$('lo-change-limit').click();
	assert.equal(page.$('lo-change-max').disabled, false);
});

test('the shortcuts board keeps what its radio buttons say', () => {
	const page = shared();
	page.$('lo-shortcut-mode-shortcut').click();
	assert.equal(kept(page).shortcutMode, 'shortcut');
	page.$('lo-shortcut-mode-letter').click();
	assert.equal(kept(page).shortcutMode, 'letter');
});

// ====================================
// ======= 2/ Tabs of the boards ======
// ====================================

test('the tabs of the boards follow the arrows, Home and End, the focus with them', () => {
	const page = shared();
	const list = page.root.querySelector('.lo-tabs');
	const shown = () => {
		const [tab] = list.children.filter((node) => node.getAttribute('aria-selected') === 'true');
		const panel = page.$(tab.getAttribute('aria-controls'));
		return panel.hidden ? null : tab.id.replace('lo-tab-', '');
	};
	/** The tab on screen after a key, and whether the page kept the key for itself. */
	const key = (name, held) => {
		const passed = fire(list, 'keydown', Object.assign({ key: name }, held));
		return [shown(), !passed];
	};
	page.$('lo-tab-pins').click();
	assert.equal(shown(), 'pins');
	assert.deepEqual(key('ArrowRight'), ['shortcuts', true]);
	assert.equal(page.document.activeElement.id, 'lo-tab-shortcuts');
	assert.deepEqual(key('ArrowRight'), ['zones', true]);
	assert.deepEqual(key('ArrowRight'), ['pins', true]);
	assert.deepEqual(key('ArrowLeft'), ['zones', true]);
	assert.deepEqual(key('ArrowLeft'), ['shortcuts', true]);
	assert.deepEqual(key('ArrowLeft'), ['pins', true]);
	assert.deepEqual(key('End'), ['zones', true]);
	assert.deepEqual(key('Home'), ['pins', true]);
	// The browser keeps its own shortcuts and every other key.
	assert.deepEqual(key('ArrowRight', { altKey: true }), ['pins', false]);
	assert.deepEqual(key('ArrowRight', { ctrlKey: true }), ['pins', false]);
	assert.deepEqual(key('ArrowRight', { metaKey: true }), ['pins', false]);
	assert.deepEqual(key('a'), ['pins', false]);
	page.$('lo-tab-shortcuts').click();
	assert.equal(shown(), 'shortcuts');
});

test('the zone board shows the keys of the character chosen, cleared alone or all at once', () => {
	const page = shared();
	page.$('lo-tab-zones').click();
	const choose = (char) => change(page.$('lo-zone-char'), char);
	const zones = () => Object.keys(kept(page).zones);
	choose('a');
	press(page, 'lo-zone-board', 't');
	choose('e');
	press(page, 'lo-zone-board', 's');
	press(page, 'lo-zone-board', 'n');
	choose('a');
	assert.deepEqual(pressed(page, 'lo-zone-board'), ['t']);
	assert.deepEqual(zones(), ['a', 'e']);
	page.$('lo-zone-clear').click();
	assert.deepEqual(pressed(page, 'lo-zone-board'), []);
	assert.deepEqual(zones(), ['e']);
	choose('i');
	press(page, 'lo-zone-board', 't');
	page.$('lo-zones-clear').click();
	assert.deepEqual(zones(), []);
	assert.equal(page.$('lo-zones-summary').textContent, said('layout_optimizer.zones.none'));
});

// ====================================
// ======= 3/ The search ==============
// ====================================

/** Tells the page the worker's best layout so far, `gain` over the start. */
function report(page, gain) {
	const { start, tables, analysis, identity } = page.workers[0].sent[0].request;
	const from = page.E.analyse(start, tables, analysis).score.total;
	const progress = { best: from + gain, bestEngine: from + gain, startScore: from };
	Object.assign(progress, { evaluations: 7, restart: 0, iteration: 1 });
	const layout = Object.assign({}, start, identity);
	const moved = { share: 0, count: 0, units: [] };
	page.workers[0].onmessage({ data: { type: 'progress', progress, layout, change: moved } });
}

let searching = null;
/** A page whose search has reported its first layout, two seconds in. */
async function search() {
	if (searching) return searching;
	searching = openPage({ workers: true, threads: 2 });
	change(searching.$('lo-seconds'), '12');
	assert.equal(
		searching.$('lo-status').textContent,
		said('layout_optimizer.status.ready', { seconds: 12 })
	);
	searching.$('lo-run').click();
	await searching.clock.advance(1);
	searching.clock.now += 2000;
	report(searching, 5);
	return searching;
}

test('the chart says the point under the pointer until the pointer leaves', async () => {
	const page = await search();
	const chart = page.$('lo-chart-svg');
	fire(chart, 'pointermove', { clientX: 1000 });
	assert.equal(page.$('lo-chart-tip').hidden, false);
	assert.match(
		page.$('lo-chart-tip').textContent,
		/^2\.0\u00a0layout_optimizer\.unit\.seconds · \d+\.\d\d$/
	);
	fire(chart, 'pointerleave');
	assert.equal(page.$('lo-chart-tip').hidden, true);
});

test('the chart is drawn again at another width, not for another height', async () => {
	const page = await search();
	const [observer] = page.observers;
	assert.equal(observer.node, page.root);
	const chart = page.$('lo-chart-svg');
	const resized = () => {
		const before = page.frames.length;
		observer.callback();
		// Nothing is drawn inside the observer, which would call itself again.
		assert.equal(page.frames.length, before + 1);
		page.frames[before]();
		return chart.getAttribute('viewBox');
	};
	fire(chart, 'pointermove', { clientX: 1000 });
	assert.equal(resized(), '0 0 1000 240');
	assert.equal(page.$('lo-chart-tip').hidden, false);
	page.document.boxWidth = 700;
	assert.equal(resized(), '0 0 700 240');
	assert.equal(page.$('lo-chart-tip').hidden, true);
	page.document.boxWidth = 1000;
	assert.equal(resized(), '0 0 1000 240');
});

test('a search stops when asked, and a failed one starts again', async () => {
	const page = await search();
	page.$('lo-stop').click();
	assert.deepEqual(page.workers[0].sent[1], { type: 'stop' });
	page.workers[0].onmessage({ data: { type: 'error', code: 'worker', message: 'lost' } });
	assert.equal(page.$('lo-retry').hidden, false);
	page.$('lo-retry').click();
	await page.clock.advance(1);
	assert.equal(page.workers.length, 2);
	assert.equal(page.workers[1].sent[0].type, 'start');
});

// ====================================
// ======= 4/ The Undo shortcut =======
// ====================================

test('Ctrl+Z is of the page while it is shown and the focus is in it or nowhere', () => {
	const page = openPage();
	const { document } = page;
	const elsewhere = document.createElement('button');
	document.body.append(elsewhere);
	/** Whether Ctrl+Z takes a change back with the focus on an element. */
	const undoes = (focused) => {
		page.$('lo-seed').value = '9';
		fire(page.$('lo-seed'), 'change');
		document.focused = focused;
		fire(focused || document.body, 'keydown', { key: 'z', ctrlKey: true });
		const undone = page.$('lo-seed').value === '1';
		if (!undone) page.$('lo-undo').click();
		return undone;
	};
	assert.equal(undoes(null), true);
	assert.equal(undoes(document.documentElement), true);
	assert.equal(undoes(page.$('lo-run')), true);
	assert.equal(undoes(elsewhere), false);
	page.root.hidden = true;
	assert.equal(undoes(null), false);
	// The buttons sit with the choices every view shares.
	assert.equal(page.$('lo-filters').contains(page.$('lo-undo')), true);
});
