// tools/test/test-mutation-import-plan-diagnose.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import Diagnostics Check
 * DESCRIPTION:
 * What a file nothing recognizes reports about itself, for the user to send:
 * its kind, key paths, element names and columns, bounded and never a value.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Import, same, source } = require('./support/mutation-import-plan.cjs');

/** The report of the one file of a source. */
const diagnosis = (name, text) => Import.diagnose(source({ [name]: text })).files[0];

// ====================================
// ======= 1/ Unrecognized files ======
// ====================================

{
	const xml = diagnosis('a.plist', '  <plist version="1"><dict><key>secret</key></dict></plist>');
	same(xml, {
		extension: 'plist',
		bytes: 59,
		kind: 'xml',
		elements: ['plist', 'dict', 'key']
	});
	const many = Array.from({ length: 70 }, (_, index) => `<e${index}/>`).join('');
	same(diagnosis('a.xml', many).elements, ['* (70 other names)']);
}
{
	const object = diagnosis('a.json', '{"items":{"data":[1,{"content":"secret"}]},"title":null}');
	assert.equal(object.kind, 'json');
	same(object.keys, [
		'$.items:object',
		'$.items.data:array',
		'$.items.data[]',
		'$.items.data[].content:string',
		'$.title:object'
	]);
	assert.equal(diagnosis('a.json', ' [1]').kind, 'json');
	same(diagnosis('a.json', '[1]').keys, ['$[]']);
	// Only the first entries of a list are read.
	const list = JSON.stringify([1, 2, 3, 4, 5, { name: 1 }]);
	same(diagnosis('a.json', list).keys, ['$[]']);
	const early = JSON.stringify([1, 2, 3, 4, { name: 1 }]);
	same(diagnosis('a.json', early).keys, ['$[]', '$[].name:number']);
}
{
	// The keys are bounded, inside one object as between objects.
	let deep = 1;
	for (let level = 0; level < 70; level++) deep = { data: deep };
	assert.equal(diagnosis('a.json', JSON.stringify(deep)).keys.length, 60);
	const branch = (level) =>
		level ? { data: branch(level - 1), items: branch(level - 1), title: 1 } : 1;
	assert.equal(diagnosis('a.json', JSON.stringify(branch(6))).keys.length, 60);
	assert.equal(diagnosis('a.json', JSON.stringify([branch(6), branch(6)])).keys.length, 60);
}
{
	// Anything else is described by its lines and columns, broken JSON included.
	const table = diagnosis('a.txt', 'one;two\r\n\r\nthree;four;five\n \n');
	same(table, {
		extension: 'txt',
		bytes: 29,
		kind: 'text',
		lines: 2,
		columns: [2, 3],
		delimiter: '";"'
	});
	const broken = diagnosis('a.txt', '{secret\n');
	assert.equal(broken.kind, 'text');
	assert.equal(broken.lines, 1);
	// Only the first twenty lines are sampled.
	const long = `${'a;b\n'.repeat(20)}a;b;c\n`;
	same([diagnosis('a.txt', long).columns, diagnosis('a.txt', long).lines], [[2], 21]);
	assert.ok(!JSON.stringify(broken).includes('secret'));
}
{
	// A file with control bytes is binary: nothing of it is described.
	same(diagnosis('a.bin', 'ab\u0001cd'), { extension: 'bin', bytes: 5, kind: 'binary' });
	same(diagnosis('a.bin', 'ab\u000ecd').kind, 'binary');
	assert.equal(diagnosis('a.txt', 'a\tb\f\r\n').kind, 'text', 'layout characters are text');
	assert.equal(diagnosis('a.txt', `${'a'.repeat(4096)}\u0001`).kind, 'text', 'only the start');
	assert.equal(diagnosis('a.txt', `${'a'.repeat(4095)}\u0001`).kind, 'binary');
	const two = Import.diagnose(source({ 'a.txt': 'x', 'b.bin': '\u0002' })).files;
	same(
		two.map((file) => file.kind),
		['text', 'binary']
	);
	const unknown = Import.parse(source({ 'a.zzz': '\u0002' }));
	assert.equal(unknown.format, null);
	same([unknown.source, unknown.diagnostic.files[0].kind], ['a.zzz', 'binary']);
}

// ====================================
// ======= 2/ Names it may write ======
// ====================================

{
	// A file holding one bare value is described as text, not as a structure.
	for (const bare of ['"a;b"', '123', 'true']) {
		assert.equal(diagnosis('a.txt', bare).kind, 'text', bare);
	}
}
{
	// The field names of the known exports are told as they are written, so the
	// report says which tool's shape the file has.
	const known = [
		'abbreviation abbreviationMode action author auto_expand body category children',
		'collection comboText combos content created data date description dontautoexpand',
		'enabled entries executesAsJavaScript expansion final_result flags folder folders',
		'format formatted global_vars group groupInfo groups id is_case_sensitive is_word'
	];
	for (const line of known) {
		const names = line.split(' ');
		const file = JSON.stringify(Object.fromEntries(names.map((name) => [name, 1])));
		same(
			diagnosis('a.json', file).keys,
			names.map((name) => `$.${name}:number`)
		);
	}
	for (const extension of ['xlsx', 'xml', 'yaml', 'yml', 'zip']) {
		assert.equal(diagnosis(`a.${extension}`, 'x').extension, extension);
	}
}
{
	// The bound holds when the last key listed still has something to tell.
	const fields = known59();
	const listed = (last) => diagnosis('a.json', JSON.stringify({ ...fields, ...last })).keys.length;
	assert.equal(Object.keys(fields).length, 59);
	assert.equal(listed({ words: 1 }), 60, 'an unnamed key counted after the last one');
	assert.equal(listed({ value: [1] }), 60, 'a list under the last key');
}

/** An object of 59 distinct field names the report writes. */
function known59() {
	const names = (
		'abbreviation abbreviationMode action author auto_expand body category children collection ' +
		'comboText combos content created data date description dontautoexpand enabled entries ' +
		'executesAsJavaScript expansion final_result flags folder folders format formatted ' +
		'global_vars group groupInfo groups id is_case_sensitive is_word items key keyword label ' +
		'language library list long match matches matchingMode meta modified name options output ' +
		'params phrase plainText priority replace replacement rules sections settings'
	).split(' ');
	return Object.fromEntries(names.map((name) => [name, 1]));
}

console.log('hotstring import diagnostics: OK');
