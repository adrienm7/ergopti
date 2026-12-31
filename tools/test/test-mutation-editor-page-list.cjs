// tools/test/test-mutation-editor-page-list.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — The List, its Search and its Views
 * DESCRIPTION:
 * Runs the whole editor page: how each row and section is drawn, folding, the
 * search and its cross, the compact display, the magic key shown as configured, a
 * click that ends a selection, and a long list drawn in slices.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openPage, entry, payload, strings } = require('./lib/mutation-editor-page.cjs');

const said = (key) => strings['editor.hotstrings.' + key];
const page = (sections, extra) => openPage().open(payload(sections, extra));
const section = (name, entries, extra = {}) => ({ name, entries, _exp: true, ...extra });
const rows = (p) => p.$$('.trig-lbl').map((b) => b.textContent);
const titles = (p) => p.$$('.sec-title').map((b) => b.textContent);
const counts = (p) => p.$$('.sec-cnt').map((s) => s.textContent);
const search = (p, value) => {
	p.byId('search-input').value = value;
	p.run(`onSearch(${JSON.stringify(value)})`);
};
const library = () => [
	section('a', [entry('btw', 'By The Way'), entry('omg', 'oh')], { description: 'Alpha' }),
	section('b', [entry('tel', 'telephone')], { description: 'Beta', _exp: false }),
	section('c', [])
];

// Nothing yet: the empty hint, and no list.
{
	const p = openPage().open(payload([]));
	assert.equal(p.byId('empty').style.display, 'block');
	assert.equal(p.byId('no-results').style.display, 'none');
	assert.equal(p.byId('secs-container').innerHTML, '');
}
// The data replaces the spinner with the page.
{
	const p = openPage();
	p.open(payload(library()));
	assert.equal(p.byId('loading').style.display, 'none');
	assert.equal(p.byId('app').style.display, 'flex');
	assert.equal(p.byId('empty').style.display, 'none');
	assert.equal(p.byId('no-results').style.display, 'none');
}

// Sections start folded unless opened; each shows its count and its buttons.
{
	const p = page(library());
	assert.deepEqual(titles(p), ['Alpha', 'Beta', 'c']);
	assert.deepEqual(counts(p), ['2', '1', '0']);
	assert.deepEqual(rows(p), ['btw', 'omg']);
	const carets = p.$$('.caret');
	assert.deepEqual(
		carets.map((c) => [c.getAttribute('aria-expanded'), c.className, c.getAttribute('aria-label')]),
		[
			['true', 'caret open icon icon-forward', 'Alpha'],
			['false', 'caret icon icon-forward', 'Beta'],
			['true', 'caret open icon icon-forward', 'c']
		]
	);
	assert.deepEqual(
		p.$$('.sec-head').map((h) => h.className),
		['sec-head open', 'sec-head', 'sec-head open']
	);
	assert.equal(p.$$('.btn-add').length, 2, 'the add button shows under an open section');
	assert.equal(p.$('.btn-add').textContent, said('btn_add_entry'));
	assert.equal(p.$('.entries').className, 'entries');
	assert.equal(p.$('.drag-handle').title, said('drag_handle_title'));
	assert.equal(
		p.$('.drag-handle').getAttribute('aria-label'),
		said('move_section').replace('{name}', 'Alpha')
	);
	assert.equal(p.$('.sec-title').title, said('click_to_edit'));
	assert.equal(p.$('.sec-more').getAttribute('aria-label'), said('more_actions') + ' : Alpha');
	assert.equal(p.$('.sec-more').title, said('more_actions'));
	p.click(p.$('.sec-more'), 0);
	assert.deepEqual(
		p.$$('#row-menu .menu-item').map((line) => line.textContent),
		[
			said('sec_modal_title_rename'),
			strings['workflows.editor.move_down'],
			said('export'),
			strings['common.delete']
		]
	);
	p.click(carets[1]);
	assert.deepEqual(rows(p), ['btw', 'omg', 'tel']);
	p.click(p.$$('.caret')[0]);
	assert.deepEqual(rows(p), ['tel']);
	const drawn = p.byId('secs-container').innerHTML;
	p.run('togSec(9)');
	assert.equal(p.byId('secs-container').innerHTML, drawn, 'no such section, nothing changes');
}
{
	const bare = Object.fromEntries(
		Object.entries(strings).filter(([key]) => !/btn_add_entry|drag_handle_title/.test(key))
	);
	const p = openPage({ strings: bare }).open(payload(library()));
	assert.equal(p.$('.btn-add').textContent, 'Add a hotstring');
	assert.equal(p.$('.drag-handle').title, 'Drag');
}
// Names holding markup are shown as text.
{
	const p = page([section('n', [], { description: '<b>"x"</b>' })]);
	assert.equal(p.$('.sec-title').textContent, '<b>"x"</b>');
	assert.equal(p.$('.caret').getAttribute('aria-label'), '<b>"x"</b>');
	assert.equal(p.$$('.sec-title b').length, 0);
}

