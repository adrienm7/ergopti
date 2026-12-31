// tools/test/ui-pages/pages/learned-words-page.test.cjs

/**
 * ==============================================================================
 * MODULE: Learned Words Page Behavior
 * DESCRIPTION:
 * What the page of the learned words (common/ui/learned_words/) draws from the
 * host's state, and every message it posts: its real index.html and script in one
 * vm context, with a recording host.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { test } = require('node:test');
const { shared } = require('../../../lib/paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');
const { loadSearchStatus } = require('../../support/search-status-page.cjs');
const { Document, dispatch, plain } = require('../support/mutation-user-workflows-document.cjs');

const readUi = (name) => fs.readFileSync(shared('ui', ...name.split('/')), 'utf8');
const STRINGS = {
	'learned_words.count': 'words: {count}',
	'learned_words.no_match': 'nothing has {word}',
	'learned_words.forget': 'forget {word}',
	'learned_words.added': '{word} added',
	'learned_words.forgotten': '{word} forgotten',
	'learned_words.short': 'at least {count}',
	'learned_words.long': 'at most {count}',
	'learned_words.never_count': 'never: {count}',
	'learned_words.banned': '{word} banned',
	'learned_words.allow': 'propose {word}',
	'learned_words.imported_added': 'added: {count}',
	'learned_words.imported_known': 'known: {count}'
};
const WORDS = [
	{ word: 'zorblax', times: 12 },
	{ word: 'Été', times: 5 },
	{ word: 'wibbly', times: 2 }
];

/** @returns {object} The page, up to its « ready » message. */
function loadPage() {
	const document = new Document(readUi('learned_words/index.html'));
	Object.defineProperty(document, 'activeElement', {
		get() {
			return this.focused && this.focused.isConnected ? this.focused : null;
		}
	});
	const messages = [];
	const timers = [];
	const sandbox = withMutant({
		document,
		setTimeout: (callback, delay) => timers.push([callback, delay]),
		webkit: {
			messageHandlers: {
				learned_words_bridge: { postMessage: (message) => messages.push(plain(message)) }
			}
		},
		_i18n_strings: STRINGS
	});
	sandbox.window = sandbox;
	const context = vm.createContext(sandbox);
	const endPauses = loadSearchStatus(context);
	for (const file of ['host_bridge.js', 'learned_words/script.js'])
		vm.runInContext(readUi(file), context, { filename: file });
	const byId = (id) => document.getElementById(id);
	const page = {
		document,
		timers,
		endPauses,
		byId,
		take: () => messages.splice(0),
		receive(extra) {
			sandbox.receiveLearnedWords({
				session: 's1',
				state: 'kept',
				learning: true,
				shortest: 3,
				longest: 40,
				words: WORDS,
				never: [],
				...extra
			});
			return page;
		},
		click: (id) => dispatch(byId(id), 'click'),
		type(id, value) {
			byId(id).value = value;
			dispatch(byId(id), 'input');
		},
		buttons: () => byId('list').querySelectorAll('button'),
		lines: () => byId('list').children.map((line) => line.children.map((cell) => cell.textContent)),
		hidden: (...ids) => ids.map((id) => byId(id).hidden)
	};
	return page;
}

/** @returns {object} The page once the host answered. */
function openPage(extra) {
	const page = loadPage();
	page.take();
	return page.receive(extra);
}

test('the page says it is ready, and closes even before the host answers', () => {
	const page = loadPage();
	assert.deepEqual(page.take(), ['ready']);
	page.byId('word').value = 'zorblax';
	dispatch(page.byId('adding'), 'submit');
	assert.deepEqual(page.take(), []);
	page.click('close');
	assert.deepEqual(page.take(), [{ action: 'cancel', session: '' }]);
});

