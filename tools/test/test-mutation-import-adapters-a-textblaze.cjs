// tools/test/test-mutation-import-adapters-a-textblaze.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import Text Blaze Adapter Tests
 * DESCRIPTION:
 * A Text Blaze export or table read as the user imports it: each shortcut,
 * text, name and folder becomes an entry, each command is translated or listed
 * as lost, and what cannot be read is reported.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { read, score, outcomes } = require('./support/mutation-import-adapters-a.cjs');

const parse = (document) =>
	read('textblaze', 'export.json', { 'export.json': JSON.stringify(document) });

/** Asserts what each snippet text becomes, in order. */
function translates(cases) {
	const got = outcomes(parse(cases.map(([text], i) => ({ shortcut: `k${i}`, text }))));
	cases.forEach(([text, expected], index) => assert.equal(got[`k${index}`], expected, text));
}

// ====================================
// ======= 1/ Commands ================
// ====================================

const lost = (command) => `lost unsupported_variable ${command}`;

translates([
	['{clipboard}', '{clipboard}'],
	['a{cursor}b', 'a{cursor}b'],
	['{key: enter}', '{Enter}'],
	['{key: ENTER}', '{Enter}'],
	['{key: tab}', '{Tab}'],
	['{key: esc}', '{Escape}'],
	['{key: escape}', '{Escape}'],
	['{key: left}', '{Left}'],
	['{key: right}', '{Right}'],
	['{key: up}', '{Up}'],
	['{key: down}', '{Down}'],
	['{key: home}', '{Home}'],
	['{key: end}', '{End}'],
	['{key: backspace}', '{Backspace}'],
	['{key: delete}', '{Delete}'],
	['{key: space}', '{Space}'],
	['{key: f5}', lost('{key: f5}')],
	['{key}', lost('{key}')],
	['{time}', '{datetime:YYYY-MM-DD}'],
	['{time: HH:mm}', '{datetime:HH:mm}'],
	['{time: YYYY; shift=+3s}', '{datetime:+3s,YYYY}'],
	['{time: YYYY; shift=+3m}', '{datetime:+3min,YYYY}'],
	['{time: YYYY; shift=-2h}', '{datetime:-2h,YYYY}'],
	['{time: YYYY; shift=+1D}', '{datetime:+1d,YYYY}'],
	['{time: YYYY; shift=+1W}', '{datetime:+1w,YYYY}'],
	['{time: YYYY; shift=+1M}', '{datetime:+1m,YYYY}'],
	['{time: YYYY ; shift = -1Y }', '{datetime:-1y,YYYY}'],
	['{time: YYYY; shift=1D}', lost('{time: YYYY; shift=1D}')],
	['{time: YYYY; shift=+1X}', lost('{time: YYYY; shift=+1X}')],
	['{time: YYYY; shift=+1D2}', lost('{time: YYYY; shift=+1D2}')],
	['{time: YYYY; shift=x+1D}', lost('{time: YYYY; shift=x+1D}')],
	['{time: YYYY; trim=yes}', '{datetime:YYYY}'],
	['{formtext: name=who}', 'lost form {formtext: name=who}'],
	['{formmenu: a; b}', 'lost form {formmenu: a; b}'],
	['{import: /sig}', 'lost nested_snippet {import: /sig}'],
	['{=1+1}', 'lost script {=1+1}'],
	['{note: hi}', lost('{note: hi}')],
	// A key name under another command presses nothing.
	['{note: tab}', lost('{note: tab}')],
	['{if: x}', lost('{if: x}')]
]);

// ====================================
// ======= 2/ Export Fields ===========
// ====================================

{
	const result = parse({
		version: 1,
		folders: [
			{
				name: 'Mail',
				snippets: [
					{ shortcut: '/hi', name: 'Greeting', text: 'Hello' },
					{ shortcut: '/c', content: 'Content' },
					{ shortcut: '/both', text: 'Text wins', content: 'other' }
				]
			},
			{ group: [{ shortcut: '/deep', text: 'Deep' }] }
		],
		loose: { shortcut: '/root', text: 'Root' },
		empty: null,
		holes: [null, 'text'],
		count: 3
	});
	assert.deepEqual(
		result.items.map((item) => [item.trigger, item.output, item.label, item.category, item.where]),
		[
			['/hi', 'Hello', 'Greeting', ['Mail'], 'export.json#1'],
			['/c', 'Content', '', ['Mail'], 'export.json#2'],
			['/both', 'Text wins', '', ['Mail'], 'export.json#3'],
			['/deep', 'Deep', '', [], 'export.json#4'],
			['/root', 'Root', '', [], 'export.json#5']
		]
	);
}

// An object that carries a shortcut but no text is not a snippet: its
// children are read, under the folder around it and not under its own name.
{
	const result = parse({
		name: 'Top',
		items: [{ shortcut: '/x', name: 'Not a folder', more: [{ shortcut: '/y', text: 'Y' }] }]
	});
	assert.deepEqual(
		result.items.map((item) => [item.trigger, item.category]),
		[['/y', ['Top']]]
	);
}

// A numeric folder name is not a folder name; a shortcut that is not text is
// not a shortcut.
{
	const result = parse({
		name: 'Top',
		child: {
			name: 7,
			list: [
				{ shortcut: '/n', text: 'N' },
				{ shortcut: 9, text: 'no' }
			]
		}
	});
	assert.deepEqual(
		result.items.map((item) => [item.trigger, item.category]),
		[['/n', ['Top']]]
	);
	assert.deepEqual(result.skipped, []);
}

// ====================================
// ======= 3/ Table ===================
// ====================================

const table = (text) => read('textblaze', 'export.csv', { 'export.csv': text });
const rows = (result) =>
	result.items.map((item) => [item.trigger, item.output, item.label, item.category]);

assert.deepEqual(rows(table('Name,Folder,Text,Shortcut\nGreeting,Mail,{clipboard},/hi\n')), [
	['/hi', '{clipboard}', 'Greeting', ['Mail']]
]);
assert.deepEqual(rows(table('Snippet,Shortcut\nHello,/hi\n')), [['/hi', 'Hello', '', []]]);
assert.deepEqual(rows(table('/hi,Hello,Greeting\n/by,Bye,Parting\n')), [
	['/hi', 'Hello', 'Greeting', []],
	['/by', 'Bye', 'Parting', []]
]);

// ====================================
// ======= 4/ Reported Losses =========
// ====================================

{
	const result = read('textblaze', 'two', {
		'broken.json': '{"shortcut": ',
		'ok.json': JSON.stringify([{ shortcut: '/ok', text: 'Ok' }])
	});
	assert.deepEqual(result.warnings, [
		{ code: 'unreadable_entry', where: 'broken.json', detail: null }
	]);
	assert.deepEqual(
		result.items.map((item) => item.trigger),
		['/ok']
	);
}

// ====================================
// ======= 5/ Recognition =============
// ====================================

const found = (text) => score('textblaze', 'export.json', { 'export.json': text });
assert.equal(found('[{"shortcut": "/a"}]'), 0.7);
assert.equal(found('{"text": "{formtext: who}"}'), 0.7);
assert.equal(found('{"text": "{time : HH}"}'), 0.7);
assert.equal(found('{"text": "plain"}'), 0);

console.log('Text Blaze import adapter: commands, fields and losses verified.');