// A row shows its trigger and its replacement as they will be typed.
{
	const p = page(
		[
			section('a', [
				entry('a★b<', 'x★<y{Left}{enter}{foo}\u00a0z'),
				entry('t', '{clipboard}{enter}<', { template: true }),
				entry('e', '')
			])
		],
		{ trigger_char: 'ù' }
	);
	const trig = p.$$('.trig-lbl')[0];
	assert.equal(trig.textContent, 'a★ (ù)b<');
	assert.equal(trig.querySelector('kbd').className, 'trig-star');
	assert.equal(trig.querySelector('kbd').textContent, '★ (ù)');
	const outs = p.$$('.e-out');
	assert.equal(outs[2].innerHTML, '');
	assert.equal(outs[0].textContent, 'x★ (ù)<yLeftfoo\u00a0z');
	assert.deepEqual(
		outs[0].querySelectorAll('kbd').map((k) => [k.className, k.dataset.tok, k.textContent]),
		[
			['tc', 'Left', 'Left'],
			['tc', 'foo', 'foo']
		]
	);
	assert.equal(outs[0].querySelectorAll('br').length, 1, 'Enter is a line break');
	assert.equal(outs[0].querySelectorAll('mark').length, 1, 'a non-breaking space is marked');
	assert.equal(outs[1].textContent, '{clipboard}{enter}<', 'a template shows as written');
	assert.equal(outs[1].querySelectorAll('kbd').length, 0);

	// Compact: the same rows, the first line of each.
	const display = (value) => p.$$('input[name="view"]').find((choice) => choice.value === value);
	assert.equal(display('list').checked, true, 'abbreviations first, unless chosen otherwise');
	p.click(display('compact'));
	assert.equal(p.doc.body.dataset.view, 'compact');
	assert.equal(p.$$('.e-out')[0].querySelectorAll('br').length, 0);
	assert.match(p.$$('.e-out')[0].textContent, / …$/);
	assert.deepEqual(p.sent('save_pref'), [{ key: 'view', value: 'compact' }]);
	p.click(display('full'));
	assert.equal(p.doc.body.dataset.view, 'full');
	assert.equal(p.$$('.e-out')[0].querySelectorAll('br').length, 1);
	assert.deepEqual(p.sent('save_pref').at(-1), { key: 'view', value: 'full' });
}
{
	const p = page(library(), { view: 'compact' });
	assert.equal(p.doc.body.dataset.view, 'compact');
	assert.deepEqual(
		p.$$('input[name="view"]').map((choice) => [choice.value, choice.checked]),
		[
			['list', false],
			['text', false],
			['compact', true],
			['full', false]
		]
	);
	assert.equal(page(library(), { view: 'constructor' }).doc.body.dataset.view, 'list');
}

// The search keeps the entries holding the text, in any case, in open sections.
{
	const p = page(library());
	const cross = p.byId('search-clear');
	search(p, '  THE way ');
	assert.deepEqual(rows(p), ['btw']);
	assert.deepEqual(titles(p), ['Alpha']);
	assert.deepEqual(counts(p), ['1']);
	assert.equal(cross.style.display, 'flex');
	assert.equal(p.$$('.btn-add').length, 0, 'nothing is added to a filtered view');
	assert.equal(p.$$('.drag-handle').length, 0, 'nor moved');
	search(p, 'tel');
	assert.deepEqual(rows(p), ['tel'], 'a folded section opens for its match');
	assert.equal(p.$('.caret').getAttribute('aria-expanded'), 'true');
	search(p, 'zzz');
	assert.equal(p.byId('no-results').style.display, 'block');
	assert.equal(p.byId('secs-container').innerHTML, '');
	assert.equal(p.byId('empty').style.display, 'none');
	search(p, '   ');
	assert.equal(cross.style.display, 'none');
	assert.equal(p.byId('no-results').style.display, 'none');
	assert.deepEqual(rows(p), ['btw', 'omg']);
	assert.equal(p.$$('.drag-handle').length, 3);
	search(p, 'omg');
	p.click(cross);
	assert.equal(p.byId('search-input').value, '');
	assert.equal(cross.style.display, 'none');
	assert.deepEqual(rows(p), ['btw', 'omg']);
	p.run('onSearch(undefined)');
	assert.deepEqual(rows(p), ['btw', 'omg']);
}
// A trigger or a replacement is found by the magic key as typed or as stored.
{
	const p = page([section('a', [entry('a★', 'x'), entry('b', 'y★')])], { trigger_char: 'ù' });
	search(p, 'aù');
	assert.deepEqual(rows(p), ['a★ (ù)']);
	search(p, 'a★');
	assert.deepEqual(rows(p), ['a★ (ù)']);
	search(p, 'yù');
	assert.deepEqual(rows(p), ['b']);
	search(p, 'y★');
	assert.deepEqual(rows(p), ['b']);
}
// The text of one field does not run into the next.
{
	const p = page([section('a', [entry('ab', 'cd')])]);
	search(p, 'bc');
	assert.deepEqual(rows(p), []);
}

