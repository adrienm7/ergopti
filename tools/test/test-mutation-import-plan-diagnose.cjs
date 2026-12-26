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
	assert.equal(diagnosis('a.xml', many).elements.length, 60);
}
{
	const object = diagnosis('a.json', '{"a":{"b":[1,{"c":"secret"}]},"d":null}');
	assert.equal(object.kind, 'json');
	same(object.keys, ['$.a:object', '$.a.b:array', '$.a.b[]', '$.a.b[].c:string', '$.d:object']);
	assert.equal(diagnosis('a.json', ' [1]').kind, 'json');
	same(diagnosis('a.json', '[1]').keys, ['$[]']);
	// Only the first entries of a list are read, and the keys are bounded.
	const list = JSON.stringify([1, 2, 3, 4, 5, { late: 1 }]);
	same(diagnosis('a.json', list).keys, ['$[]']);
	const early = JSON.stringify([1, 2, 3, 4, { fifth: 1 }]);
	same(diagnosis('a.json', early).keys, ['$[]', '$[].fifth:number']);
	const wide = Object.fromEntries(Array.from({ length: 70 }, (_, index) => [`k${index}`, {}]));
	assert.equal(diagnosis('a.json', JSON.stringify({ wide })).keys.length, 60);
	assert.equal(diagnosis('a.json', JSON.stringify(wide)).keys.length, 60);
	const nested = JSON.stringify(Array.from({ length: 70 }, (_, index) => index)).replace(
		'0',
		JSON.stringify(wide)
	);
	assert.equal(diagnosis('a.json', nested).keys.length, 60);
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

console.log('hotstring import diagnostics: OK');
