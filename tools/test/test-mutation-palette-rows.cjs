// tools/test/test-mutation-palette-rows.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Palette Rows Tests
 * DESCRIPTION:
 * What the shipped hotstring palette draws and what a pointer does on it: a
 * result's trigger, text, category and keycap, a long text cut, the pause row,
 * the texts it fills, a click on a row or a pill, and a language change.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load, STRINGS } = require('./support/mutation-palette-page.cjs');

/** One result with the given fields. */
const entry = (id, fields) => ({
	id,
	trigger: id,
	output: 'text of ' + id,
	category: 'c',
	category_label: 'Category',
	...fields
});
/** A page already answered by its host. */
function opened(extra, options) {
	const it = load(options);
	it.open(extra);
	return it;
}

// =================================
// ===== 1) One result's row =====
// =================================

{
	const it = opened({ entries: [entry('a'), entry('b', { personal: true })], history: [] });
	const [own, other] = it.rows();
	assert.equal(own.id, 'result-0');
	assert.equal(own.attributes.role, 'option');
	assert.equal(own.attributes['aria-selected'], 'true');
	assert.equal(own.className, 'active');
	assert.equal(other.attributes['aria-selected'], 'false');
	assert.equal(other.className, '');
	assert.equal(own.children[2].text, STRINGS['hotstring_palette.personal']);
	assert.equal(other.children[2].text, 'Category');
	const [trigger, output, category, keycap] = other.children;
	assert.deepEqual(
		[trigger, output, category, keycap].map((part) => [part.tag, part.className]),
		[
			['span', 'trigger'],
			['span', 'output'],
			['span', 'category'],
			['kbd', 'keycap']
		]
	);
	assert.deepEqual([trigger.dir, output.dir, category.dir], ['auto', 'auto', ''], 'user text only');
	assert.equal(keycap.text, 'Ctrl+2');
	assert.equal(keycap.attributes['aria-hidden'], 'true', 'the keycap is not read');
	it.key('ArrowDown');
	assert.deepEqual(it.scrolled.at(-1), ['result-1', 'nearest'], 'the active row stays visible');
}
{
	const long = 'x'.repeat(130);
	const it = opened({
		entries: [entry('a', { output: 'y'.repeat(120) }), entry('b', { output: long })]
	});
	assert.equal(it.rows()[0].children[1].text, 'y'.repeat(120), '120 characters show whole');
	assert.equal(it.rows()[1].children[1].text, 'x'.repeat(120) + '…', 'a longer text is cut');
}
{
	const it = opened({ entries: Array.from({ length: 11 }, (_, at) => entry('m' + at)) });
	assert.equal(it.rows()[8].children.length, 4);
	assert.equal(it.rows()[9].children.length, 3, 'no tenth digit');
}
{
	const it = opened();
	it.type('pause 15');
	const row = it.rows()[0];
	assert.equal(row.id, 'result-pause');
	assert.equal(row.attributes.role, 'option');
	assert.equal(row.attributes['aria-selected'], 'true');
	assert.equal(row.className, 'active command');
	assert.equal(it.elements.results.attributes['aria-activedescendant'], 'result-pause');
}

// ==================================
// ===== 2) The filled texts =====
// ==================================

{
	const strings = { 'common.search_results': '{1} of {2}' };
	const it = opened({}, { strings });
	it.settle();
	assert.equal(it.elements.status.text, '3 of {2}', 'a value the page lacks stays visible');
	it.type('nothing like it');
	it.settle();
	assert.equal(it.elements.status.text, 'hotstring_palette.no_match', 'the key until it lands');
}

// ==================================
// ===== 3) Pointer and Escape =====
// ==================================

{
	const it = opened();
	const row = it.rows()[1];
	it.fireDocument('click', { target: row.children[0] });
	assert.equal(it.last().id, 's1', 'the clicked row is inserted');
}
{
	const it = opened();
	it.fireDocument('click', { target: it.elements.status });
	assert.deepEqual(it.sent(), ['ready'], 'a click beside the rows chooses nothing');
	it.type('pause 15');
	it.fireDocument('click', { target: it.rows()[0] });
	assert.equal(it.last().action, 'pause');
}
{
	const it = opened();
	it.type('cv');
	assert.equal(it.pageKey({ key: 'Escape' }), true, 'the field is cleared by the page');
	assert.equal(it.elements.search.value, '');
	const early = load();
	early.pageKey({ key: 'Escape' });
	assert.deepEqual(early.last(), { action: 'cancel', session: '', history: [] });
	const composing = opened();
	composing.pageKey({ key: 'Escape', isComposing: true });
	composing.pageKey({ key: 'Escape', keyCode: 229 });
	assert.deepEqual(composing.sent(), ['ready'], 'an input method keeps its Escape');
}
{
	const it = opened();
	it.type('#');
	const pills = it.elements.pills;
	it.fire(pills, 'click', { target: pills.children[0] });
	assert.equal(it.elements.search.value, '#', 'the legend accepts nothing');
	it.elements.results.focus();
	it.fire(pills, 'click', { target: pills.children[2] });
	assert.equal(it.elements.search.value, '#personal ');
	assert.deepEqual(it.triggers(), [',sig']);
	assert.equal(it.focused(), it.elements.search, 'one keeps typing');
}

// ====================================
// ===== 4) A language change =====
// ====================================

{
	const it = opened();
	it.sandbox._i18n_strings = {
		'hotstring_palette.hint': 'Touches {1}',
		'hotstring_palette.personal': 'Perso'
	};
	it.fireDocument('i18n:applied');
	assert.equal(it.elements.hint.text, 'Touches Ctrl+');
	assert.equal(it.rows()[0].children[2].text, 'Perso');
}
{
	const it = load();
	it.receive({ session: 's', mode: 'choose', entries: [{ id: 'r1', output: 'a' }], keys: {} });
	it.sandbox._i18n_strings = { 'hotstring_palette.choice.hint': 'Choisir' };
	it.fireDocument('i18n:applied');
	assert.equal(it.elements.hint.text, 'Choisir', 'the list redraws its own texts');
	assert.equal(it.rows()[0].children[0].text, 'a');
}

console.log('PASS hotstring palette rows (parts, cut, pause, texts, pointer, language)');
