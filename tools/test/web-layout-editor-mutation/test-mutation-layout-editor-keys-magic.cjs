// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-keys-magic.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — Repeat and Magic Keys
 * DESCRIPTION:
 * A layout's own repeat and magic keys in the key panel, and the magic key's
 * tables of rules: created, filled, imported from a Kawalyzer file and removed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const keys = require('../lib/mutation-layout-editor-keys.cjs');

const { onKey, mapping, applyMapping, undoStep, texts, choices } = keys;

const tables = (page) => page.doc().magic;
const tableList = (page) => page.$$('#le-magic-tables-list [data-table]');
const rules = (page) =>
	page
		.$$('#le-magic-rules tbody tr')
		.map((row) => Array.from(row.children, (cell) => cell.textContent));

/** A page where Tab is the magic key of a new table « magic ». */
async function magicKey() {
	const page = await onKey('Tab');
	applyMapping(page, 'magic');
	return page;
}

function addRule(page, after, types) {
	page.type('#le-magic-after', after);
	page.type('#le-magic-types', types);
	page.click('#le-magic-add');
}

/** Gives the hidden « Import Kawalyzer rules » input a file. */
async function importRules(page, content) {
	page.click('#le-magic-import');
	await page.chooseFiles('#le-magic-file', [{ name: 'clever.json', content }]);
}

const kawalyzer = (list) => JSON.stringify({ essentialCorrections: list });

// ===============================
// ======= 1/ Repeat key =========
// ===============================

test('a repeat key repeats the last character, or the one before it', async () => {
	const page = await onKey('Tab');
	page.choose('#le-kind', 'repeat');
	assert.deepEqual(choices(page, '#le-repeat'), [
		['1', 'The last character typed'],
		['2', 'The character before the last one (skip-repeat)']
	]);
	assert.equal(page.get('#le-repeat').value, '1');
	assert.equal(page.get('#le-repeat-own-text').value, '');
	page.click('#le-apply');
	assert.deepEqual(mapping(page, 'Tab'), { repeat: 1 });
	applyMapping(page, 'repeat', { '#le-repeat': '2', '#le-repeat-own-text': '★' });
	assert.deepEqual(mapping(page, 'Tab'), { repeat: 2, text: '★' });
	assert.equal(page.get('#le-kind').value, 'repeat');
	assert.equal(page.get('#le-repeat').value, '2');
	assert.equal(page.get('#le-repeat-own-text').value, '★');
});

// ===============================
// ======= 2/ Magic key ==========
// ===============================

test('a first magic key names a table « magic », created with it', async () => {
	const page = await onKey('Tab');
	page.choose('#le-kind', 'magic');
	assert.equal(page.get('#le-magic-table').value, 'magic');
	assert.equal(page.get('#le-magic-own-text').value, '');
	assert.equal(page.$('#le-magic'), null);
	assert.equal(page.$('#le-magic-tables-list'), null);
	assert.equal(
		page.text('.le-mapping-fields .le-note'),
		'After the text typed, the magic key types the text of the rule that matches. A table exists without any key: create it here, or name it on a key.'
	);
	page.click('#le-apply');
	assert.deepEqual(mapping(page, 'Tab'), { magic: 'magic' });
	assert.deepEqual(tables(page), [{ id: 'magic', fallback: '', rules: [] }]);
	assert.equal(page.text('#le-magic-title'), 'Rules of the table magic');
});

test('a magic key may type its own character, and names its table trimmed', async () => {
	const page = await onKey('Tab');
	applyMapping(page, 'magic', { '#le-magic-table': ' stars ', '#le-magic-own-text': '★' });
	assert.deepEqual(mapping(page, 'Tab'), { magic: 'stars', text: '★' });
	await page.selectKey('KeyA');
	await page.selectKey('Tab');
	assert.equal(page.get('#le-magic-table').value, 'stars');
	assert.equal(page.get('#le-magic-own-text').value, '★');
	await page.selectKey('KeyA');
	page.choose('#le-kind', 'magic');
	assert.equal(page.get('#le-magic-table').value, 'stars');
	assert.equal(page.get('#le-magic-own-text').value, '');
	assert.deepEqual(
		page.$$('#le-magic-tables option').map((option) => option.getAttribute('value')),
		['stars']
	);
});

