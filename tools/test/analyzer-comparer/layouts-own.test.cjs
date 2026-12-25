// tools/test/analyzer-comparer/layouts-own.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Own Layouts
 * DESCRIPTION:
 * The user's own layouts in the list: rename, duplicate, remove and undo, kept
 * in this browser or in the host's store, and what a refused save says.
 *
 * FEATURES & RATIONALE:
 * 1. The saved conveniences and the store's calls are the proof of what is
 *    kept, the published ranking that of what is compared.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, strings, dom } = require('../lib/comparer-mount.cjs');
const helpers = require('./layouts-helpers.cjs');

const { say, trim, layout, keepImported, names, item, box, ranking, run } = helpers;
const UNEXPECTED = strings('en')['common.reason.unexpected'];
const VERBS = ['rename', 'duplicate', 'remove'];

const action = (page, id, verb) => page.one(`button[data-mine="${verb}"][data-layout="${id}"]`);
const press = (page, id, verb) => page.press(action(page, id, verb));
const status = (page) => page.$('la-mine-status');
const field = (page) => page.document.getElementById('la-rename-field');
const imported = (page) => page.saved().imported.map((entry) => [entry.id, entry.name]);

/** What console.error receives while a scenario runs. */
function catchErrors() {
	const errors = [];
	const original = console.error;
	console.error = (...args) => errors.push(args);
	return { errors, restore: () => (console.error = original) };
}

/** What an own layout offers beside its box. */
async function actionsShape({ page }) {
	const one = item(page, 'One');
	assert.equal(one.className, 'la-layout-item la-picked la-own');
	const actions = one.querySelector('.la-mine-actions');
	assert.equal(actions.querySelector('b').textContent, say('mine.badge'));
	assert.equal(actions.querySelector('b').className, 'la-mine-badge');
	const buttons = actions.querySelectorAll('button');
	assert.deepEqual(
		buttons.map((b) => [b.type, b.className, b.textContent, b.getAttribute('aria-label')]),
		VERBS.map((verb) => [
			'button',
			`la-mine-button la-mine-${verb}`,
			say(`mine.${verb}`),
			say(`mine.${verb}_named`, { name: 'One' })
		])
	);
	const icons = buttons.map((button) => button.querySelector('svg'));
	assert.deepEqual(
		icons.map((svg) =>
			['viewBox', 'class', 'aria-hidden', 'focusable'].map((name) => svg.getAttribute(name))
		),
		VERBS.map((verb) => ['0 0 24 24', `la-mine-icon la-mine-icon-${verb}`, 'true', 'false'])
	);
	assert.equal(icons[0].namespaceURI, 'http://www.w3.org/2000/svg');
	const drawn = icons.map((svg) => {
		assert.equal(svg.firstElementChild.localName, 'path');
		assert.equal(svg.firstElementChild.namespaceURI, svg.namespaceURI);
		return svg.firstElementChild.getAttribute('d');
	});
	assert.equal(new Set(drawn.filter(Boolean)).size, VERBS.length);
}

/** Opens the name field of a layout. */
async function openRename(page, id) {
	await press(page, id, 'rename');
	return page.$('la-rename-field');
}

/** Submits the open form with a name. */
async function submit(page, name) {
	page.$('la-rename-field').value = name;
	const event = new dom.Event('submit', { bubbles: true, cancelable: true });
	page.one('form.la-rename').dispatchEvent(event);
	await page.settle();
	assert.equal(event.defaultPrevented, true);
}

/** The name field: what it says, and the two ways out without a change. */
async function renameForm({ page }) {
	const open = await openRename(page, 'user_one');
	assert.equal(page.document.activeElement, open);
	assert.equal(open.value, 'One');
	assert.equal(open.className, 'la-rename-input');
	assert.equal(open.getAttribute('aria-label'), say('mine.name_label', { name: 'One' }));
	assert.equal(open.getAttribute('aria-describedby'), 'la-mine-status');
	const buttons = page.all('form.la-rename button');
	assert.deepEqual(
		buttons.map((b) => [b.type, b.className, b.textContent]),
		[
			['submit', 'la-mine-button', say('mine.save')],
			['button', 'la-mine-button', say('mine.cancel')]
		]
	);
	assert.equal(page.all('button[data-layout="user_one"]').length, 0);
	await page.press(buttons[1]);
	assert.equal(field(page), null);
	assert.equal(page.document.activeElement, action(page, 'user_one', 'rename'));

	const again = await openRename(page, 'user_one');
	const key = async (name) => {
		const event = new dom.Event('keydown', { bubbles: true, cancelable: true, key: name });
		again.dispatchEvent(event);
		await page.settle();
		return event.defaultPrevented;
	};
	assert.equal(await key('a'), false);
	assert.equal(field(page), again);
	assert.equal(await key('Escape'), true);
	assert.equal(field(page), null);
	assert.equal(page.document.activeElement, action(page, 'user_one', 'rename'));
}

