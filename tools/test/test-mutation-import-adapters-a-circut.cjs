// tools/test/test-mutation-import-adapters-a-circut.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import Circut Adapter Tests
 * DESCRIPTION:
 * A Circut profile read as the user imports it: each trigger and keyword
 * becomes an entry with its expansion mode and state, each variable and filter
 * is translated or listed as lost, and unusable circuts are reported.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { read, score, outcomes } = require('./support/mutation-import-adapters-a.cjs');

const parse = (circuts) =>
	read('circut', 'Main.circutprofile', {
		'Main.circutprofile': JSON.stringify({ circuts })
	});

/** Asserts what each expanded text becomes, in order. */
function translates(cases) {
	const got = outcomes(
		parse(cases.map(([expandedText], i) => ({ trigger: `k${i}`, expandedText })))
	);
	cases.forEach(([text, expected], index) => assert.equal(got[`k${index}`], expected, text));
}

// ====================================
// ======= 1/ Variables ===============
// ====================================

const unsupported = (variable) => `lost unsupported_variable ${variable}`;

translates([
	['a{cursor}b', 'a{cursor}b'],
	['{uuid}', '{uuid}'],
	['{clipboard}', '{clipboard}'],
	['{clipboard:upper}', '{clipboard|upper}'],
	['{clipboard:lower}', '{clipboard|lower}'],
	['{clipboard:capitalize}', '{clipboard|capitalize}'],
	['{clipboard:trim}', '{clipboard|trim}'],
	['{clipboard:slug}', '{clipboard|slug}'],
	['{clipboard:reverse}', unsupported('{clipboard:reverse}')],
	['{password:12}', unsupported('{password:12}')],
	['{random:1-10}', '{random:1-10}'],
	['{random}', unsupported('{random}')],
	['{random:a-b}', unsupported('{random:a-b}')],
	['{random:1-10x}', unsupported('{random:1-10x}')],
	['{random:x1-10}', unsupported('{random:x1-10}')],
	['{date}', '{date}'],
	['{time}', '{time}'],
	['{date:short}', '{date}'],
	['{date:medium}', '{date}'],
	['{date:long}', '{date}'],
	['{date:full}', '{date}'],
	['{date+3d}', '{date:+3d}'],
	['{date-1w}', '{date:-1w}'],
	['{date+2m}', '{date:+2m}'],
	['{date+1y}', '{date:+1y}'],
	['{time+5min}', '{time:+5min}'],
	['{time-2h}', '{time:-2h}'],
	['{date+3d:long}', '{date:+3d}'],
	['{date:d MMMM}', '{date:DD MMMM}'],
	['{date+3d:yyyy}', '{date:+3d,YYYY}'],
	['{time:HH}', '{time:HH}'],
	['{{literal}}', '{{}literal{}}'],
	['{{{cursor}}}', '{{{cursor}}}'],
	['{other}', '{{}other{}}']
]);

// A named style only approximates Circut's: flagged.
{
	const result = parse(
		['{date:long}', '{date}'].map((expandedText, i) => ({ trigger: `k${i}`, expandedText }))
	);
	assert.deepEqual(
		result.items.map((item) => item.lookalikes),
		[['date_token_approximated'], []]
	);
}

// ====================================
// ======= 2/ Fields and State ========
// ====================================

{
	const result = parse([
		{ trigger: ';a', keywords: ['aa', ';a', '', 7, 'aa'], expandedText: 'A' },
		{ keywords: ['only'], expandedText: 'O', autoExpand: true, isEnabled: true, isDraft: false },
		{ trigger: ';p', keywords: 'none', expandedText: 'P', autoExpand: false },
		{ trigger: ';off', expandedText: 'F', isEnabled: false },
		{ trigger: ';draft', expandedText: 'D', isDraft: true }
	]);
	assert.deepEqual(
		result.items.map((item) => [
			item.trigger,
			item.flags.is_word,
			item.flags.auto_expand,
			item.enabled,
			item.category,
			item.where.split('#')[1]
		]),
		[
			[';a', false, true, undefined, [], '1'],
			['aa', false, true, undefined, [], '1'],
			['only', false, true, undefined, [], '2'],
			[';p', true, false, undefined, [], '3'],
			[';off', false, true, false, [], '4'],
			[';draft', false, true, false, [], '5']
		]
	);
}

// ====================================
// ======= 3/ Reported Losses =========
// ====================================

{
	const result = parse([null, 'text', { expandedText: 'no trigger' }, { trigger: ';void' }]);
	assert.deepEqual(
		result.warnings.map((row) => [row.code, row.where]),
		[
			['unreadable_entry', 'Main.circutprofile#1'],
			['unreadable_entry', 'Main.circutprofile#2']
		]
	);
	assert.deepEqual(
		result.skipped.map((row) => [row.code, row.label, row.where.split('#')[1]]),
		[
			['no_trigger', '', '3'],
			['empty_output', ';void', '4']
		]
	);
}

{
	const result = read('circut', 'two', { 'bad.json': '{', 'none.json': '{}' });
	assert.deepEqual(result.warnings, [
		{ code: 'unreadable_entry', where: 'bad.json', detail: null }
	]);
	assert.deepEqual(result.items, []);
}

// ====================================
// ======= 4/ Recognition =============
// ====================================

const found = (text) => score('circut', 'a.circutprofile', { 'a.circutprofile': text });
assert.equal(found('{"circuts": [{"expandedText": "a"}]}'), 0.99);
assert.equal(found('{"circuts": []}'), 0);
assert.equal(found('{"expandedText": "a"}'), 0);

console.log('Circut import adapter: variables, fields and losses verified.');