// A click opens the form; the end of a drag or of a text selection does not.
for (const [down, up, detail, selected, opens] of [
	[[10, 10], [10, 14], 1, false, true],
	[[10, 10], [13, 12], 1, false, true],
	[[10, 10], [10, 15], 1, false, false],
	[[10, 10], [5, 10], 1, false, false],
	[[10, 10], [14, 14], 1, false, false],
	[[0, 0], [90, 90], 0, true, true],
	[[10, 10], [10, 10], 1, true, false]
]) {
	for (const target of ['.e-out-cell', '.sec-title']) {
		const p = page(library());
		if (selected) {
			const node = p.$('.sec-cnt').firstChild;
			p.caret(node, 0).setEnd(node, 1);
		}
		const host = target === '.sec-title' ? p.$(target) : p.$('.entry-row');
		p.fire(host, 'mousedown', { clientX: down[0], clientY: down[1] });
		p.fire(p.$(target), 'click', { detail, clientX: up[0], clientY: up[1] });
		const form = target === '.sec-title' ? 'sec-modal' : 'entry-modal';
		assert.equal(p.byId(form).classList.contains('on'), opens, `${target} ${up} ${selected}`);
	}
}
// The box of a row selects it and opens nothing.
{
	const p = page(library());
	p.fire(p.$('.entry-cb-wrap'), 'click', { detail: 1, clientX: 0, clientY: 0 });
	assert.equal(p.byId('entry-modal').classList.contains('on'), false);
	p.click(p.$('.entry-cb'), 0);
	assert.equal(p.byId('bulk-bar').style.display, 'flex');
	assert.equal(p.fire(p.$('.entry-cb'), 'mousedown', {}).stopped, true);
}

// A long list searched is drawn a screenful first, then the rest in slices.
const many = (name, count) =>
	section(
		name,
		Array.from({ length: count }, (_, i) => entry(name + String(i).padStart(3, '0'), 'x'))
	);
async function slices() {
	const p = page([many('a', 45), many('b', 30)]);
	assert.equal(rows(p).length, 75, 'a first drawing is complete');
	search(p, 'x');
	assert.equal(rows(p).length, 40);
	await p.settle();
	assert.equal(rows(p).length, 75);
	assert.deepEqual(rows(p).slice(43, 47), ['a043', 'a044', 'b000', 'b001']);
	assert.equal(p.$$('#sc-1 .entry-cb')[29].dataset.ei, '29', 'each row keeps its place');
	p.run('clearSearch()');
	assert.equal(rows(p).length, 40);
	await p.settle();
	assert.equal(rows(p).length, 75);
}
// A newer drawing stops the former one.
async function replaced() {
	const p = page([many('a', 75)]);
	search(p, 'x');
	p.run('togSec(0)');
	await p.settle();
	assert.equal(rows(p).length, 75, 'no row drawn twice');
}
// A list scrolled far is drawn down to the bottom of what is shown.
async function scrolled() {
	const p = page([many('a', 100)]);
	const content = p.byId('content');
	content.scrollTop = 1000;
	content.clientHeight = 201;
	search(p, 'x');
	assert.equal(rows(p).length, 61, 'a row is 20 high');
	content.scrollTop = 0;
	search(p, 'a0');
	assert.equal(rows(p).length, 40);
	await p.settle();
	search(p, 'zzz');
	search(p, 'x');
	assert.equal(rows(p).length, 40, 'with no row drawn, a screenful');
}

Promise.all([slices(), replaced(), scrolled()]).then(
	() => console.log('hotstring editor draws, searches and folds its list'),
	(error) => {
		console.error(error);
		process.exitCode = 1;
	}
);