test('every word is listed with its times and its own button', () => {
	const page = openPage();
	assert.deepEqual(page.lines(), [
		['zorblax', '12', 'forget zorblax'],
		['Été', '5', 'forget Été'],
		['wibbly', '2', 'forget wibbly']
	]);
	assert.equal(page.byId('count').textContent, 'words: 3');
	assert.deepEqual(page.hidden('state', 'empty', 'words', 'more', 'confirm'), [
		true,
		true,
		false,
		true,
		true
	]);
});

test('the search ignores accents and case, and says when nothing matches', () => {
	const page = openPage();
	page.type('search', ' ETE ');
	assert.deepEqual(
		page.lines().map(([word]) => word),
		['Été']
	);
	page.type('search', 'q');
	assert.equal(page.byId('empty').textContent, 'nothing has q');
	assert.deepEqual(page.hidden('empty', 'words'), [false, true]);
});

test('a word added empties its field; one refused stays to be corrected, with the limit', () => {
	const page = openPage();
	page.byId('word').value = ' zo ';
	dispatch(page.byId('adding'), 'submit');
	assert.deepEqual(page.take(), [{ session: 's1', action: 'add', word: 'zo' }]);
	page.receive({ notice: 'short', word: 'zo' });
	assert.equal(page.byId('status').textContent, 'at least 3');
	assert.equal(page.byId('word').value, ' zo ');
	page.receive({ notice: 'long' });
	assert.equal(page.byId('status').textContent, 'at most 40');
	page.receive({ notice: 'added', word: 'zorblax' });
	assert.equal(page.byId('status').textContent, 'zorblax added');
	assert.equal(page.byId('word').value, '');
});

test('forgetting a word leaves the focus on the next one, then on the search', () => {
	const page = openPage();
	page.buttons()[2].focus();
	dispatch(page.buttons()[2], 'click');
	assert.deepEqual(page.take(), [{ session: 's1', action: 'forget', word: 'wibbly' }]);
	page.receive({ words: WORDS.slice(0, 2), notice: 'forgotten', word: 'wibbly' });
	assert.equal(page.document.activeElement.textContent, 'forget Été');
	assert.equal(page.byId('status').textContent, 'wibbly forgotten');
	page.receive({ words: [] });
	assert.equal(page.document.activeElement.id, 'search');
});

test('everything is forgotten only once confirmed, and Escape steps back first', () => {
	const page = openPage();
	page.click('forget-all');
	assert.deepEqual(page.take(), []);
	assert.equal(page.document.activeElement.id, 'keep');
	dispatch(page.document, 'keydown', { key: 'Escape' });
	assert.deepEqual([page.byId('confirm').hidden, page.take()], [true, []]);
	page.click('forget-all');
	page.click('keep');
	assert.equal(page.document.activeElement.id, 'forget-all');
	page.click('forget-all');
	page.click('erase');
	assert.deepEqual(page.take(), [{ session: 's1', action: 'forget_all' }]);
	assert.equal(page.byId('confirm').hidden, true);
	dispatch(page.document, 'keydown', { key: 'Escape', isComposing: true });
	assert.deepEqual(page.take(), []);
	dispatch(page.document, 'keydown', { key: 'Escape' });
	assert.deepEqual(page.take(), [{ action: 'cancel', session: 's1' }]);
});

test('the page says when nothing is learned, and what is wrong with the file', () => {
	const page = openPage({ learning: false, words: [] });
	assert.equal(page.byId('state').textContent, 'learned_words.learning_off');
	assert.equal(page.byId('empty').textContent, 'learned_words.empty');
	assert.deepEqual([page.byId('export').disabled, page.byId('forget-all').disabled], [true, true]);
	page.receive({ state: 'unreadable', words: [] });
	assert.equal(page.byId('state').textContent, 'learned_words.unreadable');
	assert.equal(page.byId('forget-all').disabled, false);
	page.receive({ state: 'session_only' });
	assert.equal(page.byId('state').textContent, 'learned_words.session_only');
});

