// tools/test/test-mutation-import-plan-report-privacy.cjs

/**
 * ==============================================================================
 * MODULE: Unrecognized File Report Privacy Check
 * DESCRIPTION:
 * The report a user sends about a file nothing recognizes holds no text of
 * that file: a key, element name or extension appears only when it is one of
 * the fixed structure names, whatever the file is indexed by.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Import, same, source } = require('./support/mutation-import-plan.cjs');

/** The report of the one file of a source. */
const diagnosis = (name, text) => Import.diagnose(source({ [name]: text })).files[0];
const json = (value) => diagnosis('a.json', JSON.stringify(value));

/** Fails when any of the user's words is anywhere in the report. */
function silent(report, words) {
	for (const word of words) assert.ok(!JSON.stringify(report).includes(word), `${word} is told`);
}

// ====================================
// ======= 1/ Keys ====================
// ====================================

{
	const report = json({ '@@em': 'me@example.org', brb: 'be right back', omw: 'on my way' });
	silent(report, ['@@em', 'brb', 'omw', 'example', 'way']);
	same(report.keys, ['$.*:string', '$.* (3 keys, depth 1)']);
}
{
	const report = json({ items: [{ data: { zzsig: { qqadr: 'x' }, zzdate: 2 } }] });
	silent(report, ['zzsig', 'qqadr', 'zzdate']);
	same(report.keys, [
		'$.items:array',
		'$.items[]',
		'$.items[].data:object',
		'$.items[].data.*:object',
		'$.items[].data.*.*:string',
		'$.items[].data.*.* (1 keys, depth 5)',
		'$.items[].data.*:number',
		'$.items[].data.* (2 keys, depth 4)'
	]);
}
{
	const report = json({ 'mr.jones': 1, 'say "hi"': true, q: 'x', constructor: 'y' });
	silent(report, ['jones', 'say', 'hi', '"q"', '.q', 'constructor']);
	same(report.keys, ['$.*:number', '$.*:boolean', '$.*:string', '$.* (4 keys, depth 1)']);
}

// A file laid out like a known format still tells how it is laid out.
{
	const report = json({ version: 1, snippets: [{ name: 'n', keyword: ';k', content: 'c' }] });
	same(report.keys, [
		'$.version:number',
		'$.snippets:array',
		'$.snippets[]',
		'$.snippets[].name:string',
		'$.snippets[].keyword:string',
		'$.snippets[].content:string'
	]);
}

// ====================================
// ======= 2/ Elements and names ======
// ====================================

{
	const report = diagnosis(
		'a.xml',
		'<plist><dict><MrJones>x</MrJones><![CDATA[<zzsig>]]><brb/><brb/></dict></plist>'
	);
	silent(report, ['MrJones', 'zzsig', 'brb']);
	same(report.elements, ['plist', 'dict', '* (3 other names)']);
}
{
	const report = diagnosis('notes.my secret', 'one;two');
	silent(report, ['secret', 'one', 'two']);
	assert.equal(report.extension, 'other');
	assert.equal(diagnosis('a.CSV', 'one;two').extension, 'csv');
	assert.equal(diagnosis('README', 'one;two').extension, '');
}

console.log('unrecognized file report privacy: OK');
