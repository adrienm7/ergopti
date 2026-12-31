// tools/test/test-mutation-small-dialogs-emulation.cjs

/**
 * ==============================================================================
 * MODULE: Emulated Layout Picker Behavior Tests
 * DESCRIPTION:
 * What the « Others… » layout picker draws for each row, what the search and
 * the keys do from the field and from the list, and what it posts: one choice
 * with its session, never a grayed one, and cancel.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { loadPage } = require('./support/small-dialogs-page.cjs');

const STRINGS = {
	'emulation_picker.current': 'In use',
	'emulation_picker.no_match': 'Nothing matches',
	'menu.layout.emulation_not_saved': 'Not saved'
};
const SESSION = 's1';
const CHOICES = [
	{ id: 'alpha', label: 'Ärgo' },
	{ id: 'bravo', label: 'Bravo', current: true },
	{ id: 'charlie', label: 'Charlie', disabled: true, reason: 'Save it again.' },
	{ id: 'delta_id', label: 'Delta' }
];

/** The picker, strings landed; `message` sends it a catalogue. */
function picker(globals) {
	const page = loadPage('emulation_picker', {
		bridge: 'emulation_picker_bridge',
		globals: { _i18n_strings: STRINGS, ...globals }
	});
	page.send = (fields) =>
		page.context.receiveEmulationPicker({ session: SESSION, choices: CHOICES, ...fields });
	return page;
}

/** A picker showing the catalogue. */
function open(fields, globals) {
	const page = picker(globals);
	page.send(fields);
	return page;
}

const rows = (page) => page.el('choices').children;
const selected = (page) =>
	rows(page)
		.filter((row) => row.getAttribute('aria-selected') === 'true')
		.map((row) => row.dataset.id);
const names = (page) => rows(page).map((row) => row.dataset.id);
const points = (page, id) => page.el(id).getAttribute('aria-activedescendant');
const key = (page, id, name, fields) => page.el(id).fire('keydown', { key: name, ...fields });

/** Types in the search field. */
function search(page, text) {
	page.el('search').value = text;
	page.el('search').fire('input');
}

test('before the catalogue lands the page says ready, offers nothing and posts no choice', () => {
	const page = picker();
	assert.deepEqual(page.messages, ['ready']);
	assert.equal(page.el('btn-choose').disabled, true);
	assert.equal(page.el('status').textContent, '');
	key(page, 'search', 'Enter');
	key(page, 'search', 'ArrowDown');
	assert.equal(rows(page).length, 0);
	page.el('btn-cancel').click();
	assert.deepEqual(page.messages, ['ready', { action: 'cancel', session: '' }]);
});

test('each row carries its name, state, reason and mark', () => {
	const page = open();
	const picture = rows(page).map((row) => ({
		id: row.id,
		role: row.getAttribute('role'),
		className: row.className,
		disabled: row.getAttribute('aria-disabled'),
		parts: row.children.map((part) => [
			part.tagName,
			part.className,
			part.dir,
			part.children.map((child) => [child.tagName, child.className, child.textContent]),
			part.textContent
		])
	}));
	assert.deepEqual(picture[0], {
		id: 'choice-0',
		role: 'option',
		className: '',
		disabled: null,
		parts: [['SPAN', 'name', 'auto', [], 'Ärgo']]
	});
	assert.deepEqual(picture[1], {
		id: 'choice-1',
		role: 'option',
		className: 'active',
		disabled: null,
		parts: [
			['SPAN', 'name', 'auto', [], 'Bravo'],
			['SPAN', 'current', '', [], 'In use']
		]
	});
	assert.deepEqual(picture[2], {
		id: 'choice-2',
		role: 'option',
		className: ' disabled',
		disabled: 'true',
		parts: [
			[
				'SPAN',
				'name',
				'auto',
				[
					['BR', '', ''],
					['SMALL', 'reason', 'Save it again.']
				],
				'CharlieSave it again.'
			]
		]
	});
});

test('a grayed row without a text reason, or a usable row with one, shows the name only', () => {
	const page = open({
		choices: [
			{ id: 'a', label: 'A', disabled: true, reason: 4 },
			{ id: 'b', label: 'B', reason: 'ignored' }
		]
	});
	assert.deepEqual(
		rows(page).map((row) => row.textContent),
		['A', 'B']
	);
});

test('strings that are not there yet show the key, and are drawn again when applied', () => {
	const page = open({}, { _i18n_strings: undefined });
	assert.equal(rows(page)[1].children[1].textContent, 'emulation_picker.current');
	page.context._i18n_strings = { 'emulation_picker.current': 'Utilisée' };
	page.document.fire('i18n:applied');
	assert.equal(rows(page)[1].children[1].textContent, 'Utilisée');
});