/** A submitted name: the same, an empty one, then a new one. */
async function renaming({ page, seen }) {
	await openRename(page, 'user_one');
	// The same name: closed, nothing said.
	await submit(page, 'One');
	assert.equal(field(page), null);
	assert.equal(status(page).hidden, true);

	const open = await openRename(page, 'user_one');
	page.one('form.la-rename button').focus();
	await submit(page, '   ');
	assert.equal(field(page), open);
	assert.equal(page.document.activeElement, open);
	assert.equal(status(page).hidden, false);
	assert.equal(status(page).className, 'la-mine-status la-error');
	assert.equal(status(page).textContent, say('mine.name_empty'));

	await submit(page, '  First  ');
	assert.equal(field(page), null);
	assert.equal(status(page).className, 'la-mine-status la-ok');
	assert.equal(status(page).textContent, say('mine.renamed', { before: 'One', name: 'First' }));
	assert.deepEqual(imported(page), [
		['user_one', 'First'],
		['user_two', 'Two']
	]);
	assert.ok(names(page).includes('First'));
	assert.ok(seen.names.includes('First'));
	assert.equal(page.document.activeElement, action(page, 'user_one', 'rename'));
}

/** Copies are numbered, kept, ticked and ranked. */
async function copies({ page, seen }) {
	await press(page, 'user_two', 'duplicate');
	assert.equal(status(page).textContent, say('mine.duplicated', { name: 'Two (copy)' }));
	assert.equal(status(page).className, 'la-mine-status la-ok');
	await press(page, 'user_two', 'duplicate');
	await press(page, 'user_two', 'duplicate');
	assert.deepEqual(imported(page).slice(1), [
		['user_two', 'Two'],
		['user_two_copy', 'Two (copy)'],
		['user_two_copy_2', 'Two (copy)'],
		['user_two_copy_3', 'Two (copy)']
	]);
	const kept = page.saved().imported;
	assert.deepEqual(kept[2].rows, kept[1].rows);
	assert.ok(page.saved().selected.includes('user_two_copy'));
	assert.ok(seen.ids.includes('user_two_copy'));
	assert.equal(box(page, 'Two (copy)').checked, true);
	assert.ok(action(page, 'user_two_copy', 'rename'));
}

/** Removing the first of the list kept, ticked and « + ». */
async function removal({ page, seen }) {
	await press(page, 'user_one', 'remove');
	assert.ok(!names(page).includes('First'));
	assert.ok(!seen.ids.includes('user_one'));
	assert.deepEqual(
		imported(page).map(([id]) => id),
		['user_two', 'user_two_copy', 'user_two_copy_2', 'user_two_copy_3']
	);
	assert.ok(!page.saved().selected.includes('user_one'));
	assert.deepEqual(page.saved().plus, []);
	const removed = say('mine.removed', { name: 'First' });
	assert.equal(status(page).textContent, `${removed} ${say('undo.button')}`);
	const undo = status(page).querySelector('button');
	assert.equal(undo.type, 'button');
	assert.equal(undo.className, 'la-mine-undo');
	assert.equal(page.document.activeElement, undo);
	undo.click();
	assert.equal(undo.disabled, true);
	await page.settle();
	assert.equal(status(page).textContent, say('mine.restored', { name: 'First' }));
	assert.equal(status(page).className, 'la-mine-status la-ok');
	assert.equal(status(page).querySelector('button'), null);
	assert.equal(box(page, 'First').checked, true);
	assert.ok(action(page, 'user_one', 'rename'));
	assert.ok(seen.ids.includes('user_one'));
	assert.ok(imported(page).some(([id]) => id === 'user_one'));
	assert.ok(page.saved().selected.includes('user_one'));
	// The removal let go of its place in detail: « Undo » does not put it back there.
	assert.notEqual(page.$('la-frame-main').value, 'user_one');
}

/** The layout compared with is let go by its removal. */
async function removedComparison({ page }) {
	await page.choose('la-frame-comp', 'user_two_copy');
	assert.equal(page.$('la-frame-comp').value, 'user_two_copy');
	await press(page, 'user_two_copy', 'remove');
	await page.press(status(page).querySelector('button'));
	assert.notEqual(page.$('la-frame-comp').value, 'user_two_copy');
}

