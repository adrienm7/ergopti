// tools/test/web-layout-editor-mutation/test-mutation-layout-try-choice.cjs

/**
 * ==============================================================================
 * MODULE: Layout Trial Choice
 * DESCRIPTION:
 * Which layout the « Essayer » page types with: the one its address names, the
 * one picked in the list, loaded first when only its name is there, and what
 * the page says when it cannot be had.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { library, loadTryPage } = require('../ui-pages/support/mutation-layout-try-page.cjs');

const title = (name) => `${name} | layout_try.level.base`;
const MESSAGE = 'ergopti-studio:try-layout';
const chosen = (layout) => [{ type: MESSAGE, layout }, 'https://studio.example'];

test('with no layout in the address, Ergopti is typed and the field is ready', () => {
	const page = loadTryPage();
	assert.equal(page.el('lt-layout').value, 'ergopti');
	assert.equal(page.title(), title('Ergopti'));
	assert.equal(page.error(), null);
	assert.equal(page.status(), '');
	const area = page.el('input-text');
	assert.equal(area.disabled, false);
	assert.equal(area.getAttribute('aria-busy'), 'false');
	assert.equal(area.dataset.emulationState, 'ready');
	assert.notEqual(page.document.activeElement, area);
});

test('the page shows its words and the library grouped by origin, then by name', () => {
	const page = loadTryPage();
	assert.equal(
		page.root
			.querySelectorAll('[data-i18n]')
			.map((node) => node.textContent)
			.join(' '),
		['title', 'intro', 'layout_label', 'text_label', 'help', 'clear']
			.map((key) => `layout_try.${key}`)
			.join(' ')
	);
	assert.deepEqual(
		page
			.el('lt-layout')
			.children.map((group) => [
				group.tagName,
				group.label,
				group.children.map((option) => [option.value, option.textContent])
			]),
		[
			['OPTGROUP', 'layout_analysis.filter.origin_registry', [['ergopti', 'Ergopti']]],
			[
				'OPTGROUP',
				'layout_analysis.filter.origin_reference',
				[
					['bepo', 'Bépo'],
					['zulu', 'Zulu']
				]
			],
			[
				'OPTGROUP',
				'layout_try.origin_library',
				[
					['lazier', 'Lazier'],
					['lazy', 'Lazy'],
					['mine', 'Mine']
				]
			]
		]
	);
});

test('an origin without a layout has no group', () => {
	const data = library();
	data.layouts = data.layouts.filter((layout) => layout.origin === 'registry');
	const page = loadTryPage({ data });
	assert.equal(page.el('lt-layout').children.length, 1);
});

test('the layout the address names is chosen', () => {
	const page = loadTryPage({ search: '?layout=bepo' });
	assert.equal(page.el('lt-layout').value, 'bepo');
	assert.equal(page.title(), title('Bépo'));
	assert.equal(page.error(), null);
	page.down('KeyQ');
	assert.equal(page.field().value, 'b');
});

test('a layout the library lacks is refused in words and Ergopti is typed', () => {
	const page = loadTryPage({ search: '?layout=dvorak' });
	assert.equal(page.el('lt-layout').value, 'ergopti');
	assert.equal(page.title(), title('Ergopti'));
	assert.equal(page.error(), 'no dvorak, Ergopti');
	assert.equal(page.el('input-text').disabled, false);
	page.document.dispatch('i18n:applied');
	assert.equal(page.error(), 'no dvorak, Ergopti');
	// The next choice takes the refusal away.
	page.select('mine');
	assert.equal(page.error(), null);
	assert.equal(page.el('lt-layout-error').textContent, '');
});

test('a choice in the list types with that layout, its dead key forgotten', () => {
	const page = loadTryPage();
	page.down('Backslash');
	page.down('KeyQ');
	page.select('zulu');
	assert.equal(page.title(), title('Zulu'));
	assert.equal(page.el('lt-layout').value, 'zulu');
	assert.equal(page.status(), '');
	assert.equal(Object.keys(page.board().options.keys).length, 0);
	page.down('KeyQ');
	assert.equal(page.field().value, '^èz');
});

test('a new language redraws the list, the refusal and the waiting dead key', () => {
	const page = loadTryPage({ search: '?layout=nothing' });
	page.down('Backslash');
	page.context._i18n_strings = { 'layout_try.status.dead': 'morte {char}' };
	const before = page.drawings.length;
	page.document.dispatch('i18n:applied');
	assert.equal(page.status(), 'morte ^');
	assert.equal(page.error(), 'layout_try.unknown_layout');
	assert.equal(page.drawings.length, before + 1);
	assert.equal(page.el('lt-layout').value, 'ergopti');
});

test('?lang= sets the locale, anything but two letters does not', () => {
	assert.equal(loadTryPage({ search: '?lang=de' }).context._i18n_locale, 'de');
	for (const bad of ['', '?lang=deu', '?lang=d', '?lang=DE', '?lang=1de', '?lang=de1'])
		assert.equal(loadTryPage({ search: bad }).context._i18n_locale, undefined, bad);
});

test('the old #input-text anchor lands in the text area', () => {
	const page = loadTryPage({ hash: '#input-text' });
	assert.equal(page.document.activeElement, page.el('input-text'));
	const other = loadTryPage({ hash: '#keyboard_emulation' });
	assert.notEqual(other.document.activeElement, other.el('input-text'));
});

test('a page that frames it is told each layout typed, the page alone tells nobody', () => {
	const page = loadTryPage({ framed: true, search: '?layout=bepo' });
	assert.deepEqual(page.sent, [chosen('bepo')]);
	page.select('zulu');
	assert.deepEqual(page.sent, [chosen('bepo'), chosen('zulu')]);
	assert.equal(page.context.LAYOUT_TRY_PAGE.LAYOUT_MESSAGE, MESSAGE);
	assert.deepEqual(loadTryPage().sent, []);
});

test('the list being used loads the layouts known by name', () => {
	const page = loadTryPage();
	page.el('lt-layout').dispatch('focus');
	assert.deepEqual(
		page.scripts.map((node) => node.src),
		['whole.js']
	);
});

test('a layout known by name is said loading, then typed once it arrives', async () => {
	const page = loadTryPage({ framed: true });
	page.select('lazy');
	assert.equal(page.status(), 'common.loading');
	assert.equal(page.el('lt-layout').value, 'lazy');
	assert.equal(page.title(), title('Ergopti'));
	page.down('KeyQ');
	assert.equal(page.field().value, 'è');
	assert.deepEqual(page.sent, []);
	page.arrive('lazy', 'lazier');
	await page.settle();
	assert.equal(page.status(), '');
	assert.equal(page.title(), title('Lazy'));
	page.down('KeyQ');
	assert.equal(page.field().value, 'èl');
	assert.deepEqual(page.sent, [chosen('lazy')]);
});

test('a layout the address names is waited for before the field opens', async () => {
	const page = loadTryPage({ search: '?layout=lazy', hash: '#input-text' });
	const area = page.el('input-text');
	assert.equal(area.disabled, true);
	assert.equal(area.getAttribute('aria-busy'), 'true');
	assert.equal(area.dataset.emulationState, 'loading');
	assert.equal(page.el('lt-layout').value, 'lazy');
	assert.equal(page.status(), 'common.loading');
	page.arrive('lazy', 'lazier');
	await page.settle();
	assert.equal(area.disabled, false);
	assert.equal(area.dataset.emulationState, 'ready');
	assert.equal(page.document.activeElement, area);
	assert.equal(page.title(), title('Lazy'));
});

test('layouts that cannot be loaded are said, and the layout in use stays', async () => {
	const page = loadTryPage({ framed: true });
	page.select('mine');
	page.select('lazy');
	page.scripts.at(-1).remove = () => {};
	page.scripts.at(-1).onerror();
	await page.settle();
	assert.equal(page.error(), 'no keys for Lazy');
	assert.equal(page.el('lt-layout').value, 'mine');
	assert.equal(page.status(), '');
	assert.equal(page.title(), title('Mine'));
	assert.equal(page.errors.length, 1);
	assert.match(String(page.errors[0][0]), /whole\.js did not load/);
	assert.deepEqual(page.sent, [chosen('mine')]);
	page.document.dispatch('i18n:applied');
	assert.equal(page.error(), 'no keys for Lazy');
	// Choosing again takes the message away and loads again.
	page.select('lazy');
	assert.equal(page.error(), null);
	assert.equal(page.scripts.length, 2);
});

test('a choice made while another loads wins over it', async () => {
	const page = loadTryPage({ framed: true });
	page.select('lazy');
	page.select('zulu');
	page.arrive('lazy', 'lazier');
	await page.settle();
	assert.equal(page.title(), title('Zulu'));
	assert.equal(page.el('lt-layout').value, 'zulu');
	assert.deepEqual(page.sent, [chosen('zulu')]);
});

test('a load that fails after another choice says nothing', async () => {
	const page = loadTryPage();
	page.select('lazy');
	page.select('zulu');
	page.scripts.at(-1).remove = () => {};
	page.scripts.at(-1).onerror();
	await page.settle();
	assert.equal(page.error(), null);
	assert.equal(page.title(), title('Zulu'));
	assert.equal(page.el('lt-layout').value, 'zulu');
});

test('the page refuses a library without Ergopti, an unknown origin and a second mount', () => {
	const without = library();
	without.layouts = without.layouts.filter((layout) => layout.id !== 'ergopti');
	assert.throws(() => loadTryPage({ data: without }), /the library has no ergopti layout/);
	const strange = library();
	strange.layouts[0].origin = 'elsewhere';
	assert.throws(() => loadTryPage({ data: strange }), /mine has the unknown origin elsewhere/);
	const page = loadTryPage();
	const { mount } = page.context.LAYOUT_TRY_PAGE;
	assert.throws(() => mount(page.root), /one fresh root/);
	assert.throws(() => mount(null), /one fresh root/);
});

test('mount() answers a choose() that keeps the list on the layout asked for', async () => {
	const page = loadTryPage();
	const root = page.newRoot();
	const { choose } = page.context.LAYOUT_TRY_PAGE.mount(root);
	const list = root.querySelector('#lt-layout');
	await assert.rejects(choose('dvorak'), /the library has no layout dvorak/);
	await choose('bepo');
	assert.equal(list.value, 'bepo');
	assert.equal(root.querySelector('#lt-board-title').textContent, title('Bépo'));
	const waiting = choose('lazy');
	assert.equal(list.value, 'lazy');
	page.arrive('lazy', 'lazier');
	await waiting;
	assert.equal(list.value, 'lazy');
});

test('a level the keyboard has no layer for is refused', () => {
	const before = (context) => (context.LAYOUT_KEYVIZ.LAYERS = []);
	assert.throws(() => loadTryPage({ before }), /no keyviz layer for the level base/);
});

test('a document still being read mounts once it is read', () => {
	const page = loadTryPage({ loading: true });
	assert.equal(page.el('lt-layout'), null);
	page.document.dispatch('DOMContentLoaded');
	assert.equal(page.el('lt-layout').value, 'ergopti');
});