test('the choice in force starts active, the first one without any, and it is scrolled to', () => {
	const page = open();
	assert.deepEqual(selected(page), ['bravo']);
	assert.deepEqual(rows(page)[1].scrolls, [{ block: 'nearest' }]);
	assert.deepEqual(selected(open({ choices: [{ id: 'x', label: 'X' }] })), ['x']);
});

test('a list without scrolling support still draws', () => {
	const page = picker();
	const create = page.document.createElement;
	page.document.createElement = (tag) => Object.assign(create(tag), { scrollIntoView: undefined });
	page.send();
	assert.equal(rows(page).length, 4);
});

test('the search trims, ignores accents and case, and reads the name and the id', () => {
	const page = open();
	search(page, '  ARGO ');
	assert.deepEqual(names(page), ['alpha']);
	search(page, 'délta_ID');
	assert.deepEqual(names(page), ['delta_id']);
	search(page, 'zzz');
	assert.deepEqual(names(page), []);
	page.settle();
	assert.equal(page.el('status').textContent, 'Nothing matches');
	assert.equal(page.el('btn-choose').disabled, true);
	assert.equal(points(page, 'choices'), null);
	assert.equal(points(page, 'search'), null);
	search(page, '');
	assert.equal(page.el('status').textContent, '');
});

test('the list names the active choice at once; the field only once the user moved it', () => {
	const page = open();
	assert.equal(points(page, 'choices'), 'choice-1');
	assert.equal(points(page, 'search'), null);
	key(page, 'choices', 'ArrowDown');
	assert.equal(points(page, 'search'), null, 'the list arrows leave the field alone');
	key(page, 'search', 'ArrowUp');
	assert.equal(points(page, 'search'), 'choice-1');
	page.el('search').fire('focus');
	assert.equal(points(page, 'search'), null);
	key(page, 'choices', 'End');
	assert.equal(points(page, 'search'), null, 'End in the list leaves the field alone');
	key(page, 'search', 'PageUp');
	assert.equal(points(page, 'search'), 'choice-0');
	page.el('search').fire('focus');
	search(page, 'a');
	assert.equal(points(page, 'search'), 'choice-0');
});

test('arrows wrap both ways, page keys jump, and every navigation key is consumed', () => {
	const page = open();
	const go = (id, name) => {
		const event = key(page, id, name);
		assert.equal(event.defaultPrevented, true, name);
		return selected(page)[0];
	};
	assert.equal(go('search', 'ArrowDown'), 'charlie');
	assert.equal(go('search', 'ArrowDown'), 'delta_id');
	assert.equal(go('search', 'ArrowDown'), 'alpha');
	assert.equal(go('search', 'ArrowUp'), 'delta_id');
	assert.equal(go('search', 'PageUp'), 'alpha');
	assert.equal(go('search', 'PageDown'), 'delta_id');
	assert.equal(go('choices', 'Home'), 'alpha');
	assert.equal(go('choices', 'End'), 'delta_id');
});

test('Home and End stay the caret keys of the search field', () => {
	const page = open();
	for (const name of ['Home', 'End']) {
		const event = key(page, 'search', name);
		assert.equal(event.defaultPrevented, false, name);
		assert.deepEqual(selected(page), ['bravo'], name);
	}
});

test('keys during a composition, and letters, are left alone', () => {
	const page = open();
	for (const fields of [{ isComposing: true }, { keyCode: 229 }]) {
		const event = key(page, 'search', 'ArrowDown', fields);
		assert.equal(event.defaultPrevented, false);
	}
	assert.equal(key(page, 'search', 'a').defaultPrevented, false);
	assert.deepEqual(selected(page), ['bravo']);
});

test('arrows with nothing to choose from leave the next catalogue at its first row', () => {
	const page = picker();
	page.send({ choices: [] });
	assert.equal(key(page, 'search', 'ArrowDown').defaultPrevented, true);
	page.send();
	assert.deepEqual(selected(page), ['alpha']);
});

test('Enter from the field or the list, and Space on the list only, choose the active row', () => {
	for (const [id, name] of [
		['search', 'Enter'],
		['choices', 'Enter'],
		['choices', ' ']
	]) {
		const page = open();
		assert.equal(key(page, id, name).defaultPrevented, true);
		assert.deepEqual(page.messages.at(-1), { action: 'choose', session: SESSION, id: 'bravo' });
		assert.equal(page.el('btn-choose').disabled, true, 'no second choice while one is sent');
	}
	const page = open();
	assert.equal(key(page, 'search', ' ').defaultPrevented, false);
	assert.deepEqual(page.messages, ['ready']);
});