test('words still being read are asked for again', () => {
	const page = openPage({ state: 'loading', words: [] });
	assert.equal(page.byId('empty').hidden, true);
	assert.equal(page.timers.length, 1);
	page.timers[0][0]();
	assert.deepEqual(page.take(), ['ready']);
	page.receive();
	assert.equal(page.timers.length, 1);
});

test('a long list comes a page at a time, the focus on the first new word', () => {
	const words = Array.from({ length: 150 }, (_, index) => ({ word: `word${index}`, times: 2 }));
	const page = openPage({ words });
	assert.deepEqual([page.lines().length, page.byId('more').hidden], [100, false]);
	page.click('more');
	assert.deepEqual([page.lines().length, page.byId('more').hidden], [150, true]);
	assert.equal(page.document.activeElement.textContent, 'forget word100');
});

test('a state of another session changes nothing, and the export only asks', () => {
	const page = openPage();
	page.receive({ session: 's2', words: [] });
	assert.equal(page.lines().length, 3);
	page.click('export');
	assert.deepEqual(page.take(), [{ session: 's1', action: 'export' }]);
});

test('a file is asked for, and only what it brought is told', () => {
	const page = openPage();
	page.click('import');
	assert.deepEqual(page.take(), [{ session: 's1', action: 'import' }]);
	page.receive({
		notice: 'imported',
		brought: { added: 12, raised: 0, never: 0, known: 3, refused: 0, full: 0 }
	});
	assert.equal(page.byId('status').textContent, 'added: 12 · known: 3');
	page.receive({ notice: 'import_newer' });
	assert.equal(page.byId('status').textContent, 'learned_words.import_newer');
	page.receive({ state: 'loading' });
	assert.equal(page.byId('import').disabled, true);
});

test('a search says its counts in a status line, once the typing stops', () => {
	const page = openPage({ never: ['truc'] });
	const found = page.byId('found');
	page.type('search', 'wib');
	assert.equal(found.textContent, '', 'said now, the field that takes the focus would hide it');
	assert.equal(page.endPauses(), 1);
	assert.equal(found.textContent, 'words: 1');
	page.type('search', 'truc');
	page.endPauses();
	assert.equal(found.textContent, 'words: 0 · never: 1');
	page.receive();
	assert.equal(page.endPauses(), 0, 'a change of the host has its own notice');
	const silenced = (
		readUi('learned_words/index.html').match(/<[^>]*aria-live[^>]*>/g) || []
	).filter((tag) => !/role="(status|alert|log)"/.test(tag));
	assert.deepEqual(silenced, [], 'Orca drops what a live heading says when anything else changes');
});

test('the words never proposed have their list, searched too, and a way back', () => {
	const page = openPage();
	assert.equal(page.byId('never').hidden, true);
	page.receive({ words: [], never: ['machin', 'truc'] });
	const never = () => page.byId('never-list').querySelectorAll('button');
	assert.deepEqual(
		[page.byId('never').hidden, page.byId('never-count').textContent, page.byId('export').disabled],
		[false, 'never: 2', false]
	);
	page.type('search', 'truc');
	assert.equal(page.byId('never-count').textContent, 'never: 1');
	page.type('search', '');
	never()[1].focus();
	dispatch(never()[1], 'click');
	assert.deepEqual(page.take(), [{ session: 's1', action: 'allow', word: 'truc' }]);
	page.receive({ words: [], never: ['machin'], notice: 'allowed', word: 'truc' });
	assert.equal(page.document.activeElement.textContent, 'propose machin');
});

test('the word typed can be banned as it can be added, and the field empties once it is', () => {
	const page = openPage();
	page.byId('word').value = ' machin ';
	page.click('ban');
	assert.deepEqual(page.take(), [{ session: 's1', action: 'ban', word: 'machin' }]);
	assert.equal(page.document.activeElement.id, 'word');
	page.receive({ notice: 'banned', word: 'machin', never: ['machin'] });
	assert.deepEqual(
		[page.byId('status').textContent, page.byId('word').value],
		['machin banned', '']
	);
});