/** What « Undo » brings back, and what stays free after a removal. */
async function afterRemoval({ page }) {
	// An unticked one comes back unticked.
	await page.press(box(page, 'First'));
	await press(page, 'user_one', 'remove');
	await page.press(status(page).querySelector('button'));
	assert.equal(box(page, 'First').checked, false);
	assert.ok(!page.saved().selected.includes('user_one'));
	// Renaming what came back still works on the same entry.
	await openRename(page, 'user_one');
	await submit(page, 'Back');
	assert.equal(imported(page).filter(([id]) => id === 'user_one').length, 1);
	assert.ok(names(page).includes('Back'));

	// A removed id is free again, and no longer one the user keeps.
	await press(page, 'user_two_copy', 'remove');
	await press(page, 'user_two', 'duplicate');
	assert.ok(imported(page).some(([id]) => id === 'user_two_copy'));
	await press(page, 'user_two_copy', 'remove');
	page.comparer.addLayouts([layout('user_two_copy', 'Visitor')]);
	await page.settle();
	assert.equal(item(page, 'Visitor').querySelector('.la-mine-actions'), null);
}

async function inBrowser() {
	const page = await mount({
		saved: { selected: ['user_one', 'qwerty'], plus: ['user_one'] },
		search: '?details=user_one&versus=user_one',
		before: (fresh) => {
			trim();
			keepImported(fresh, [layout('user_one', 'One'), layout('user_two', 'Two')]);
		}
	});
	const caught = catchErrors();
	const context = { page, seen: ranking(page) };
	for (const step of [
		actionsShape,
		renameForm,
		renaming,
		copies,
		removal,
		removedComparison,
		afterRemoval
	])
		await step(context);
	assert.deepEqual(caught.errors, []);
	caught.restore();
}

/** A host store that records its calls and refuses when told. */
function hostStore() {
	const store = {
		calls: [],
		refusal: new Error('disk full'),
		fail: { save: false, remove: false }
	};
	store.contract = {
		list: () => Promise.resolve([layout('user_one', 'One')]),
		save: async (value) => {
			store.calls.push(['save', value.id, value.name]);
			if (store.fail.save) throw store.refusal;
		},
		remove: async (id) => {
			store.calls.push(['remove', id]);
			if (store.fail.remove) throw store.refusal;
		}
	};
	return store;
}

/** The refusal in words, and its English detail for the console. */
function assertFailed({ page, store, errors }, label) {
	const failed = say('mine.failed', { reason: UNEXPECTED });
	assert.equal(status(page).textContent, failed, label);
	assert.equal(status(page).className, 'la-mine-status la-error', label);
	assert.deepEqual(errors.splice(0), [[store.refusal]], label);
}

/** A refused rename, copy or removal changes nothing. */
async function refusals(context) {
	const { page, store, seen } = context;
	store.fail.save = true;
	const open = await openRename(page, 'user_one');
	open.value = 'New';
	page.one('form.la-rename button').focus();
	await page.fire(page.one('form.la-rename'), 'submit');
	assertFailed(context, 'rename');
	assert.equal(page.$('la-rename-field'), open);
	assert.equal(page.document.activeElement, open);
	await page.press(page.all('form.la-rename button')[1]);
	assert.deepEqual(
		names(page),
		names(page).filter((name) => name !== 'New')
	);
	assert.ok(names(page).includes('One'));

	await press(page, 'user_one', 'duplicate');
	assertFailed(context, 'duplicate');
	assert.equal(names(page).includes('One (copy)'), false);
	assert.deepEqual(seen.ids, ['user_one']);

	store.fail.save = false;
	store.fail.remove = true;
	await press(page, 'user_one', 'remove');
	assertFailed(context, 'remove');
	assert.ok(names(page).includes('One'));
	assert.equal(status(page).querySelector('button'), null);
	store.fail.remove = false;
}

/** The host's store keeps them, not this browser; a refused « Undo » too. */
async function kept(context) {
	const { page, store } = context;
	store.calls.length = 0;
	await press(page, 'user_one', 'duplicate');
	await press(page, 'user_one', 'remove');
	assert.deepEqual(store.calls, [
		['save', 'user_one_copy', 'One (copy)'],
		['remove', 'user_one']
	]);
	assert.deepEqual(page.saved().imported, []);

	store.fail.save = true;
	await page.press(status(page).querySelector('button'));
	assertFailed(context, 'undo');
	assert.equal(names(page).includes('One'), false);
}

async function inStore() {
	const store = hostStore();
	const page = await mount({
		saved: { selected: ['user_one'] },
		before: () => {
			trim();
			globalThis.LAYOUT_ANALYSIS_HOST.store = store.contract;
		}
	});
	const caught = catchErrors();
	const context = { page, store, errors: caught.errors, seen: ranking(page) };
	await refusals(context);
	await kept(context);
	caught.restore();
}

run('layouts-own', [inBrowser, inStore]);
