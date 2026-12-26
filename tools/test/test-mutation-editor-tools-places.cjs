// tools/test/test-mutation-editor-tools-places.cjs

/**
 * ==============================================================================
 * MODULE: Editor — Categories, Back and Forward
 * DESCRIPTION:
 * Runs the real editor page: the category chips and « #name » in the search
 * narrow the list, and Back and Forward, by button or by the browser's chords,
 * return to the hotstrings opened before with what showed them.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openEditor, payload, section, entry } = require('./lib/mutation-editor-tools-page.cjs');

const library = () => [
	section('mail_perso', [entry('m1', 'alpha'), entry('m2', 'beta')], {
		description: 'Courriels Été',
		_exp: false
	}),
	section('adresses', [entry('a1', 'alpha'), entry('a2', 'gamma')], {
		description: 'Mes Adresses',
		_exp: false
	}),
	section('divers', [entry('d1', 'delta')], { description: '', _exp: false })
];

const opened = (sections = library()) => openEditor(payload(sections));
const chips = (page) => Array.from(page.all('.chip'));
const pressed = (page) => chips(page).map((chip) => chip.getAttribute('aria-pressed'));
const shown = (page) => Array.from(page.all('.sec-title'), (title) => title.textContent);
const rows = (page) => Array.from(page.all('.trig-lbl'), (row) => row.textContent);
const names = ['Courriels Été', 'Mes Adresses', 'divers'];

/** Types a search, as the field does. */
function search(page, value) {
	const field = page.$('#search-input');
	field.value = value;
	page.input(field);
}

// One chip per category, from two categories on.
{
	const page = opened();
	const list = page.$('#category-chips');
	assert.equal(list.hidden, false);
	assert.equal(list.getAttribute('aria-label'), page.t('editor.hotstrings.categories_label'));
	assert.deepEqual(
		chips(page).map((chip) => chip.textContent),
		names.map((name) => `#${name}`)
	);
	assert.deepEqual(pressed(page), ['false', 'false', 'false']);
	assert.equal(chips(page)[0].type, 'button');
	assert.equal(opened([section('solo', [])]).$('#category-chips').hidden, true);
	assert.equal(opened([]).$('#category-chips').hidden, true);
	assert.equal(opened([]).all('.chip').length, 0);
}

// A chip narrows the list to its category, unfolded and without reordering
// handles; a second chip adds its category; pressing again takes it back.
{
	const page = opened();
	assert.equal(page.all('.drag-handle').length, 3);
	page.click(chips(page)[0]);
	assert.deepEqual(shown(page), ['Courriels Été']);
	assert.deepEqual(rows(page), ['m1', 'm2']);
	assert.deepEqual(pressed(page), ['true', 'false', 'false']);
	assert.equal(page.all('.drag-handle').length, 0);
	assert.equal(page.document.activeElement, chips(page)[0], 'the focus stays on the chip');
	page.click(chips(page)[2]);
	assert.deepEqual(shown(page), ['Courriels Été', 'divers']);
	assert.equal(page.document.activeElement, chips(page)[2]);
	page.click(chips(page)[0]);
	page.click(chips(page)[2]);
	assert.deepEqual(shown(page), names);
	assert.deepEqual(rows(page), [], 'the folds are as before');
}

// A category deleted while chosen no longer narrows anything.
{
	const page = opened();
	page.click(chips(page)[2]);
	page.run('delSec(2)');
	page.click('#confirm-ok');
	assert.deepEqual(shown(page), names.slice(0, 2));
	assert.equal(page.run('PLACES.narrowed()'), false);
}

