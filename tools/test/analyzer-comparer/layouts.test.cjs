// tools/test/analyzer-comparer/layouts.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Layout List
 * DESCRIPTION:
 * The « Layouts » sheet, driven as a reader does: the search and its filters,
 * the alphabetical list and its letter index, the ticks and the « + » twins,
 * and the user's own layouts (rename, duplicate, remove, undo), kept in this
 * browser or in the host's store.
 *
 * FEATURES & RATIONALE:
 * 1. The library is cut to a few layouts: the list's behaviour is under test,
 *    and a mount of the whole library costs a second more.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, strings, read, corpusOf, dom } = require('../lib/comparer-mount.cjs');

const EN = strings('en');
const say = (key, values = {}) =>
	EN[`layout_analysis.${key}`].replace(/\{(\w+)\}/g, (all, name) => String(values[name]));
const UNEXPECTED = EN['common.reason.unexpected'];

const KEPT = ['bepo', 'ergol', 'ergopti', 'qwerty', 'azerty', 'colemak'];

/** Cuts the generated library before the page reads it. */
function trim() {
	const data = read('LAYOUT_ANALYSIS_DATA');
	data.layouts = data.layouts.filter((layout) => KEPT.includes(layout.id));
}

/** A layout in the library shape, on QWERTY's keys. */
function layout(id, name, more = {}) {
	const qwerty = read('LAYOUT_ANALYSIS')
		.libraryLayouts()
		.find((entry) => entry.id === 'qwerty');
	return { id, name, rows: JSON.parse(JSON.stringify(qwerty.rows)), ...more };
}

const names = (page) => page.all('.la-layout-name').map((node) => node.textContent);
const item = (page, name) => {
	const found = page
		.all('.la-layout-item')
		.find((node) => node.querySelector('.la-layout-name').textContent === name);
	assert.ok(found, `no listed layout ${name}`);
	return found;
};
const box = (page, name) => item(page, name).querySelector('.la-layout input');
const action = (page, id, verb) => page.one(`button[data-mine="${verb}"][data-layout="${id}"]`);

/** The ids of the last ranking the page published. */
function ranking(page) {
	const seen = { ids: [], names: [], times: 0 };
	page.comparer.onResults((results) => {
		seen.ids = results.map((result) => result.layout.id).sort();
		seen.names = results.map((result) => result.layout.name).sort();
		seen.times++;
	});
	return seen;
}

/** The arguments an element's method is called with from now on. */
function spy(element, method) {
	const calls = [];
	const original = element[method].bind(element);
	element[method] = (...args) => {
		calls.push(args);
		return original(...args);
	};
	return calls;
}

// ==================================
// ===== 1) The list and search =====
// ==================================

