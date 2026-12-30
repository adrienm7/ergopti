// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-L3800-magic-import.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — What an Imported Rule File Says
 * DESCRIPTION:
 * The report of a Kawalyzer « Clever Keys » import into a magic table: its
 * count, its list of what was left out, and what a refused file or a refused
 * set of rules shows instead.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { onKey, applyMapping, undoStep } = require('../lib/mutation-layout-editor-keys.cjs');
const { outline } = require('../lib/mutation-l3800-outline.cjs');

/** A page where Tab is the magic key of a new, empty table « magic ». */
async function magicKey() {
	const page = await onKey('Tab');
	applyMapping(page, 'magic');
	return page;
}

async function importFile(page, content) {
	page.click('#le-magic-import');
	await page.chooseFiles('#le-magic-file', [{ name: 'clever.json', content }]);
}

const rules = (list) => JSON.stringify({ essentialCorrections: list });
const report = (page) => outline(page.get('#le-magic-imported'));

test('the report counts the default text and lists each rule left out', async () => {
	const page = await magicKey();
	await importFile(
		page,
		rules([
			{ keys: 'é#', text: 'ée' },
			{ keys: '#', text: 'à' },
			{ keys: 'ab$', text: 'abc' }
		])
	);
	assert.deepEqual(report(page), [
		'section id=le-magic-imported role=status',
		'  p "Rules read: 2. Left out: 1."',
		'  ul id=le-magic-skipped',
		'    li "abc (ab$): not typed by characters then the magic key"'
	]);
	assert.equal(undoStep(page), 'change the magic key table magic');
});

test('a default text alone counts as one rule, with no list', async () => {
	const page = await magicKey();
	await importFile(page, rules([{ keys: '#', text: 'à' }]));
	assert.deepEqual(report(page), [
		'section id=le-magic-imported role=status',
		'  p "Rules read: 1. Left out: 0."'
	]);
});

test('a file that is not JSON is refused with the place of the fault', async () => {
	const page = await magicKey();
	await importFile(page, '{');
	const { kind, text } = page.message();
	assert.equal(kind, 'error');
	assert.match(text, /^Line 1, column 2: this is not valid JSON \(json .+\)\. Check that spot /);
	assert.equal(page.$('#le-magic-imported'), null);
});

test('rules the table refuses are said, and no import is reported', async () => {
	const page = await magicKey();
	await importFile(page, rules([{ keys: 's#', text: 's\u0001' }]));
	assert.deepEqual(page.message(), {
		kind: 'error',
		text: 'A rule types a text that is neither empty nor too long. (magic[0].rules[0].types)'
	});
	assert.equal(page.$('#le-magic-imported'), null);
	assert.deepEqual(page.doc().magic[0].rules, []);
});
