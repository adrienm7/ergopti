// tools/test/analyzer-comparer/host-api.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's host API
 * DESCRIPTION:
 * What a host asks of a mounted Comparer: corpora, format, layouts and results.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	own,
	open,
	read,
	corpusOf,
	libraryEntry,
	SAMPLE,
	dom,
	tr,
	watch,
	names,
	item,
	input
} = require('./host-helpers.cjs');

const options = (select) => select.options.map((option) => option.textContent);
const FORMAT_KEY = 'ergopti.studio.keyboard_format.v1';
const EDITOR_KEY = 'ergopti.studio.editor_layouts.v1';
const EDITOR_EVENT = 'ergopti-studio:editor-layouts';
const isTicked = (page, name) => item(page, name).querySelector('input').checked;
const values = (select) => select.options.map((option) => option.value);

async function corpora() {
	const E = read('LAYOUT_ANALYSIS');
	const page = await open({ saved: { textMode: 'mixed', plus: ['ergol'] } });
	const seen = watch(page);
	const corpus = page.$('la-corpus');
	const listed = () =>
		options(corpus).filter((label) => /^(Corpus|Late|Typed|Renamed)/.test(label));
	const tables = corpusOf('x', SAMPLE).tables;

	// Tables the engine cannot read are refused and list nothing.
	for (const bad of [{ chars: 4 }, { ...tables, final: { chars: 4 } }])
		assert.throws(() => page.api.setCorpus({ id: 'bad', tables: bad }), Error);
	assert.deepEqual(listed(), ['Corpus sample']);

	// A new corpus is listed first and kept, without taking the choice.
	page.localStorage.clear();
	page.api.setCorpus({ id: 'late', title: 'Late', tables });
	await page.settle();
	assert.deepEqual(listed(), ['Late', 'Corpus sample']);
	assert.equal(corpus.value, 'sample');
	assert.equal(page.saved().corpus, 'sample');
	assert.ok(seen.count >= 2, 'the page compares again');

	// Replaced while another is chosen: listed once, nothing compared again.
	let before = seen.count;
	page.api.setCorpus({ id: 'late', title: 'Renamed', tables });
	await page.settle();
	assert.deepEqual(listed(), ['Renamed', 'Corpus sample']);
	assert.equal(seen.count, before);

	// Replaced while chosen: its new tables are compared.
	const whole = seen.tables.totalChars;
	before = seen.count;
	page.api.setCorpus({ id: 'sample', title: 'Corpus sample', tables });
	await page.settle();
	assert.equal(seen.count, before + 1);
	assert.ok(seen.tables.totalChars < whole);

	// The default one is chosen and compared; its second text brings the « + ».
	assert.equal(page.all('.la-plus').length, 0);
	page.api.setCorpus({ id: 'my_typing', tables, default: true });
	await page.settle();
	assert.equal(corpus.value, 'my_typing');
	assert.equal(corpus.selectedOptions[0].textContent, tr('layout_analysis.corpus.my_typing'));
	assert.equal(page.saved().corpus, 'my_typing');
	assert.equal(page.all('.la-plus').length, 5);
	assert.equal(item(page, 'Ergo-L').querySelector('.la-plus input').disabled, true);
	const final = E.ngramsFromText(SAMPLE);
	page.api.setCorpus({ id: 'my_typing', tables: { ...corpusOf('x').tables, final } });
	await page.settle();
	assert.equal(item(page, 'Ergo-L').querySelector('.la-plus input').disabled, false);
	assert.deepEqual(
		seen.results.map((r) => r.layout.name).sort(),
		['Ergo-L', 'Ergo-L+', own.name, 'bépo'].sort()
	);
}

async function formats() {
	const page = await open({ saved: null });
	const seen = watch(page);
	const format = page.$('la-format');
	const usual = format.value;
	assert.throws(() => page.api.setFormat('90'), Error);
	page.api.setFormat(usual);
	await page.settle();
	assert.equal(seen.count, 1, 'the same format changes nothing');
	assert.equal(page.localStorage.getItem(FORMAT_KEY), null);

	page.api.setFormat('65');
	await page.settle();
	assert.equal(format.value, '65');
	assert.equal(page.localStorage.getItem(FORMAT_KEY), '65');
	assert.equal(seen.count, 2);
	assert.equal(
		page.$('la-undo').getAttribute('aria-label'),
		tr('edit_history.undo_step', { step: tr('edit_history.step.format') })
	);
	await page.press('la-undo');
	assert.equal(format.value, usual);
}

/** A library layout under another id and name. */
function copyOf(id, newId, name, more) {
	return { ...libraryEntry(id), id: newId, name, ...more };
}