async function listAndSearch() {
	let extra;
	const page = await mount({
		host: {},
		saved: { selected: ['qwerty'], selectionChosen: false },
		before: () => {
			trim();
			extra = [
				layout('zz_dot', '.dot zzq'),
				layout('zz_b', 'zzq same'),
				layout('zz_a', 'Zzq same', { authors: ['Ada Byron', 'Alan Turing'] }),
				layout('zz_e', 'Éclair zzq', { family: 'patisserie' }),
				layout('zz_f', 'Ecole zzq', { language: 'fr' }),
				layout('zz_1', '1st zzq', { language: 'de' })
			];
			globalThis.LAYOUT_ANALYSIS_HOST.layouts = extra;
		}
	});
	const total = KEPT.length + extra.length;
	const count = (shown, selected) => say('layouts.count', { shown, total, selected });

	// Nothing chosen yet: every layout is ticked, and the count says so.
	assert.equal(page.text('la-pick-count'), count(total, total));
	const headings = () => page.all('.la-letter').map((node) => node.textContent);
	assert.deepEqual(headings(), ['#', 'A', 'B', 'C', 'E', 'Q', 'Z']);

	/** Types in the search box. */
	const search = (text) => page.choose('la-filter', text);
	await search('zzq');
	// Alphabetical without accents or case; equal names by their id.
	assert.deepEqual(names(page), [
		'.dot zzq',
		'1st zzq',
		'Éclair zzq',
		'Ecole zzq',
		'Zzq same',
		'zzq same'
	]);
	assert.deepEqual(headings(), ['#', 'E', 'Z']);
	const sections = page.all('#la-layout-list .la-letter-group');
	assert.deepEqual(
		sections.map((section) => section.getAttribute('aria-labelledby')),
		['la-letter-other', 'la-letter-E', 'la-letter-Z']
	);
	assert.deepEqual(
		sections.map((section) => section.querySelector('h3').id),
		['la-letter-other', 'la-letter-E', 'la-letter-Z']
	);
	assert.deepEqual(
		sections.map((section) => section.querySelector('ul').className),
		['la-letter-items', 'la-letter-items', 'la-letter-items']
	);
	assert.deepEqual(
		sections.map((section) => section.querySelectorAll('ul > li').length),
		[2, 2, 2]
	);
	assert.equal(page.one('#la-letter-E').tabIndex, -1);
	assert.equal(page.text('la-pick-count'), count(6, total));

	// The letter index.
	const letters = page.$('la-letters');
	const jumps = () => page.all('#la-letters a');
	assert.equal(letters.hidden, false);
	assert.equal(letters.getAttribute('aria-label'), say('layouts.letters'));
	assert.deepEqual(
		jumps().map((a) => [a.textContent, a.getAttribute('href'), a.title, a.className]),
		['#', 'E', 'Z'].map((letter) => [
			letter,
			`#la-letter-${letter === '#' ? 'other' : letter}`,
			say('layouts.jump', { letter }),
			'la-letter-jump'
		])
	);
	const scrolls = spy(page.one('#la-letter-E'), 'scrollIntoView');
	const first = box(page, 'Éclair zzq');
	const focuses = spy(first, 'focus');
	const click = new dom.Event('click', { bubbles: true, cancelable: true });
	jumps()[1].dispatchEvent(click);
	assert.equal(click.defaultPrevented, true);
	assert.deepEqual(scrolls, [[{ block: 'start' }]]);
	assert.deepEqual(focuses, [[{ preventScroll: true }]]);
	assert.equal(page.document.activeElement, first);

	// One letter only, or none: no index.
	for (const [text, shown, jumpCount] of [
		['éCLAIR', 1, 1],
		['nothing-like-this', 0, 0],
		// Every word, in any order: name, id, family and authors are read.
		['  zzq   ECLAIR ', 1, 1],
		['zz_f', 1, 1],
		['patisserie', 1, 1],
		['turing byron', 1, 1],
		['eclair ecole', 0, 0],
		// Words do not run across two fields.
		['adaalan', 0, 0],
		['stryker', 0, 0]
	]) {
		await search(text);
		assert.equal(names(page).length, shown, text);
		assert.equal(jumps().length, jumpCount, text);
		assert.equal(letters.hidden, true, text);
		assert.equal(page.text('la-pick-count'), count(shown, total), text);
	}

	// Each item: its authors beside the label, the tick marked.
	await search('zzq same');
	const ada = item(page, 'Zzq same');
	assert.equal(ada.querySelector('small').textContent, 'Ada Byron, Alan Turing');
	assert.equal(ada.querySelector('small').className, 'la-layout-meta');
	assert.equal(item(page, 'zzq same').querySelector('small'), null);
	assert.equal(box(page, 'Zzq same').type, 'checkbox');
	assert.equal(box(page, 'Zzq same').checked, true);
	assert.equal(ada.className, 'la-layout-item la-picked');
	assert.equal(ada.querySelector('label').className, 'la-layout');
	// A host's layout is not one the user keeps, and « My typing » is not chosen.
	assert.equal(page.all('.la-mine-actions').length, 0);
	assert.equal(page.all('.la-own').length, 0);
	assert.equal(page.all('.la-plus').length, 0);

	// The filters by origin and language narrow the search.
	await search('');
	await page.choose('la-pick-origin', 'user');
	assert.equal(names(page).length, extra.length);
	await page.choose('la-pick-language', 'de');
	assert.deepEqual(names(page), ['1st zzq']);
	await search('eclair');
	assert.deepEqual(names(page), []);
	await search('');
	await page.choose('la-pick-origin', '');
	await page.choose('la-pick-language', '');
	await page.choose('la-pick-origin', 'oxeylyzer');
	assert.deepEqual(names(page), ['Colemak']);
	await page.choose('la-pick-origin', '');

	// Unticking: unmarked, counted, saved, ranked again, and the visitor's own.
	const seen = ranking(page);
	assert.ok(seen.ids.includes('zz_a'));
	await search('zzq same');
	const before = seen.times;
	await page.press(box(page, 'Zzq same'));
	assert.equal(item(page, 'Zzq same').className, 'la-layout-item');
	assert.equal(page.text('la-pick-count'), count(2, total - 1));
	assert.ok(seen.times > before);
	assert.ok(!seen.ids.includes('zz_a'));
	assert.equal(page.saved().selectionChosen, true);
	assert.ok(!page.saved().selected.includes('zz_a'));
	// Chosen ticks no longer follow the keyboard.
	await page.choose('la-keyboard', 'ansi');
	assert.equal(box(page, 'Zzq same').checked, false);
	await page.press(box(page, 'Zzq same'));
	assert.equal(item(page, 'Zzq same').className, 'la-layout-item la-picked');
	assert.ok(page.saved().selected.includes('zz_a'));
	assert.ok(seen.ids.includes('zz_a'));
}