test('a table is created without a key, and removed while none names it', async () => {
	const page = await onKey('Tab');
	page.choose('#le-kind', 'magic');
	page.type('#le-magic-table', ' extra ');
	page.click('#le-magic-table-add');
	assert.deepEqual(tables(page), [{ id: 'extra', fallback: '', rules: [] }]);
	assert.equal(undoStep(page), 'change the magic key table extra');
	page.choose('#le-kind', 'magic');
	const [remove] = tableList(page);
	assert.equal(remove.textContent, 'Remove');
	assert.equal(remove.getAttribute('aria-label'), 'Remove the table extra');
	assert.equal(remove.getAttribute('title'), '');
	assert.equal(remove.disabled, false);
	page.click(remove);
	assert.equal(tables(page), undefined);
	assert.equal(undoStep(page), 'change the magic key table extra');
});

test('a table a key types cannot be removed, and says why', async () => {
	const page = await magicKey();
	const [remove] = tableList(page);
	assert.equal(remove.disabled, true);
	assert.equal(remove.getAttribute('title'), 'A key still types this table.');
});

// ===============================
// ======= 3/ Rules ==============
// ===============================

test('rules and the default text are added, listed and removed', async () => {
	const page = await magicKey();
	assert.deepEqual(rules(page), [['No rule yet.']]);
	addRule(page, 'é', 'e');
	addRule(page, 's', 'c');
	assert.deepEqual(tables(page)[0].rules, [
		{ after: 'é', types: 'e' },
		{ after: 's', types: 'c' }
	]);
	assert.deepEqual(rules(page), [
		['é', 'e', 'Remove'],
		['s', 'c', 'Remove']
	]);
	assert.equal(undoStep(page), 'change the magic key table magic');
	const [first] = page.$$('#le-magic-rules button');
	assert.equal(first.getAttribute('aria-label'), 'Remove the rule after é');
	page.click(first);
	assert.deepEqual(tables(page)[0].rules, [{ after: 's', types: 'c' }]);
	page.type('#le-magic-fallback', 'à');
	page.click('#le-magic-fallback-apply');
	assert.equal(tables(page)[0].fallback, 'à');
	assert.equal(page.get('#le-magic-fallback').value, 'à');
});

test('rules that type a text are counted for the analysis', async () => {
	const page = await magicKey();
	addRule(page, 'é', 'e');
	assert.equal(page.$('#le-magic-text-rules'), null);
	addRule(page, 'm', 'ent');
	assert.equal(
		page.text('#le-magic-text-rules'),
		"1 rule(s) of this table type a text. The analysis counts one press for each, from the corpus's three-character counts."
	);
});

test('a Kawalyzer file replaces the rules and lists what it left out', async () => {
	const page = await magicKey();
	addRule(page, 'z', 'z');
	await importRules(
		page,
		kawalyzer([
			{ keys: 'é#', text: 'ée' },
			{ keys: '#', text: 'à' },
			{ keys: 'ab$', text: 'abc' }
		])
	);
	assert.deepEqual(tables(page)[0].rules, [{ after: 'é', types: 'e' }]);
	assert.equal(tables(page)[0].fallback, 'à');
	assert.equal(page.text('#le-magic-imported p'), 'Rules read: 2. Left out: 1.');
	assert.deepEqual(texts(page, '#le-magic-skipped li'), [
		'abc (ab$): not typed by characters then the magic key'
	]);
	assert.equal(undoStep(page), 'change the magic key table magic');
	addRule(page, 's', 'c');
	assert.equal(page.$('#le-magic-imported'), null);
});

test('a file with no default text keeps the table’s, with nothing left out', async () => {
	const page = await magicKey();
	page.type('#le-magic-fallback', 'o');
	page.click('#le-magic-fallback-apply');
	await importRules(page, kawalyzer([{ keys: 's#', text: 'sc' }]));
	assert.equal(tables(page)[0].fallback, 'o');
	assert.equal(page.text('#le-magic-imported p'), 'Rules read: 1. Left out: 0.');
	assert.equal(page.$('#le-magic-skipped'), null);
});

test('a file that is no rule list is refused, and the rules stay', async () => {
	const page = await magicKey();
	addRule(page, 'é', 'e');
	await importRules(page, '{"other": []}');
	assert.equal(page.message().kind, 'error');
	assert.deepEqual(tables(page)[0].rules, [{ after: 'é', types: 'e' }]);
	assert.equal(page.$('#le-magic-imported'), null);
});

test('the board draws the repeat and magic keys with the boards’ labels', async () => {
	const page = await onKey('Tab');
	const drawn = () => page.get('#le-board [data-code="Tab"] .keyviz-legend').textContent;
	applyMapping(page, 'repeat');
	assert.equal(drawn(), '↻');
	applyMapping(page, 'repeat', { '#le-repeat': '2' });
	assert.equal(drawn(), '↻²');
	applyMapping(page, 'magic');
	assert.equal(drawn(), '◆');
});
