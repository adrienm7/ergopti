// tools/test/test-mutation-import-adapters-a-breevy.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import Breevy Adapter Tests
 * DESCRIPTION:
 * A Breevy library read as the user imports it: each abbreviation becomes an
 * entry with its timing, case option, description and folder path, each macro
 * is translated or listed as lost, and programs, web pages and unusable
 * abbreviations are reported.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { read, score, outcomes } = require('./support/mutation-import-adapters-a.cjs');

const library = (inner) => `<?xml version="1.0"?><Breevy version="3">${inner}</Breevy>`;
const parse = (inner) => read('breevy', 'library.bvy', { 'library.bvy': library(inner) });
const escaped = (text) => text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/"/g, '&quot;');

/** Asserts what each expansion becomes, in order. */
function translates(cases) {
	const got = outcomes(
		parse(cases.map(([body], i) => `<a a="k${i}" e="${escaped(body)}"/>`).join(''))
	);
	cases.forEach(([body, expected], index) => assert.equal(got[`k${index}`], expected, body));
}

// ====================================
// ======= 1/ Macros ==================
// ====================================

const lost = (macro) => `lost unsupported_variable ${macro}`;

translates([
	['%(clipboard)', '{clipboard}'],
	['%(Clipboard)', '{clipboard}'],
	['a%(cursor)b', 'a{cursor}b'],
	['%(Day)', '{date:DD}'],
	['%(Month)', '{date:MM}'],
	['%(Year)', '{date:YYYY}'],
	['%(WeekdayName)', '{date:dddd}'],
	['%(MonthName)', '{date:MMMM}'],
	['%(#Hour)', '{date:HH}'],
	['%(Hour)', '{date:HH}'],
	['%(Minute)', '{date:mm}'],
	['%(Second)', '{date:ss}'],
	['%( day )', '{date:DD}'],
	['%(B)x%(/B)%(I)y%(/I)%(U)z%(/U)', 'xyz'],
	['%(Input Name)', 'lost form %(Input Name)'],
	['%(Abbreviation sig)', 'lost nested_snippet %(Abbreviation sig)'],
	['%(Wait 5)', lost('%(Wait 5)')],
	['%(Key enter)', '{Enter}'],
	['%(Key tab)', '{Tab}'],
	['%(Key esc)', '{Escape}'],
	['%(Key escape)', '{Escape}'],
	['%(Key left)', '{Left}'],
	['%(Key right)', '{Right}'],
	['%(Key up)', '{Up}'],
	['%(Key down)', '{Down}'],
	['%(Key home)', '{Home}'],
	['%(Key end)', '{End}'],
	['%(Key backspace)', '{Backspace}'],
	['%(Key delete)', '{Delete}'],
	['%(Key del)', '{Delete}'],
	['%(Key space)', '{Space}'],
	['%(Key Tab  3)', '{Tab 3}'],
	['%(Key tab two)', '{Tab}'],
	['%(Key f5)', lost('%(Key f5)')],
	['%(Key ab)', lost('%(Key ab)')],
	['%(Key ctrl+a)', '{key:ctrl+a}'],
	['%(Key ctrl+a 1)', '{key:ctrl+a}'],
	['%(Key ctrl+shift+z 2)', '{key:ctrl+shift+z*2}'],
	['%(Key win+left)', '{key:super+left}'],
	['%(Key alt+7)', '{key:alt+7}']
]);

// A formatting mark is dropped and the entry flagged; a plain macro is not.
{
	const result = parse('<a a="x" e="%(b)bold%(/b)"/><a a="y" e="%(day)"/>');
	assert.deepEqual(
		result.items.map((item) => item.lookalikes),
		[['option_ignored'], []]
	);
}

// ====================================
// ======= 2/ Fields and Options ======
// ====================================

{
	const result = parse(
		'<f n="All Abbreviations (3)"><f n="Mail"><f n="Work">' +
			'<a a="sg|sig2" e="Line&#10;two&#13;&amp;co" d="Signature" t="3" c="0"/>' +
			'</f><f n="Skipped" /><a a="bye" e="Bye" t="5" c="1"/></f>' +
			'<f><a a="key" e="K" t="4"/></f></f>' +
			'<a a="root" e="R"/>'
	);
	const rows = result.items.map((item) => [item.trigger, item.output, item.label, item.category]);
	assert.deepEqual(rows, [
		['sg', 'Line\ntwo&co', 'Signature', ['Mail', 'Work']],
		['sig2', 'Line\ntwo&co', 'Signature', ['Mail', 'Work']],
		['bye', 'Bye', '', ['Mail']],
		['key', 'K', '', []],
		['root', 'R', '', []]
	]);
	assert.deepEqual(
		result.items.map((item) => [item.flags.auto_expand, item.flags.is_case_sensitive]),
		[
			[true, true],
			[true, true],
			[false, false],
			[false, false],
			[false, false]
		]
	);
	// Trigger key timing is flagged, the two others are not.
	assert.deepEqual(
		result.items.map((item) => item.lookalikes),
		[[], [], [], ['option_ignored'], []]
	);
	assert.deepEqual(
		result.items.map((item) => item.where),
		[1, 1, 2, 3, 4].map((n) => `library.bvy#${n}`)
	);
}

// A folder whose name only mentions the root one later on is kept.
assert.deepEqual(parse('<f n="Old All Abbreviations"><a a="x" e="X"/></f>').items[0].category, [
	'Old All Abbreviations'
]);

// ====================================
// ======= 3/ Reported Losses =========
// ====================================

{
	const result = parse(
		'<p a="run|go" d="Program"></p><w a="site" /><w/>' +
			'<a a="noexp" d="D"/><a a="" e="text" d="Loose"/><a e="text"/><a a="|" e=""/><a a="void" e=""/>'
	);
	assert.deepEqual(
		result.skipped.map((row) => [row.code, row.label, row.where.split('#')[1]]),
		[
			['unsupported_kind', 'run', '1'],
			['unsupported_kind', 'site', '2'],
			['unsupported_kind', '', '3'],
			['no_trigger', 'Loose', '5'],
			['no_trigger', '', '6'],
			['no_trigger', '', '7'],
			['empty_output', 'void', '8']
		]
	);
	assert.deepEqual(result.warnings, [
		{ code: 'unreadable_entry', where: 'library.bvy#4', detail: null }
	]);
	assert.deepEqual(result.items, []);
}

// Other files of the same folder are left alone.
{
	const result = read('breevy', 'folder', {
		'notes.txt': '<a a="no" e="no"/>',
		'lib.bvy': library('<a a="yes" e="Yes"/>')
	});
	assert.deepEqual(
		result.items.map((item) => [item.trigger, item.where]),
		[['yes', 'lib.bvy#1']]
	);
}

// ====================================
// ======= 4/ Recognition =============
// ====================================

assert.equal(score('breevy', 'a.bvy', { 'a.bvy': library('') }), 0.99);
assert.equal(score('breevy', 'a.bvy', { 'a.bvy': '<BreevyNot></BreevyNot>' }), 0);

console.log('Breevy import adapter: macros, fields and losses verified.');