async function editorLayouts() {
	const stored = copyOf('qwerty', 'editor_0', 'Stored', { origin: 'library' });
	const page = await open({
		before: (p) => p.localStorage.setItem(EDITOR_KEY, JSON.stringify([stored]))
	});
	const seen = watch(page);
	const publish = async (detail) => {
		window.dispatchEvent(new dom.CustomEvent(EDITOR_EVENT, { detail }));
		await page.settle();
	};
	// The stored list is there from the start, ticked, as the user's own.
	assert.ok(isTicked(page, 'Stored'));
	assert.equal(seen.results.length, 4);
	assert.equal(seen.context.layouts.get('editor_0').origin, 'user');

	const one = copyOf('qwerty', 'editor_1', 'Draft');
	const two = copyOf('qwerty', 'editor_2', 'Second');
	const foreign = copyOf('qwerty', 'foreign', 'Foreign');
	let before = seen.count;
	await publish([stored, foreign, { id: 'editor_bad' }, one, two]);
	assert.equal(seen.count, before + 1);
	assert.deepEqual(
		names(page).filter((n) => ['Stored', 'Draft', 'Second', 'Foreign'].includes(n)),
		['Draft', 'Second', 'Stored']
	);
	assert.equal(page.warnings.length, 1);
	assert.match(page.warnings[0], /^layout comparer: an editor layout is refused \(.+\)$/);
	assert.ok(isTicked(page, 'Draft'));
	assert.equal(seen.results.length, 6);

	// A tab renamed replaces its layout where it was, and stays unticked.
	item(page, 'Draft').querySelector('input').click();
	await page.settle();
	const total = () => page.text('la-pick-count');
	before = total();
	await publish([stored, { ...one, name: 'Final' }, two]);
	assert.equal(total(), before);
	assert.ok(!names(page).includes('Draft'));
	assert.equal(isTicked(page, 'Final'), false);
	assert.ok(isTicked(page, 'Second'));

	// A tab closed leaves the list and the comparison; opened again it is ticked.
	await publish([stored]);
	assert.ok(!names(page).includes('Final'));
	assert.ok(!names(page).includes('Second'));
	assert.equal(seen.results.length, 4);
	await publish([stored]);
	assert.equal(names(page).length, 6, 'a layout goes once');
	await publish([stored, two]);
	assert.ok(isTicked(page, 'Second'));
	assert.equal(seen.results.length, 5);
	await publish('not a list');
	assert.equal(names(page).length, 5);
	assert.equal(seen.results.length, 3);
}

async function addedLayouts() {
	const page = await open();
	const seen = watch(page);
	const added = copyOf('qwerty', 'extra', 'Extra', { language: 'sv' });
	delete added.origin;
	let before = seen.count;
	page.api.addLayouts([added]);
	await page.settle();
	assert.equal(seen.count, before + 1);
	assert.ok(isTicked(page, 'Extra'));
	assert.equal(seen.context.layouts.get('extra').origin, 'user');
	assert.ok(values(page.$('la-pick-language')).includes('sv'), 'its language joins the filters');
	assert.equal(seen.results.length, 4);

	// The same id replaces; a layout that names its origin keeps it.
	page.api.compare([{ ...added, name: 'Extra 2', origin: 'library' }]);
	await page.settle();
	assert.ok(isTicked(page, 'Extra 2'));
	assert.ok(!names(page).includes('Extra'));
	assert.equal(seen.context.layouts.get('extra').origin, 'library');
	assert.equal(names(page).length, 6);
	assert.equal(page.saved().selected.includes('extra'), false, 'adding saves nothing by itself');
}

async function listeners() {
	const page = await open({ saved: { selected: [] } });
	assert.throws(() => page.api.onResults('x'), {
		message: 'layout_analysis: onResults needs a function'
	});
	// Nothing compared yet: told at once, with no layout.
	const calls = [];
	page.api.onResults((results, tables, context) => calls.push({ results, context }));
	assert.equal(calls.length, 1);
	assert.equal(calls[0].context.layouts.size, 0);
	assert.equal(calls[0].context.keyboard, 'iso');
	assert.equal(typeof calls[0].context.tablesOf, 'function');
	page.api.addLayouts([copyOf('qwerty', 'extra', 'Extra')]);
	await page.settle();
	const late = [];
	page.api.onResults((results, tables, context) => late.push({ results, context }));
	assert.equal(late.length, 1);
	assert.deepEqual(Array.from(late[0].context.layouts.keys()), ['extra']);

	// No tables: a listener waits for the first comparison.
	const empty = await open({ saved: { corpus: 'custom' } });
	const none = [];
	empty.api.onResults(() => none.push(1));
	assert.equal(none.length, 0);
}

async function main() {
	// The first mount loads the page’s scripts, which the corpora are built with.
	await open();
	await corpora();
	await formats();
	await editorLayouts();
	await addedLayouts();
	await listeners();
	console.log("the comparer's host api: OK");
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
