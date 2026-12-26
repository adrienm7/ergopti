// tools/test/test-mutation-import-adapters-a-rockettypist.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import Rocket Typist Adapter Tests
 * DESCRIPTION:
 * A Rocket Typist export read as the user imports it: each abbreviation, text,
 * title and folder title becomes an entry, each macro is translated or listed
 * as lost, scripts, formatting and unreadable snippets are reported.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { read, score, outcomes } = require('./support/mutation-import-adapters-a.cjs');

const value = (content) => {
	if (typeof content === 'boolean') return content ? '<true/>' : '<false/>';
	if (typeof content === 'number') return `<integer>${content}</integer>`;
	if (typeof content === 'string')
		return `<string>${content.replace(/&/g, '&amp;').replace(/</g, '&lt;')}</string>`;
	if (Array.isArray(content)) return `<array>${content.map(value).join('')}</array>`;
	const entries = Object.entries(content).map(([key, child]) => `<key>${key}</key>${value(child)}`);
	return `<dict>${entries.join('')}</dict>`;
};
const plist = (content) => `<?xml version="1.0"?><plist version="1.0">${value(content)}</plist>`;
const parse = (content, name = 'Work.rtfolder') =>
	read('rockettypist', name, { [name]: plist(content) });

/** Asserts what each body becomes, in order. */
function translates(cases) {
	const snippets = cases.map(([plainText], i) => ({ abbreviation: `k${i}`, plainText }));
	const got = outcomes(parse({ snippets }));
	cases.forEach(([body, expected], index) => assert.equal(got[`k${index}`], expected, body));
}

// ====================================
// ======= 1/ Macros ==================
// ====================================

const key = (name) => `%specialKey:value=${name}:specialKey%`;
const date = (args) => `%date:${args}:date%`;
const lost = (code, macro) => `lost ${code} ${macro}`;
const form = (name) => {
	const macro = `%${name}:label=x:${name}%`;
	return [macro, lost('form', macro)];
};

translates([
	['%clipboard%', '{clipboard}'],
	['a%cursor%b', 'a{cursor}b'],
	[key('tab'), '{Tab}'],
	[key('return'), '{Enter}'],
	[key('Enter'), '{Enter}'],
	[key('escape'), '{Escape}'],
	[key('left'), '{Left}'],
	[key('right'), '{Right}'],
	[key('up'), '{Up}'],
	[key('down'), '{Down}'],
	[key('delete'), '{Backspace}'],
	[key('forwarddelete'), '{Delete}'],
	[key('space'), '{Space}'],
	[key('f5'), lost('unsupported_variable', key('f5'))],
	['%specialKey:specialKey%', lost('unsupported_variable', '%specialKey:specialKey%')],
	[date('dateLength=long'), '{date}'],
	[date('timeLength=none'), '{date}'],
	[date('dateLength=none:timeLength=short'), '{time}'],
	[date('dateLength=long:timeLength=short'), '{datetime}'],
	[date('timeLength=short'), '{datetime}'],
	[date('dateLength=none'), '{date}'],
	[date('math=1'), '{date:+1d}'],
	[date('math=-2:mathType=days'), '{date:-2d}'],
	[date('math=3:mathType=weeks'), '{date:+3w}'],
	[date('math=1:mathType=months'), '{date:+1m}'],
	[date('math=-1:mathType=years'), '{date:-1y}'],
	[date('math=0:mathType=days'), '{date}'],
	[date('math=2:mathType=hours'), '{date}'],
	['%date:date%', '{date}'],
	['%snippet:name=a:snippet%', lost('nested_snippet', '%snippet:name=a:snippet%')],
	form('textfield'),
	form('options'),
	form('textarea'),
	form('datepicker'),
	form('checkbox'),
	['%shell:x:shell%', lost('unsupported_variable', '%shell:x:shell%')],
	['%toString:toString%', lost('unsupported_variable', '%toString:toString%')],
	['100% sure %', '100% sure %']
]);

// A dynamic date only approximates the named length: flagged.
{
	const result = parse({ snippets: [{ abbreviation: 'd', plainText: date('math=1') }] });
	assert.deepEqual(result.items[0].lookalikes, ['date_token_approximated']);
}

// ====================================
// ======= 2/ Fields and Losses =======
// ====================================

{
	const result = parse({
		title: 'Work',
		snippets: [
			{ abbreviation: ';a', plainText: 'A', title: 'Alpha', formatted: false },
			{ abbreviation: ';b', plainText: 'B', formatted: true },
			{ abbreviation: ';js', plainText: 'x()', executesAsJavaScript: true },
			{ title: 'Script', executesAsJavaScript: 1 },
			{ abbreviation: ';n', plainText: 'N', executesAsJavaScript: 0 },
			'text',
			{ abbreviation: ';e', title: 'Empty' },
			{ plainText: 'no abbreviation', title: 'Loose' },
			{ plainText: 'nothing' }
		]
	});
	const rows = result.items.map((item) => [item.trigger, item.output, item.label, item.category]);
	assert.deepEqual(rows, [
		[';a', 'A', 'Alpha', ['Work']],
		[';b', 'B', '', ['Work']],
		[';n', 'N', '', ['Work']]
	]);
	assert.deepEqual(result.items[0].flags, {
		is_word: true,
		auto_expand: false,
		is_case_sensitive: false,
		final_result: false
	});
	assert.deepEqual(
		result.warnings.map((row) => [row.code, row.where]),
		[
			['rich_text_flattened', 'Work.rtfolder#2'],
			['unreadable_entry', 'Work.rtfolder#6']
		]
	);
	assert.deepEqual(
		result.skipped.map((row) => [row.code, row.label, row.where.split('#')[1]]),
		[
			['script', ';js', '3'],
			['script', 'Script', '4'],
			['empty_output', ';e', '7'],
			['no_trigger', 'Loose', '8'],
			['no_trigger', '', '9']
		]
	);
}

// A single snippet file, a folder without a title, and a file of another kind
// lying beside them.
{
	const single = parse({ abbreviation: 's', plainText: 'Solo' }, 'one.rockettypist');
	assert.deepEqual(
		single.items.map((item) => [item.trigger, item.category, item.where]),
		[['s', [], 'one.rockettypist']]
	);
	const untitled = parse({ snippets: [{ abbreviation: 'u', plainText: 'U' }] }, 'a.plist');
	assert.deepEqual(
		untitled.items.map((item) => [item.category, item.where]),
		[[[], 'a.plist#1']]
	);
	const mixed = read('rockettypist', 'folder', {
		'notes.txt': 'not a plist',
		'bad.plist': 'not a plist either',
		'one.rockettypist': plist({ abbreviation: 's', plainText: 'Solo' })
	});
	assert.deepEqual(
		mixed.warnings.map((row) => [row.code, row.where]),
		[['unreadable_entry', 'bad.plist']]
	);
	assert.deepEqual(
		mixed.items.map((item) => item.trigger),
		['s']
	);
}

// ====================================
// ======= 3/ Recognition =============
// ====================================

const found = (name, text) => score('rockettypist', name, { [name]: text });
const marked = '<key>executesAsJavaScript</key>';
assert.equal(found('a.rtfolder', marked), 0.99);
assert.equal(found('a.rockettypist', marked), 0.99);
assert.equal(found('a.plist', marked), 0.99);
assert.equal(found('a.plist', 'com.witt-software.rocket-typist'), 0.99);
assert.equal(found('a.plist', '<key>other</key>'), 0);
assert.equal(found('a.txt', marked), 0);

console.log('Rocket Typist import adapter: macros, fields and losses verified.');
