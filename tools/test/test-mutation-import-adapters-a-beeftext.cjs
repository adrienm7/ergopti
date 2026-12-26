// tools/test/test-mutation-import-adapters-a-beeftext.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import Beeftext Adapter Tests
 * DESCRIPTION:
 * A Beeftext comboList.json read as the user imports it: each combo becomes an
 * entry with its keyword, text, matching mode, group and state, in both the
 * current and the older spelling, each variable is translated or listed as
 * lost, and what cannot be read is reported.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { read, score, outcomes } = require('./support/mutation-import-adapters-a.cjs');

const parse = (document) =>
	read('beeftext', 'comboList.json', { 'comboList.json': JSON.stringify(document) });

/** Asserts what each snippet becomes, in order. */
function translates(cases) {
	const combos = cases.map(([snippet], i) => ({ keyword: `k${i}`, snippet }));
	const got = outcomes(parse({ combos }));
	cases.forEach(([snippet, expected], index) => assert.equal(got[`k${index}`], expected, snippet));
}

// ====================================
// ======= 1/ Variables ===============
// ====================================

const lost = (code, variable) => `lost ${code} ${variable}`;
const unsupported = (variable) => lost('unsupported_variable', variable);

translates([
	['#{clipboard}', '{clipboard}'],
	['a#{cursor}b', 'a{cursor}b'],
	['#{date}', '{date}'],
	['#{time}', '{time}'],
	['#{dateTime}', '{datetime}'],
	['#{date:yyyy}', '{date:YYYY}'],
	['#{time:HH}', '{time:HH}'],
	['#{dateTime:yyyy}', '{datetime:YYYY}'],
	['#{dateTime:HH\\:mm}', '{datetime:HH:mm}'],
	['#{dateTime:+1d:yyyy}', '{datetime:+1d,YYYY}'],
	['#{dateTime:+1y-2M+3w:yyyy}', '{datetime:+1y-2m+3w,YYYY}'],
	['#{dateTime:+1h+2m-3s:yyyy}', '{datetime:+1h+2min-3s,YYYY}'],
	['#{dateTime:+1d:}', '{datetime:+1d,YYYY-MM-DD HH:mm}'],
	['#{dateTime:soon:}', '{datetime}'],
	// A lone argument is a format, never a shift, even when it looks like one.
	["#{date:'+1d'}", '{date:[+1d]}'],
	['#{key:enter}', '{Enter}'],
	['#{key:Return}', '{Enter}'],
	['#{key:tab}', '{Tab}'],
	['#{key:escape}', '{Escape}'],
	['#{key:esc}', '{Escape}'],
	['#{key:left}', '{Left}'],
	['#{key:right}', '{Right}'],
	['#{key:up}', '{Up}'],
	['#{key:down}', '{Down}'],
	['#{key:home}', '{Home}'],
	['#{key:end}', '{End}'],
	['#{key:backspace}', '{Backspace}'],
	['#{key:delete}', '{Delete}'],
	['#{key:space}', '{Space}'],
	['#{key:tab:3}', '{Tab 3}'],
	['#{key:tab:x}', '{Tab}'],
	['#{key:f5}', unsupported('#{key:f5}')],
	['#{key}', unsupported('#{key}')],
	['#{delay:250}', '{wait:250ms}'],
	// The app has no empty pause: the snippet is listed, with that reason.
	['#{delay:0}', lost('template_refused', 'bad_duration')],
	['#{delay}', lost('template_refused', 'bad_duration')],
	['#{delay:soon}', lost('template_refused', 'bad_duration')],
	['#{input:Name}', lost('form', '#{input:Name}')],
	['#{combo:sig}', lost('nested_snippet', '#{combo:sig}')],
	['#{upper:sig}', lost('nested_snippet', '#{upper:sig}')],
	['#{lower:sig}', lost('nested_snippet', '#{lower:sig}')],
	['#{trim:sig}', lost('nested_snippet', '#{trim:sig}')],
	['#{envVar:HOME}', lost('script', '#{envVar:HOME}')],
	['#{powershell:x.ps1}', lost('script', '#{powershell:x.ps1}')],
	['#{mystery}', unsupported('#{mystery}')],
	['#{constructor}', unsupported('#{constructor}')]
]);

// ====================================
// ======= 2/ Fields and Options ======
// ====================================

{
	const result = parse({
		groups: [{ uuid: 'g1', name: 'Mail' }],
		combos: [
			{ keyword: 'a', snippet: 'A', name: 'First', group: 'g1', matchingMode: 2 },
			{ keyword: 'b', snippet: 'B', matchingMode: 1, enabled: false },
			{ keyword: 'c', snippet: 'C', matchingMode: 0, enabled: true, group: 'gone' },
			{ comboText: 'd', substitutionText: 'D', useLooseMatch: true },
			{ comboText: 'e', substitutionText: 'E', useLooseMatch: false }
		]
	});
	assert.deepEqual(
		result.items.map((item) => [
			item.trigger,
			item.output,
			item.label,
			item.category,
			item.flags.is_word,
			item.flags.auto_expand,
			item.enabled,
			item.where
		]),
		[
			['a', 'A', 'First', ['Mail'], false, true, undefined, 'comboList.json#1'],
			['b', 'B', '', [], true, true, false, 'comboList.json#2'],
			['c', 'C', '', [], true, true, undefined, 'comboList.json#3'],
			['d', 'D', '', [], false, true, undefined, 'comboList.json#4'],
			['e', 'E', '', [], true, true, undefined, 'comboList.json#5']
		]
	);
}

// ====================================
// ======= 3/ Reported Losses =========
// ====================================

{
	const result = parse({
		combos: [null, 'text', { snippet: 'no keyword', name: 'Loose' }, { keyword: 'void' }]
	});
	assert.deepEqual(
		result.warnings.map((row) => [row.code, row.where]),
		[
			['unreadable_entry', 'comboList.json#1'],
			['unreadable_entry', 'comboList.json#2']
		]
	);
	assert.deepEqual(
		result.skipped.map((row) => [row.code, row.label]),
		[
			['no_trigger', 'Loose'],
			['empty_output', 'void']
		]
	);
}

// A file that is no JSON is reported; a file without combos gives nothing; a
// file that is not JSON by name is left alone.
{
	const result = read('beeftext', 'folder', {
		'broken.json': '{',
		'other.json': '{}',
		'notes.txt': 'not json',
		'comboList.json': JSON.stringify({ combos: [{ keyword: 'ok', snippet: 'Ok' }] })
	});
	assert.deepEqual(
		result.warnings.map((row) => [row.code, row.where]),
		[['unreadable_entry', 'broken.json']]
	);
	assert.deepEqual(
		result.items.map((item) => item.trigger),
		['ok']
	);
}

// ====================================
// ======= 4/ Recognition =============
// ====================================

const found = (name, text) => score('beeftext', name, { [name]: text });
assert.equal(found('a.json', '{"combos": [{"keyword": "a"}]}'), 0.99);
assert.equal(found('a.json', '{"combos": [{"comboText": "a"}]}'), 0.99);
assert.equal(found('a.json', '{"combos": []}'), 0);
assert.equal(found('a.json', '{"keyword": "a"}'), 0);
assert.equal(found('a.txt', '{"combos": [{"keyword": "a"}]}'), 0);

console.log('Beeftext import adapter: variables, fields and losses verified.');