/** A link's ticks are shown, and become the visitor's at their first tick. */
async function linkedTicks() {
	const page = await mount({
		saved: { selected: ['bepo'] },
		search: '?layouts=qwerty,azerty',
		before: trim
	});
	await page.press(box(page, 'Colemak'));
	assert.deepEqual(page.saved().selected.sort(), ['azerty', 'colemak', 'qwerty']);
}

// ===============================
// ===== 2) The « + » twins ======
// ===============================

async function plusTwins() {
	const typed = corpusOf('my_typing', 'abc abc abc');
	typed.tables.final = corpusOf('final', 'xyz xyz xyz').tables;
	const single = corpusOf('single', 'abc abc');
	const page = await mount({
		host: { corpora: [typed, single] },
		saved: {
			corpus: 'my_typing',
			textMode: 'mixed',
			selected: ['qwerty', 'bepo'],
			plus: ['bepo']
		},
		before: trim
	});
	const seen = ranking(page);
	const plusOf = (name) => item(page, name).querySelector('.la-plus input');
	const label = () => item(page, 'QWERTY (US)').querySelector('.la-plus');
	assert.equal(page.all('.la-plus').length, KEPT.length);
	assert.equal(label().textContent, 'QWERTY (US)+');
	assert.equal(label().title, say('text_mode.plus_title', { layout: 'QWERTY (US)+' }));
	assert.equal(plusOf('QWERTY (US)').type, 'checkbox');
	assert.equal(plusOf('QWERTY (US)').checked, false);
	assert.equal(plusOf('QWERTY (US)').disabled, false);
	assert.equal(plusOf('bépo').checked, true);
	assert.deepEqual(seen.ids, ['bepo', 'bepo+', 'qwerty']);

	await page.press(plusOf('QWERTY (US)'));
	assert.deepEqual(page.saved().plus.sort(), ['bepo', 'qwerty']);
	assert.deepEqual(seen.ids, ['bepo', 'bepo+', 'qwerty', 'qwerty+']);
	await page.press(plusOf('QWERTY (US)'));
	assert.deepEqual(page.saved().plus, ['bepo']);
	assert.deepEqual(seen.ids, ['bepo', 'bepo+', 'qwerty']);

	// A read of « My typing » with one text only: the twins are greyed, and why.
	page.comparer.setCorpus({ id: 'my_typing', tables: single.tables });
	await page.settle();
	assert.equal(plusOf('QWERTY (US)').disabled, true);
	assert.equal(label().title, say('text_mode.one_text'));

	// On another corpus the choice means nothing: no twin.
	await page.choose('la-corpus', 'single');
	assert.equal(page.all('.la-plus').length, 0);
}

