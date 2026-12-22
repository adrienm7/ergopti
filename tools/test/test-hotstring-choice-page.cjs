// tools/test/test-hotstring-choice-page.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Choice List Tests
 * DESCRIPTION:
 * Executes the choice list of the palette page (_shared/ui/hotstring_palette/
 * page/choice_list.js) with a small DOM: the rows keep the written order and hide the
 * search, the arrows move and wrap, Enter, Tab, a click or a bare digit answers
 * once with the row's id, a digit past the list or with a modifier does nothing,
 * Escape and a blur cancel, and the digit row of another layout is labelled by its
 * own characters. Its two texts exist in the 21 locales.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { miniPage } = require('./lib/mini-page.cjs');

const shared = require('../lib/repo-paths.cjs').abs('ergoptia.shared');
const page = path.join(shared, 'ui/hotstring_palette');
const read = (file) => fs.readFileSync(path.join(page, file), 'utf8');
const SESSION = 'hotstring-choice-1';
const DIGITS = ['1', '2', '3', '4', '5', '6', '7', '8', '9'];

/** Opens the list on `outputs` and answers the handles a case drives. */
function open(outputs, digits = DIGITS) {
	const { found, classes, listeners, sandbox } = miniPage(read('index.html'));
	const sent = [];
	vm.createContext(sandbox);
	vm.runInContext(read('page/choice_list.js'), sandbox);
	const list = sandbox.HotstringChoice.open(
		{ session: SESSION, entries: outputs.map((output, at) => ({ id: 'r' + (at + 1), output })) },
		{
			post: (message) => sent.push(JSON.parse(JSON.stringify(message))),
			text: (key) => key,
			digits: () => digits
		}
	);
	const press = (key, extra = {}) => {
		let prevented = false;
		listeners.keydown({ key, preventDefault: () => (prevented = true), ...extra });
		return prevented;
	};
	const rows = () => found.results.children;
	const active = () => rows().findIndex((row) => row.attributes['aria-selected'] === 'true');
	return { found, classes, listeners, sent, list, press, rows, active };
}
const choice = (id) => [{ session: SESSION, action: 'insert', id }];
const CANCELLED = [{ session: SESSION, action: 'cancel' }];

// The list: written order, no search, the focus on it, one line per result.
{
	const it = open(['Hello', 'Hi ‹password›', 'Hey ↵']);
	assert.deepEqual(
		it.rows().map((row) => row.children[0].text),
		['Hello', 'Hi ‹password›', 'Hey ↵']
	);
	for (const id of ['search', 'search-label', 'pills', 'btn-new'])
		assert.equal(it.found[id].hidden, true, `${id} belongs to the search`);
	assert.ok(it.classes.has('choosing'));
	assert.equal(it.found.focused, it.found.results, 'the list takes the keys');
	assert.equal(it.found.results.tabIndex, 0);
	assert.equal(it.found.results.attributes['aria-activedescendant'], 'result-0');
	assert.equal(it.found.title.text, 'hotstring_palette.choice.title');
	assert.equal(it.found.hint.attributes['data-i18n'], 'hotstring_palette.choice.hint');
	assert.equal(it.rows()[1].attributes['aria-keyshortcuts'], '2');
}

// The arrows move and wrap; Enter and Tab type the active row, once.
for (const key of ['Enter', 'Tab']) {
	const it = open(['a', 'b', 'c']);
	assert.ok(it.press('ArrowUp'), 'the arrow never scrolls the page');
	assert.equal(it.active(), 2, 'up from the first row wraps');
	it.press('ArrowDown');
	it.press('ArrowDown');
	assert.equal(it.active(), 1);
	it.press('End');
	assert.equal(it.active(), 2);
	it.press('Home');
	it.press('ArrowDown');
	assert.ok(it.press(key));
	it.press(key);
	it.listeners.blur();
	assert.deepEqual(it.sent, choice('r2'), `${key} answers once`);
}

// A bare digit types its row at once, from its physical key.
{
	const it = open(['a', 'b'], ['&', 'é', '"', "'", '(', '-', 'è', '_', 'ç']);
	assert.equal(it.rows()[1].children[1].text, 'é', 'the keycap shows the key of the layout');
	it.press('"', { code: 'Digit3' });
	assert.equal(it.press('2', { code: 'Digit2', ctrlKey: true }), false, 'a chord is not a choice');
	assert.deepEqual(it.sent, [], 'a digit past the list does nothing');
	it.press('é', { code: 'Digit2' });
	assert.deepEqual(it.sent, choice('r2'));
}

// Escape and leaving the window cancel; a letter does nothing; a click chooses.
{
	const escaped = open(['a', 'b']);
	assert.equal(escaped.press('x'), false);
	escaped.press('Escape', { isComposing: true });
	assert.deepEqual(escaped.sent, [], 'an input method keeps its Escape');
	escaped.press('Escape');
	assert.deepEqual(escaped.sent, CANCELLED);
	const left = open(['a', 'b']);
	left.listeners.blur();
	left.press('Enter');
	assert.deepEqual(left.sent, CANCELLED);
	const clicked = open(['a', 'b']);
	clicked.found.results.listeners.click({ target: clicked.rows()[1].children[0] });
	assert.deepEqual(clicked.sent, choice('r2'));
}

// Rows past the ninth have no digit.
{
	const it = open(Array.from({ length: 11 }, (_, at) => 'result ' + at));
	assert.equal(it.rows()[8].children.length, 2);
	assert.equal(it.rows()[9].children.length, 1);
	assert.equal(it.rows()[9].attributes['aria-keyshortcuts'], undefined);
}

// The page hands a choice over to the list and leaves its own keys alone.
{
	const script = read('page/host.js');
	assert.match(script, /message\.mode === 'choose'/);
	assert.ok(
		read('index.html').indexOf('src="page/choice_list.js"') <
			read('index.html').indexOf('src="page/host.js"'),
		'the list loads before the part that opens it'
	);
	const locales = path.join(shared, 'core/i18n/data/locales');
	const files = fs.readdirSync(locales).filter((name) => name.endsWith('.json'));
	assert.equal(files.length, 21);
	for (const file of files) {
		const strings = JSON.parse(fs.readFileSync(path.join(locales, file), 'utf8'));
		for (const key of ['title', 'hint'])
			assert.ok(strings['hotstring_palette.choice.' + key], `${file} has choice.${key}`);
	}
}

console.log('hotstring choice list: rows, keys, digits, one answer and the page hand-over hold');