// « #name » narrows from the keyboard: case, accents and spaces do not matter,
// a part of the shown name or of the identifier is enough.
for (const [query, sections, found] of [
	['#courriels', [names[0]], ['m1', 'm2']],
	['#ETE', [names[0]], ['m1', 'm2']],
	['#mesadresses', [names[1]], ['a1', 'a2']],
	['#perso', [names[0]], ['m1', 'm2']],
	['#divers', [names[2]], ['d1']],
	['#courriels #divers', [names[0], names[2]], ['m1', 'm2', 'd1']],
	['alpha #adresses', [names[1]], ['a1']],
	['#adresses alpha', [names[1]], ['a1']]
]) {
	const page = opened();
	search(page, query);
	assert.deepEqual(shown(page), sections, query);
	assert.deepEqual(rows(page), found, query);
}

// Only a word that starts with # is a category; the rest is the text sought.
{
	const page = opened();
	const take = (query) => page.run(`PLACES.takeCategories(${JSON.stringify(query)})`);
	assert.equal(take('  #Été  foo '), 'foo');
	assert.equal(page.run('PLACES.narrowed()'), true);
	assert.equal(take('bar #x baz'), 'bar  baz');
	assert.equal(take('c#sharp'), 'c#sharp');
	assert.equal(page.run('PLACES.narrowed()'), false);
	assert.equal(take('# alone'), '# alone');
	assert.equal(page.run("PLACES.admits({ name: 'x', description: 'y' })"), true);
	take('#zz');
	assert.equal(page.run("PLACES.admits({ name: 'x', description: 'y' })"), false);
}

/** Opens the hotstring of a row and closes its form. */
function visit(page, section_, index) {
	page.run(`showEditEntry(${section_}, ${index})`);
	page.wait(1000);
	page.run("closeModal('entry-modal')");
}

const back = (page) => page.$('#nav-back');
const forward = (page) => page.$('#nav-forward');
const enabled = (page) => [!back(page).disabled, !forward(page).disabled];
const focusedRow = (page) => page.document.activeElement.textContent;

// The buttons are named and lead nowhere until two hotstrings were opened.
{
	const page = opened();
	assert.equal(back(page).getAttribute('aria-label'), page.t('editor.hotstrings.nav_back'));
	assert.equal(forward(page).getAttribute('aria-label'), page.t('editor.hotstrings.nav_forward'));
	assert.deepEqual(enabled(page), [false, false]);
	assert.equal(page.run('PLACES.go(-1)'), false);
	assert.equal(page.run('PLACES.go(1)'), false);
	visit(page, 0, 0);
	assert.deepEqual(enabled(page), [false, false]);
	visit(page, 1, 1);
	assert.deepEqual(enabled(page), [true, false]);
}

// Back and Forward focus the row, open its category, and never a form.
{
	const page = opened();
	visit(page, 0, 0);
	visit(page, 1, 1);
	page.click('#nav-back');
	assert.equal(focusedRow(page), 'm1');
	assert.equal(page.$('#entry-modal').classList.contains('on'), false);
	assert.equal(page.run('D.sections[0]._exp'), true);
	assert.deepEqual(enabled(page), [false, true]);
	page.click('#nav-forward');
	assert.equal(focusedRow(page), 'a2');
	assert.deepEqual(enabled(page), [true, false]);
}

// Opening the same hotstring twice in a row is one place; opening another after
// Back drops what was ahead.
{
	const page = opened();
	visit(page, 0, 0);
	visit(page, 0, 0);
	assert.deepEqual(enabled(page), [false, false]);
	visit(page, 0, 1);
	visit(page, 1, 0);
	page.click('#nav-back');
	page.click('#nav-back');
	visit(page, 2, 0);
	assert.deepEqual(enabled(page), [true, false]);
	page.click('#nav-back');
	assert.equal(focusedRow(page), 'm1');
	// Same trigger in another category is another place.
	const twins = opened([section('x', [entry('t', '1')]), section('y', [entry('t', '2')])]);
	visit(twins, 0, 0);
	visit(twins, 1, 0);
	assert.deepEqual(enabled(twins), [true, false]);
}