// ===========================================
// ===== 3) The user's own, this browser =====
// ===========================================

async function ownInBrowser() {
	const page = await mount({
		saved: { selected: ['user_one', 'qwerty'], plus: ['user_one'] },
		search: '?details=user_one&versus=user_one',
		before: (p) => {
			trim();
			const mine = [layout('user_one', 'One'), layout('user_two', 'Two')];
			const key = read('window.LAYOUT_ANALYSIS_FILES.SETTINGS_KEY');
			const saved = JSON.parse(p.localStorage.getItem(key));
			p.localStorage.setItem(key, JSON.stringify({ ...saved, imported: mine }));
		}
	});
	const errors = [];
	const error = console.error;
	console.error = (...args) => errors.push(args);
	const seen = ranking(page);
	const status = page.$('la-mine-status');
	const imported = () => page.saved().imported.map((entry) => [entry.id, entry.name]);

	// What an own layout offers beside its box.
	const one = item(page, 'One');
	assert.equal(one.className, 'la-layout-item la-picked la-own');
	const actions = one.querySelector('.la-mine-actions');
	assert.equal(actions.querySelector('b').textContent, say('mine.badge'));
	assert.equal(actions.querySelector('b').className, 'la-mine-badge');
	const buttons = actions.querySelectorAll('button');
	assert.deepEqual(
		buttons.map((b) => [b.type, b.className, b.textContent, b.getAttribute('aria-label')]),
		['rename', 'duplicate', 'remove'].map((verb) => [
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
		['rename', 'duplicate', 'remove'].map((verb) => [
			'0 0 24 24',
			`la-mine-icon la-mine-icon-${verb}`,
			'true',
			'false'
		])
	);
	assert.equal(icons[0].namespaceURI, 'http://www.w3.org/2000/svg');
	const drawn = icons.map((svg) => {
		assert.equal(svg.firstElementChild.localName, 'path');
		assert.equal(svg.firstElementChild.namespaceURI, svg.namespaceURI);
		return svg.firstElementChild.getAttribute('d');
	});
	assert.equal(new Set(drawn.filter(Boolean)).size, 3);

	/** Opens the name field of a layout. */
	const rename = async (id) => {
		await page.press(action(page, id, 'rename'));
		return page.$('la-rename-field');
	};
	const gone = () => page.document.getElementById('la-rename-field');

	let field = await rename('user_one');
	assert.equal(page.document.activeElement, field);
	assert.equal(field.value, 'One');
	assert.equal(field.className, 'la-rename-input');
	assert.equal(field.getAttribute('aria-label'), say('mine.name_label', { name: 'One' }));
	assert.equal(field.getAttribute('aria-describedby'), 'la-mine-status');
	const form = page.one('form.la-rename');
	assert.deepEqual(
		form.querySelectorAll('button').map((b) => [b.type, b.className, b.textContent]),
		[
			['submit', 'la-mine-button', say('mine.save')],
			['button', 'la-mine-button', say('mine.cancel')]
		]
	);
	assert.equal(page.all('button[data-layout="user_one"]').length, 0);
	await page.press(form.querySelectorAll('button')[1]);
	assert.equal(gone(), null);
	assert.equal(page.document.activeElement, action(page, 'user_one', 'rename'));

	field = await rename('user_one');
	const key = async (name) => {
		const event = new dom.Event('keydown', { bubbles: true, cancelable: true, key: name });
		field.dispatchEvent(event);
		await page.settle();
		return event.defaultPrevented;
	};
	assert.equal(await key('a'), false);
	assert.equal(gone(), field);
	assert.equal(await key('Escape'), true);
	assert.equal(gone(), null);
	assert.equal(page.document.activeElement, action(page, 'user_one', 'rename'));

	// Submits the form with a name.
	const submit = async (name) => {
		field.value = name;
		const event = new dom.Event('submit', { bubbles: true, cancelable: true });
		page.one('form.la-rename').dispatchEvent(event);
		await page.settle();
		assert.equal(event.defaultPrevented, true);
	};
	field = await rename('user_one');
	// The same name: closed, nothing said.
	await submit('One');
	assert.equal(gone(), null);
	assert.equal(status.hidden, true);

	field = await rename('user_one');
	page.one('form.la-rename button').focus();
	await submit('   ');
	assert.equal(gone(), field);
	assert.equal(page.document.activeElement, field);
	assert.equal(status.hidden, false);
	assert.equal(status.className, 'la-mine-status la-error');
	assert.equal(status.textContent, say('mine.name_empty'));

	await submit('  First  ');
	assert.equal(gone(), null);
	assert.equal(status.className, 'la-mine-status la-ok');
	assert.equal(status.textContent, say('mine.renamed', { before: 'One', name: 'First' }));
	assert.deepEqual(imported(), [
		['user_one', 'First'],
		['user_two', 'Two']
	]);
	assert.ok(names(page).includes('First'));
	assert.ok(seen.names.includes('First'));
	assert.equal(page.document.activeElement, action(page, 'user_one', 'rename'));

	// Copies are numbered, kept, ticked and ranked.
	await page.press(action(page, 'user_two', 'duplicate'));
	assert.equal(status.textContent, say('mine.duplicated', { name: 'Two (copy)' }));
	assert.equal(status.className, 'la-mine-status la-ok');
	await page.press(action(page, 'user_two', 'duplicate'));
	await page.press(action(page, 'user_two', 'duplicate'));
	assert.deepEqual(imported().slice(1), [
		['user_two', 'Two'],
		['user_two_copy', 'Two (copy)'],
		['user_two_copy_2', 'Two (copy)'],
		['user_two_copy_3', 'Two (copy)']
	]);
	assert.deepEqual(page.saved().imported[2].rows, page.saved().imported[1].rows);
	assert.ok(page.saved().selected.includes('user_two_copy'));
	assert.ok(seen.ids.includes('user_two_copy'));
	assert.equal(box(page, 'Two (copy)').checked, true);
	assert.ok(action(page, 'user_two_copy', 'rename'));

	// Removing the first of the list kept, ticked, « + » and shown in detail.
	await page.press(action(page, 'user_one', 'remove'));
	assert.ok(!names(page).includes('First'));
	assert.ok(!seen.ids.includes('user_one'));
	assert.deepEqual(
		imported().map(([id]) => id),
		['user_two', 'user_two_copy', 'user_two_copy_2', 'user_two_copy_3']
	);
	assert.ok(!page.saved().selected.includes('user_one'));
	assert.deepEqual(page.saved().plus, []);
	assert.equal(
		status.textContent,
		`${say('mine.removed', { name: 'First' })} ${say('undo.button')}`
	);
	const undo = status.querySelector('button');
	assert.equal(undo.type, 'button');
	assert.equal(undo.className, 'la-mine-undo');
	assert.equal(page.document.activeElement, undo);
	undo.click();
	assert.equal(undo.disabled, true);
	await page.settle();
	assert.equal(status.textContent, say('mine.restored', { name: 'First' }));
	assert.equal(status.className, 'la-mine-status la-ok');
	assert.equal(status.querySelector('button'), null);
	assert.equal(box(page, 'First').checked, true);
	assert.ok(action(page, 'user_one', 'rename'));
	assert.ok(seen.ids.includes('user_one'));
	assert.ok(imported().some(([id]) => id === 'user_one'));
	assert.ok(page.saved().selected.includes('user_one'));

	// An unticked one comes back unticked.
	await page.press(box(page, 'First'));
	await page.press(action(page, 'user_one', 'remove'));
	await page.press(status.querySelector('button'));
	assert.equal(box(page, 'First').checked, false);
	assert.ok(!page.saved().selected.includes('user_one'));
	// Renaming what came back still works on the same entry.
	field = await rename('user_one');
	await submit('Back');
	assert.equal(imported().filter(([id]) => id === 'user_one').length, 1);
	assert.ok(names(page).includes('Back'));

	// A removed id is free again, and no longer one the user keeps.
	await page.press(action(page, 'user_two_copy', 'remove'));
	await page.press(action(page, 'user_two', 'duplicate'));
	assert.ok(imported().some(([id]) => id === 'user_two_copy'));
	await page.press(action(page, 'user_two_copy', 'remove'));
	page.comparer.addLayouts([layout('user_two_copy', 'Visitor')]);
	await page.settle();
	assert.equal(item(page, 'Visitor').querySelector('.la-mine-actions'), null);
	assert.deepEqual(errors, []);
	console.error = error;
}

// ===========================================
// ===== 4) The user's own, host's store =====
// ===========================================

async function ownInStore() {
	const calls = [];
	const refusal = new Error('disk full');
	const fail = { save: false, remove: false };
	const page = await mount({
		saved: { selected: ['user_one'] },
		before: () => {
			trim();
			const kept = layout('user_one', 'One');
			globalThis.LAYOUT_ANALYSIS_HOST.store = {
				list: () => Promise.resolve([kept]),
				save: async (value) => {
					calls.push(['save', value.id, value.name]);
					if (fail.save) throw refusal;
				},
				remove: async (id) => {
					calls.push(['remove', id]);
					if (fail.remove) throw refusal;
				}
			};
		}
	});
	const errors = [];
	const error = console.error;
	console.error = (...args) => errors.push(args);
	const seen = ranking(page);
	const status = page.$('la-mine-status');
	const failed = say('mine.failed', { reason: UNEXPECTED });
	const assertFailed = (label) => {
		assert.equal(status.textContent, failed, label);
		assert.equal(status.className, 'la-mine-status la-error', label);
		assert.deepEqual(errors.splice(0), [[refusal]], label);
	};

	// A refused rename leaves the name, and the field open.
	fail.save = true;
	await page.press(action(page, 'user_one', 'rename'));
	const field = page.$('la-rename-field');
	field.value = 'New';
	page.one('form.la-rename button').focus();
	await page.fire(page.one('form.la-rename'), 'submit');
	assertFailed('rename');
	assert.equal(page.$('la-rename-field'), field);
	assert.equal(page.document.activeElement, field);
	await page.press(page.all('form.la-rename button')[1]);
	assert.deepEqual(
		names(page).filter((name) => name === 'One' || name === 'New'),
		['One']
	);

	// A refused copy adds nothing.
	await page.press(action(page, 'user_one', 'duplicate'));
	assertFailed('duplicate');
	assert.equal(names(page).includes('One (copy)'), false);
	assert.deepEqual(seen.ids, ['user_one']);

	fail.save = false;
	fail.remove = true;
	await page.press(action(page, 'user_one', 'remove'));
	assertFailed('remove');
	assert.ok(names(page).includes('One'));
	assert.equal(status.querySelector('button'), null);

	fail.remove = false;
	calls.length = 0;
	await page.press(action(page, 'user_one', 'duplicate'));
	await page.press(action(page, 'user_one', 'remove'));
	assert.deepEqual(calls, [
		['save', 'user_one_copy', 'One (copy)'],
		['remove', 'user_one']
	]);
	// The store holds them, not this browser.
	assert.deepEqual(page.saved().imported, []);

	// A refused « Undo » leaves it removed.
	fail.save = true;
	await page.press(status.querySelector('button'));
	assertFailed('undo');
	assert.equal(names(page).includes('One'), false);
	console.error = error;
}

async function main() {
	await listAndSearch();
	await linkedTicks();
	await plusTwins();
	await ownInBrowser();
	await ownInStore();
	console.log('analyzer-comparer/layouts: OK');
}

main().catch((error) => {
	process.stderr.write(`${error.stack}\n`);
	process.exit(1);
});
