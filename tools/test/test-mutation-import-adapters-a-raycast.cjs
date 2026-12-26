// tools/test/test-mutation-import-adapters-a-raycast.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import Raycast Adapter Tests
 * DESCRIPTION:
 * A Raycast snippet export read as the user imports it: each keyword, text and
 * name becomes an entry, each placeholder, argument and modifier is translated
 * or listed as lost, broken rows are reported and the file is recognized.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { read, score, outcomes } = require('./support/mutation-import-adapters-a.cjs');

const parse = (rows) => read('raycast', 'snippets.json', { 'snippets.json': JSON.stringify(rows) });

/** Asserts what each snippet text becomes, in order. */
function translates(cases) {
	const got = outcomes(parse(cases.map(([text], i) => ({ name: 'n', keyword: `k${i}`, text }))));
	cases.forEach(([text, expected], index) => assert.equal(got[`k${index}`], expected, text));
}

// ====================================
// ======= 1/ Placeholders ============
// ====================================

const lost = (code, placeholder) => `lost ${code} ${placeholder}`;
const unsupported = (placeholder) => lost('unsupported_variable', placeholder);

translates([
	['a{cursor}b', 'a{cursor}b'],
	['{clipboard}', '{clipboard}'],
	['{clipboard offset=0}', '{clipboard}'],
	['{clipboard offset=1}', '{clipboard_history:2}'],
	['{clipboard offset="2" | uppercase}', '{clipboard_history:3|upper}'],
	['{clipboard | lowercase}', '{clipboard|lower}'],
	['{clipboard | trim}', '{clipboard|trim}'],
	['{clipboard | percent-encode}', '{clipboard|urlencode}'],
	['{clipboard|trim|uppercase}', '{clipboard|trim|upper}'],
	['{clipboard | reverse}', unsupported('{clipboard | reverse}')],
	['{clipboard | trim | reverse}', unsupported('{clipboard | trim | reverse}')],
	['{selection}', '{selection}'],
	['{selection | uppercase}', '{selection|upper}'],
	['{uuid}', '{uuid}'],
	['{uuid | uppercase}', '{uuid|upper}'],
	['{date}', '{date}'],
	['{time}', '{time}'],
	['{datetime}', '{datetime}'],
	['{day}', '{weekday}'],
	['{day offset="+1d"}', unsupported('{day offset="+1d"}')],
	['{date offset="+1m"}', '{date:+1min}'],
	['{date offset="-2h"}', '{date:-2h}'],
	['{date offset="+3d"}', '{date:+3d}'],
	['{date offset="+1w"}', '{date:+1w}'],
	['{date offset="+1M"}', '{date:+1m}'],
	['{date offset=+1y}', '{date:+1y}'],
	['{date offset="1d"}', unsupported('{date offset="1d"}')],
	['{date offset="+1s"}', unsupported('{date offset="+1s"}')],
	['{date offset="+1d2"}', unsupported('{date offset="+1d2"}')],
	['{date offset="x+1d"}', unsupported('{date offset="x+1d"}')],
	['{date format="yyyy-MM-dd"}', '{date:YYYY-MM-DD}'],
	['{datetime format="HH:mm" offset="+1d"}', '{datetime:+1d,HH:mm}'],
	['{time format=HH}', '{time:HH}'],
	['{argument}', lost('form', '{argument}')],
	['{argument name="who"}', lost('form', '{argument name="who"}')],
	['{snippet name="sig"}', lost('nested_snippet', '{snippet name="sig"}')],
	['{calc}', unsupported('{calc}')],
	['{constructor}', unsupported('{constructor}')]
]);

// An older clipboard entry only approximates Raycast's history: flagged.
{
	const result = parse(
		['{clipboard offset=1}', '{clipboard}'].map((text, i) => ({
			name: 'n',
			keyword: `k${i}`,
			text
		}))
	);
	assert.deepEqual(
		result.items.map((item) => item.lookalikes),
		[['clipboard_history'], []]
	);
}

// ====================================
// ======= 2/ Fields and Losses =======
// ====================================

{
	const result = parse([
		{ name: 'Signature', keyword: ';sg', text: 'Regards' },
		{ keyword: ';x', text: 'No name' },
		null,
		{ name: 'n', keyword: ';t' },
		{ name: 'Paste only', text: 'List' },
		{ name: 'Blank', keyword: ';e', text: '' }
	]);
	const [first, second] = result.items;
	assert.deepEqual(
		[first.trigger, first.output, first.label, first.category, first.where],
		[';sg', 'Regards', 'Signature', [], 'snippets.json#1']
	);
	assert.deepEqual(first.flags, {
		is_word: false,
		auto_expand: true,
		is_case_sensitive: false,
		final_result: false
	});
	assert.equal(second.label, '');
	assert.deepEqual(
		result.warnings.map((row) => [row.code, row.where]),
		[
			['unreadable_entry', 'snippets.json#3'],
			['unreadable_entry', 'snippets.json#4']
		]
	);
	assert.deepEqual(
		result.skipped.map((row) => [row.code, row.label, row.where]),
		[
			['no_trigger', 'Paste only', 'snippets.json#5'],
			['empty_output', ';e', 'snippets.json#6']
		]
	);
}

// A file the user assigned to Raycast and that is no JSON is reported.
{
	const result = read('raycast', 'broken.json', { 'broken.json': '[{' });
	assert.deepEqual(result.warnings, [
		{ code: 'unreadable_entry', where: 'broken.json', detail: null }
	]);
	assert.deepEqual(result.items, []);
}

// ====================================
// ======= 3/ Recognition =============
// ====================================

const found = (document, name = 'a.json') =>
	score('raycast', name, {
		[name]: typeof document === 'string' ? document : JSON.stringify(document)
	});
const good = { name: 'n', text: 't' };
const keyed = { name: 'n', keyword: 'k' };
assert.equal(found([good]), 0.9);
assert.equal(found([keyed]), 0.9);
// Six rows in ten shaped is enough, under that is not.
assert.equal(found([good, good, good, null, {}]), 0.9);
assert.equal(found([good, good, {}, {}]), 0);
assert.equal(found([{ name: 'n' }]), 0);
assert.equal(found([{ text: 't', keyword: 'k' }]), 0);
assert.equal(found(['text']), 0);
assert.equal(found([]), 0);
assert.equal(found(good), 0);
assert.equal(found('[{'), 0);
assert.equal(found([good], 'a.txt'), 0);
assert.equal(
	score('raycast', 'two', { 'a.json': JSON.stringify([good]), 'b.json': JSON.stringify([good]) }),
	0
);

console.log('Raycast import adapter: placeholders, fields and losses verified.');