// A hotstring deleted since is passed over.
{
	const page = opened();
	visit(page, 0, 0);
	visit(page, 0, 1);
	visit(page, 1, 0);
	page.run('D.sections[0].entries.splice(1, 1); render(); PLACES.refresh()');
	page.click('#nav-back');
	assert.equal(focusedRow(page), 'm1');
	page.run('D.sections.splice(0, 1); render()');
	assert.equal(page.run('PLACES.go(1)'), true);
	assert.equal(focusedRow(page), 'a1');
	assert.deepEqual(enabled(page), [false, false]);
}

// The search and the categories of a place come back with it.
{
	const page = opened();
	search(page, 'alpha');
	page.click(chips(page)[0]);
	visit(page, 0, 0);
	page.click(chips(page)[0]);
	page.click(chips(page)[1]);
	search(page, '');
	visit(page, 1, 1);
	page.click('#nav-back');
	assert.equal(page.$('#search-input').value, 'alpha');
	assert.deepEqual(pressed(page), ['true', 'false', 'false']);
	assert.deepEqual(rows(page), ['m1']);
	page.click('#nav-forward');
	assert.equal(page.$('#search-input').value, '');
	assert.deepEqual(pressed(page), ['false', 'true', 'false']);
}

// A hotstring its own search no longer shows is shown anyway, without filters.
{
	const page = opened();
	search(page, 'beta');
	page.click(chips(page)[0]);
	visit(page, 0, 1);
	search(page, '');
	page.click(chips(page)[0]);
	visit(page, 1, 0);
	page.run("D.sections[0].entries[1].output = 'changed'");
	page.click('#nav-back');
	assert.equal(focusedRow(page), 'm2');
	assert.equal(page.$('#search-input').value, '');
	assert.deepEqual(pressed(page), ['false', 'false', 'false']);
}

// Only the latest fifty places are kept.
{
	const many = Array.from({ length: 60 }, (_, i) => entry(`t${i}`, 'x'));
	const page = opened([section('s', many)]);
	for (let i = 0; i < 55; i += 1) page.run(`PLACES.visit(0, ${i})`);
	let steps = 0;
	while (page.run('PLACES.go(-1)')) steps += 1;
	assert.equal(steps, 49);
	assert.equal(focusedRow(page), 't5');
}

// Alt+Left and Alt+Right, Cmd+[ and Cmd+] on a Mac, work from the page.
for (const [name, init, expected] of [
	['ArrowLeft', { altKey: true }, 'm1'],
	['[', { metaKey: true }, 'm1'],
	['ArrowRight', { altKey: true }, 'd1'],
	[']', { metaKey: true }, 'd1']
]) {
	const page = opened();
	visit(page, 0, 0);
	visit(page, 1, 0);
	visit(page, 2, 0);
	page.click('#nav-back');
	page.$('#compact-btn').focus();
	const event = page.key(name, init);
	assert.equal(event.defaultPrevented, true, name);
	assert.equal(focusedRow(page), expected, name);
}

// Any other chord, a text field or an open dialog keeps the key.
{
	const page = opened();
	visit(page, 0, 0);
	visit(page, 1, 0);
	const kept = (name, init, target) => {
		const event = page.key(name, init, target);
		assert.equal(event.defaultPrevented, false, `${name} ${JSON.stringify(init)}`);
		assert.equal(!back(page).disabled, true, 'still at the latest place');
	};
	page.$('#compact-btn').focus();
	kept('ArrowLeft', {});
	kept('[', { altKey: true });
	kept('ArrowLeft', { metaKey: true });
	for (const extra of ['ctrlKey', 'shiftKey', 'metaKey'])
		kept('ArrowLeft', { altKey: true, [extra]: true });
	kept('ArrowLeft', { altKey: true }, '#search-input');
	kept('ArrowLeft', { altKey: true }, '#bulk-sec-sel');
	kept('ArrowLeft', { altKey: true }, '#test-input');
	page.run('showAddSec()');
	kept('ArrowLeft', { altKey: true }, '#compact-btn');
}

console.log('[OK] categories narrow the list and Back and Forward return to hotstrings.');
