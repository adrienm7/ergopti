// tools/test/ui-pages/pages/hotstring_palette_once.test.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Palette Asked Once Test
 * DESCRIPTION:
 * One gesture asks the host for one thing, and the lines around the results say
 * what is there now.
 *
 * ROOT CAUSE ENCODED:
 * The host closes the palette after it answers. A second Enter before that, or
 * the loss of the focus the insertion itself causes, must not type a hotstring
 * twice nor cancel the one being typed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { load, SESSION, STRINGS } = require('../../support/mutation-palette-page.cjs');
const { createSuite } = require('../support/mutation-suite.cjs');

const { test, run } = createSuite('hotstring-palette-once');

/** A page the host answered. */
function opened(extra) {
	const it = load();
	it.open(extra);
	return it;
}
const actions = (it) => it.sent().map((message) => message.action || message);

test('an action of the menu is asked once, however often it is pressed', () => {
	const it = opened();
	it.key('ArrowRight');
	const [insert] = it.elements['action-list'].children;
	it.menuKey('Enter', { target: insert });
	it.menuKey('Enter', { target: insert });
	assert.deepEqual(actions(it), ['ready', 'insert']);
});

test('a pause is asked once', () => {
	const it = opened();
	it.type('pause 15');
	it.key('Enter');
	it.key('Enter');
	assert.deepEqual(actions(it), ['ready', 'pause']);
	assert.equal(it.last().minutes, 15);
});

test('nothing is asked before the host has answered', () => {
	const it = load();
	it.type('pause 15');
	it.key('Enter');
	it.type('sig');
	it.key('Enter');
	assert.deepEqual(actions(it), ['ready']);
	assert.equal(it.elements.status.textContent, '');
});

test('the window that loses the focus to an insertion cancels nothing', () => {
	const it = opened();
	it.key('Enter');
	it.fireWindow('blur');
	assert.deepEqual(actions(it), ['ready', 'insert']);
});

test('leaving is told once, with the session to end', () => {
	const it = opened();
	it.pageKey({ key: 'Escape' });
	it.fireWindow('blur');
	assert.deepEqual(actions(it), ['ready', 'cancel']);
	assert.equal(it.last().session, SESSION);
	const early = load();
	early.pageKey({ key: 'Escape' });
	assert.equal(early.last().session, '', 'no session yet');
});

test('the first category offered is the one Tab takes, and says so', () => {
	const it = opened();
	it.type('#');
	const [label, ...pills] = it.elements.pills.children;
	assert.equal(label.id, 'pills-label');
	assert.deepEqual(
		pills.map((pill) => [pill.type, pill.className, pill.textContent]),
		[
			['button', 'pill first', '#Magic key'],
			['button', 'pill', '#Personal']
		]
	);
	assert.equal(it.elements.pills.text, '', 'nothing beside them');
});

test('the status counts the results, and is quiet for a pause', () => {
	const it = opened();
	it.type('zzz');
	assert.equal(it.elements.status.textContent, STRINGS['hotstring_palette.no_match']);
	it.type('pause 15');
	assert.equal(it.elements.status.textContent, '');
});

test('neither the field nor the list points at a result that is gone', () => {
	const it = opened();
	const pointed = () =>
		['search', 'results'].map((id) => it.elements[id].getAttribute('aria-activedescendant'));
	it.type('sig');
	assert.deepEqual(pointed(), ['result-0', 'result-0']);
	it.type('zzz');
	assert.deepEqual(pointed(), [null, null]);
	assert.equal(it.elements.results.text, '', 'the list is empty');
});

test('fewer results keep one of them active', () => {
	const it = opened();
	it.key('PageDown');
	assert.equal(it.active(), 2);
	it.open({ entries: [{ id: 'only', trigger: 'one', output: '1', category: 'personal' }] });
	assert.equal(it.active(), 0);
});

test('the hint waits for the keys of the host', () => {
	const it = load();
	it.fireDocument('i18n:applied');
	assert.equal(it.elements.hint.textContent, '');
	it.open();
	assert.ok(it.elements.hint.textContent.includes('Ctrl+'));
});

const Search = vm.runInContext('HotstringPaletteSearch', load().sandbox);

test('a ligature and a barred letter are found by the letters they read like', () => {
	const read = { Œuvre: 'oeuvre', ÆTHER: 'aether', Straße: 'strasse', SØREN: 'soren' };
	for (const [text, folded] of Object.entries({ ...read, Łódź: 'lodz', Đặng: 'dang', ısı: 'isi' }))
		assert.equal(Search.fold(text), folded);
	assert.deepEqual([Search.fold(null), Search.fold(undefined), Search.fold(12)], ['', '', '12']);
});

test('a pause is read with its unit, from one minute, and nothing after it', () => {
	const minutes = (query) => Search.pauseMinutes(query, ['pause']);
	assert.deepEqual(['pause 1', 'pause 5m', 'pause 5min', 'pause 2h'].map(minutes), [1, 5, 5, 120]);
	assert.deepEqual(['pause 1440', 'pause 1441', 'pause 25h'].map(minutes), [1440, null, null]);
	for (const query of ['pause soon', 'pause 0', 'pause 15 please', 'pause', 'lunch 15'])
		assert.equal(minutes(query), null, query);
});

test('a trigger is remembered by its word, and the last twenty searches are kept', () => {
	assert.equal(Search.triggerWord(',Sig★ é-2'), 'sige2');
	const last = Array.from({ length: 21 }, (_, at) => `q${at}`).reduce(Search.remember, []);
	assert.deepEqual([last.length, last[0], last.at(-1)], [20, 'q20', 'q1']);
	assert.deepEqual(
		[...Search.remember(['a', '  ', 5], undefined)],
		['a'],
		'a damaged list is mended'
	);
	assert.deepEqual([...Search.remember(['a'], '')], ['a'], 'nothing typed is no search');
});

run();
