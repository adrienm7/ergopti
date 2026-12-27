// tools/test/test-mutation-palette-actions.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Palette Actions and New Form Tests
 * DESCRIPTION:
 * The actions menu of a result and the New form of the shipped hotstring
 * palette: when → opens the menu, what it shows, how its keys and a click
 * carry an action out, what the form is filled with, what it refuses and what
 * it sends once.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load, STRINGS, SESSION } = require('./support/mutation-palette-page.cjs');

/** A page already answered by its host. */
function opened(extra) {
	const it = load();
	it.open(extra);
	return it;
}
/** A page with the actions of its second result open. */
function menu() {
	const it = opened({ history: [] });
	it.key('ArrowDown');
	it.key('ArrowRight');
	const items = it.elements['action-list'].children;
	const at = () => items.indexOf(it.focused());
	const stops = () => items.map((item) => item.tabIndex);
	return { it, items, at, stops };
}

// ======================================
// ===== 1) When the menu opens =====
// ======================================

{
	const it = opened();
	it.type('cv');
	assert.equal(it.key('ArrowRight', { caret: 1 }), false, 'the caret moves inside the word');
	assert.equal(it.elements.actions.hidden, true);
	assert.equal(it.listKey('ArrowRight'), true, 'from the list the caret does not count');
	assert.equal(it.elements.actions.hidden, false);
}
{
	const it = opened();
	it.type('nothing like it');
	assert.equal(it.key('ArrowRight'), false, 'no result, no menu');
	assert.equal(it.listKey('ArrowRight'), false);
	assert.equal(it.elements.actions.hidden, true);
}
{
	const { it, items, at, stops } = menu();
	assert.equal(it.elements.actions.hidden, false);
	assert.equal(
		it.elements['actions-title'].text,
		STRINGS['hotstring_palette.actions_label'].replace('{1}', 'cv★')
	);
	assert.deepEqual(
		items.map((item) => [item.tag, item.attributes.role, item.text]),
		['insert', 'copy', 'edit', 'share'].map((action) => [
			'li',
			'menuitem',
			STRINGS['hotstring_palette.action.' + action]
		])
	);
	assert.equal(it.elements['action-list'].text, '', 'the menu holds its items only');
	assert.equal(at(), 0);
	assert.deepEqual(stops(), [0, -1, -1, -1], 'one item is in the tab order');
}

// ================================
// ===== 2) Keys of the menu =====
// ================================

{
	const { it, at, stops } = menu();
	assert.equal(it.menuKey('ArrowDown'), true);
	assert.equal(at(), 1);
	assert.deepEqual(stops(), [-1, 0, -1, -1]);
	it.menuKey('ArrowDown');
	it.menuKey('ArrowUp');
	assert.equal(at(), 1);
	it.menuKey('End');
	assert.equal(at(), 3);
	it.menuKey('ArrowDown');
	assert.equal(at(), 0, 'the arrows wrap');
	it.menuKey('ArrowUp');
	assert.equal(at(), 3);
	it.menuKey('Home');
	assert.equal(at(), 0);
	assert.equal(it.menuKey('x'), false, 'another key is left alone');
	assert.equal(it.menuKey('ArrowLeft'), true);
	assert.equal(it.elements.actions.hidden, true, '← closes the menu');
	assert.equal(it.focused(), it.elements.search);
	it.key('ArrowRight');
	assert.equal(it.focused(), it.elements['action-list'].children[0], 'it reopens on insert');
}
for (const name of ['Enter', ' ']) {
	const { it, items } = menu();
	assert.equal(it.menuKey(name, { target: items[2] }), true);
	assert.deepEqual(it.last(), {
		action: 'edit',
		session: SESSION,
		id: 's1',
		history: []
	});
}
{
	const { it, items } = menu();
	it.fire(it.elements['action-list'], 'click', { target: it.elements['action-list'] });
	assert.deepEqual(it.sent(), ['ready'], 'a click beside the items does nothing');
	it.fire(it.elements['action-list'], 'click', { target: items[3] });
	assert.equal(it.last().action, 'share');
	assert.equal(it.last().id, 's1');
}
{
	const { it } = menu();
	it.elements.results.focus();
	it.open({ notice: 'hotstring_palette.refused' });
	assert.equal(it.focused(), it.elements.results, 'a host answer leaves an open menu alone');
}

// ===============================
// ===== 3) The New form =====
// ===============================

/** Opens the form over a clipboard. */
function form(clipboard) {
	const it = opened({ clipboard });
	it.elements['create-trigger'].value = 'left over';
	it.fire(it.elements['btn-new'], 'click');
	const field = (name) => it.elements['create-' + name];
	const shown = () => [field('output').value, field('note').text];
	return { it, field, shown };
}
const CONCEALED = STRINGS['hotstring_palette.new.concealed'];
const FROM_CLIPBOARD = STRINGS['hotstring_palette.new.from_clipboard'];

assert.deepEqual(form(undefined).shown(), ['', ''], 'no clipboard: an empty form, no note');
assert.deepEqual(form({ text: '' }).shown(), ['', '']);
assert.deepEqual(form({ text: 'hello' }).shown(), ['hello', FROM_CLIPBOARD]);
assert.deepEqual(form({ text: 'secret', concealed: true }).shown(), ['', CONCEALED]);
{
	const { it, field } = form({ text: 'hello' });
	assert.equal(field('trigger').value, '', 'the trigger starts empty');
	assert.equal(it.elements.create.hidden, false);
	assert.equal(it.elements.results.hidden, true, 'the form takes the place of the results');
	assert.equal(it.focused(), field('trigger'));
	it.open({ notice: 'hotstring_palette.new.refused' });
	assert.equal(it.focused(), field('trigger'), 'a host answer leaves the form its focus');
	it.fire(field('cancel'), 'click');
	assert.equal(it.elements.create.hidden, true);
	assert.equal(it.elements.results.hidden, false);
	assert.equal(it.focused(), it.elements.search);
}
{
	const early = load();
	early.fire(early.elements['btn-new'], 'click');
	assert.equal(early.elements.create.hidden, true, 'nothing to fill it with yet');
	early.elements['create-trigger'].value = 'brb';
	early.elements['create-output'].value = 'back';
	early.fire(early.elements.create, 'submit');
	assert.deepEqual(early.sent(), ['ready']);
}

// =====================================
// ===== 4) Saving a hotstring =====
// =====================================

for (const [trigger, output, missing] of [
	['  ', 'text', 'create-trigger'],
	['', '', 'create-trigger'],
	['brb', ' \n ', 'create-output']
]) {
	const { it, field } = form(undefined);
	field('trigger').value = trigger;
	field('output').value = output;
	field('cancel').focus();
	assert.equal(it.fire(it.elements.create, 'submit'), true, 'the page never reloads');
	assert.deepEqual(it.sent(), ['ready'], 'nothing is created');
	assert.equal(it.elements.status.text, STRINGS['hotstring_palette.new.missing']);
	assert.equal(it.focused(), it.elements[missing], 'the missing field takes the focus');
}
{
	const { it, field } = form(undefined);
	field('trigger').value = ' brb ';
	field('output').value = 'be right back ';
	it.fire(it.elements.create, 'submit');
	it.fire(it.elements.create, 'submit');
	assert.deepEqual(it.sent().slice(1), [
		{
			action: 'create',
			session: SESSION,
			trigger: 'brb',
			output: 'be right back ',
			history: ['sig', 'cv']
		}
	]);
}

console.log('PASS hotstring palette actions and New form (menu, keys, clipboard, checks, once)');