test('the button and a click on a row choose it, a click elsewhere does nothing', () => {
	const page = open();
	page.el('btn-choose').click();
	assert.deepEqual(page.messages.at(-1), { action: 'choose', session: SESSION, id: 'bravo' });
	const clicked = open();
	const main = clicked.document.querySelector('main');
	main.fire('click', { target: main });
	assert.deepEqual(clicked.messages, ['ready']);
	main.fire('click', { target: rows(clicked)[3].children[0] });
	assert.deepEqual(clicked.messages.at(-1), {
		action: 'choose',
		session: SESSION,
		id: 'delta_id'
	});
});

test('a grayed row is never posted', () => {
	const page = open();
	key(page, 'search', 'ArrowDown');
	assert.equal(page.el('btn-choose').disabled, true);
	key(page, 'search', 'Enter');
	assert.deepEqual(page.messages, ['ready']);
});

test('a refusal of this session re-enables the choice and says so, another session is ignored', () => {
	const page = open();
	key(page, 'search', 'Enter');
	page.context.receiveEmulationPicker({ session: 'other', choices: [], refused: true });
	assert.equal(rows(page).length, 4);
	assert.equal(page.el('status').textContent, '');
	page.send({ refused: true });
	assert.equal(page.el('status').textContent, 'Not saved');
	assert.deepEqual(selected(page), ['bravo']);
	assert.equal(page.el('btn-choose').disabled, false);
});

test('a later catalogue keeps the active row and gives the keyboard back to the search', () => {
	const page = open();
	key(page, 'search', 'ArrowDown');
	page.document.activeElement = page.document.body;
	page.send();
	assert.deepEqual(selected(page), ['charlie']);
	assert.equal(page.document.activeElement, page.el('search'));
});

test('a malformed catalogue is ignored', () => {
	for (const bad of [
		null,
		{},
		{ session: 3, choices: [] },
		{ session: SESSION, choices: {} },
		{ choices: [] }
	]) {
		const page = picker();
		page.context.receiveEmulationPicker(bad);
		assert.equal(page.el('btn-choose').disabled, true);
		assert.equal(page.el('status').textContent, '', JSON.stringify(bad));
		assert.equal(page.document.activeElement, page.document.body);
		page.send();
		assert.equal(rows(page).length, 4, 'and the real one still lands');
	}
});

test('the Linux host response is decoded for this bridge only', () => {
	const page = picker();
	const payload = encodeURIComponent(JSON.stringify({ session: SESSION, choices: CHOICES }));
	page.context.__hostBridgeResponse('another_bridge', false, payload);
	assert.equal(rows(page).length, 0);
	page.context.__hostBridgeResponse('emulation_picker_bridge', false, payload);
	assert.equal(rows(page).length, 4);
});

test('Escape clears the search, then cancels; a composition keeps its own', () => {
	const page = open();
	search(page, 'del');
	for (const fields of [{ isComposing: true }, { keyCode: 229 }])
		page.document.fire('keydown', { key: 'Escape', ...fields });
	page.document.fire('keydown', { key: 'x' });
	assert.equal(page.el('search').value, 'del');
	assert.deepEqual(page.messages, ['ready']);
	assert.equal(page.document.fire('keydown', { key: 'Escape' }).defaultPrevented, true);
	assert.equal(page.el('search').value, '');
	assert.equal(rows(page).length, 4);
	assert.deepEqual(selected(page), ['alpha']);
	page.document.fire('keydown', { key: 'Escape' });
	assert.deepEqual(page.messages, ['ready', { action: 'cancel', session: SESSION }]);
});

test('every row says whether it is selected, and the list holds the rows only', () => {
	const page = open();
	assert.deepEqual(
		rows(page).map((row) => row.getAttribute('aria-selected')),
		['false', 'true', 'false', 'false']
	);
	const list = page.el('choices');
	assert.equal(list.textContent, list.children.map((row) => row.textContent).join(''));
});

test('a catalogue without a layout in force starts on its first row', () => {
	const choices = [
		{ id: 'x', label: 'X' },
		{ id: 'y', label: 'Y' }
	];
	assert.deepEqual(selected(open({ choices })), ['x']);
});

test('a shorter catalogue moves the active row to the new last one', () => {
	const page = open();
	key(page, 'choices', 'End');
	page.send({ choices: CHOICES.slice(0, 3) });
	assert.deepEqual(selected(page), ['charlie']);
});

test('Enter with nothing matching posts nothing', () => {
	const page = open();
	search(page, 'zzz');
	key(page, 'search', 'Enter');
	assert.deepEqual(page.messages, ['ready']);
});
