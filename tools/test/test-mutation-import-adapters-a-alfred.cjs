// tools/test/test-mutation-import-adapters-a-alfred.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import Alfred Adapter Tests
 * DESCRIPTION:
 * An Alfred snippet collection read as the user imports it: each JSON field
 * becomes the trigger, the text, the options and the category of an entry,
 * each placeholder is translated or listed as lost, and an unreadable or
 * keywordless snippet is reported.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { read, score, outcomes } = require('./support/mutation-import-adapters-a.cjs');

const snippet = (fields) => JSON.stringify({ alfredsnippet: fields });
const bodies = (list) =>
	Object.fromEntries(
		list.map((body, index) => [
			`Work/${index}.json`,
			snippet({ keyword: `k${index}`, snippet: body })
		])
	);

/** Asserts what each body becomes, in order. */
function translates(cases) {
	const result = read('alfred', 'Snippets', bodies(cases.map(([body]) => body)));
	const got = outcomes(result);
	cases.forEach(([body, expected], index) => assert.equal(got[`k${index}`], expected, body));
}

// ====================================
// ======= 1/ Placeholders ============
// ====================================

translates([
	['{clipboard}', '{clipboard}'],
	['{clipboard:0}', '{clipboard}'],
	['{clipboard:2}', '{clipboard_history:2}'],
	['{clipboard:2.0}', 'lost unsupported_variable {clipboard:2.0}'],
	['{clipboard:a1}', 'lost unsupported_variable {clipboard:a1}'],
	['{clipboard:1a}', 'lost unsupported_variable {clipboard:1a}'],
	['{clipboard.trim}', '{clipboard|trim}'],
	['{clipboard.uppercase}', '{clipboard|upper}'],
	['{clipboard.lowercase}', '{clipboard|lower}'],
	['{clipboard.capitals}', '{clipboard|title}'],
	['{clipboard.trim.uppercase}', '{clipboard|trim|upper}'],
	['{clipboard.reverse}', 'lost unsupported_variable {clipboard.reverse}'],
	['{clipboard.trim.reverse}', 'lost unsupported_variable {clipboard.trim.reverse}'],
	['a{cursor}b', 'a{cursor}b'],
	['a{cursor +1D}b', 'a{cursor}b'],
	['{snippet:other}', 'lost nested_snippet {snippet:other}'],
	['{random:UUID}', '{uuid}'],
	['{random:uuid}', '{uuid}'],
	['{random:yes,no}', '{choose:yes|no}'],
	['{random:a:1,b|2}', '{choose:a\\:1|b\\|2}'],
	['{random}', 'lost unsupported_variable {random}'],
	['{random:dice}', 'lost unsupported_variable {random:dice}'],
	['{date}', '{date}'],
	['{time}', '{time}'],
	['{datetime}', '{datetime}'],
	['{isodate}', '{date:YYYY-MM-DD}'],
	['{isodate +1D}', '{date:+1d,YYYY-MM-DD}'],
	['{date:short}', '{date}'],
	['{date:medium}', '{date}'],
	['{date:long}', '{date}'],
	['{date:full}', '{date}'],
	['{date +1D}', '{date:+1d}'],
	['{date +1Y -2M +3D}', '{date:+1y-2m+3d}'],
	['{time +1h +2m -3s}', '{time:+1h+2min-3s}'],
	['{date:dd/MM/yyyy}', '{date:DD/MM/YYYY}'],
	['{date -1D:yyyy}', '{date:-1d,YYYY}'],
	['{isodate:yyyy}', '{date:YYYY}']
]);

// A named style and a history entry only approximate Alfred: flagged.
{
	const result = read('alfred', 'Snippets', bodies(['{date:long}', '{date}', '{clipboard:1}']));
	assert.deepEqual(
		result.items.map((item) => item.lookalikes),
		[['date_token_approximated'], [], ['clipboard_history']]
	);
}

// ====================================
// ======= 2/ Fields and Options ======
// ====================================

const plist = (prefix, suffix) =>
	'<?xml version="1.0"?><plist version="1.0"><dict>' +
	(prefix ? `<key>snippetkeywordprefix</key><string>${prefix}</string>` : '') +
	(suffix ? `<key>snippetkeywordsuffix</key><string>${suffix}</string>` : '') +
	'</dict></plist>';

{
	const result = read('alfred', 'All', {
		'Mail/info.plist': plist(';', '!'),
		'Mail/a.json': snippet({ keyword: 'sig', snippet: 'Regards', name: 'Signature' }),
		'Mail/b.json': snippet({ keyword: 'hi', snippet: 'Hello', dontautoexpand: true }),
		'Other/info.plist': plist('', ''),
		'Other/c.json': snippet({ keyword: 'bye', snippet: 'Bye' })
	});
	const [first, second, third] = result.items;
	assert.deepEqual(
		[first.trigger, first.output, first.label, first.category, first.where],
		[';sig!', 'Regards', 'Signature', ['Mail'], 'Mail/a.json']
	);
	assert.deepEqual(first.flags, {
		is_word: false,
		auto_expand: true,
		is_case_sensitive: true,
		final_result: false
	});
	assert.deepEqual(second.flags, {
		is_word: true,
		auto_expand: false,
		is_case_sensitive: true,
		final_result: false
	});
	assert.equal(second.label, '');
	assert.deepEqual([third.trigger, third.category], ['bye', ['Other']]);
	assert.deepEqual(result.warnings, []);
}

// A file at the root takes the export name as its collection, without extension.
{
	const result = read('alfred', 'Replies.alfredsnippets', {
		'info.plist': plist('x', ''),
		'a.json': snippet({ keyword: 'ok', snippet: 'Fine' })
	});
	assert.deepEqual(
		result.items.map((item) => [item.trigger, item.category]),
		[['xok', ['Replies']]]
	);
	// An export whose whole name is the extension gives no category to file under.
	const unnamed = read('alfred', '.alfredsnippets', {
		'a.json': snippet({ keyword: 'ok', snippet: 'Fine' })
	});
	assert.deepEqual(
		unnamed.items.map((item) => [item.trigger, item.category]),
		[['ok', []]]
	);
}

// A nested folder names the entry after its last folder.
{
	const result = read('alfred', 'All', {
		'snippets/Deep/a.json': snippet({ keyword: 'd', snippet: 'Deep' })
	});
	assert.deepEqual(result.items[0].category, ['Deep']);
}

// ====================================
// ======= 3/ Reported Losses =========
// ====================================

{
	const result = read('alfred', 'All', {
		'Work/info.plist': 'not a plist',
		'Work/broken.json': '{ "alfredsnippet": ',
		'Work/other.json': '{"name":"x"}',
		'Work/empty.json': snippet({ snippet: 'no keyword', name: 'Loose' }),
		'Work/blank.json': snippet({ keyword: 'b' }),
		'Work/readme.txt': 'ignored'
	});
	assert.deepEqual(result.warnings, [
		{ code: 'unreadable_entry', where: 'Work/info.plist', detail: null },
		{ code: 'unreadable_entry', where: 'Work/broken.json', detail: null },
		{ code: 'unreadable_entry', where: 'Work/other.json', detail: null }
	]);
	assert.deepEqual(result.skipped, [
		{ code: 'no_trigger', label: 'Loose', where: 'Work/empty.json', detail: null },
		{ code: 'empty_output', label: 'b', where: 'Work/blank.json', detail: null }
	]);
	assert.deepEqual(result.items, []);
}

// ====================================
// ======= 4/ Recognition =============
// ====================================

assert.equal(score('alfred', 'a.json', { 'a.json': snippet({ keyword: 'a' }) }), 0.99);
assert.equal(score('alfred', 'a.json', { 'a.json': '{"keyword":"a"}' }), 0);
assert.equal(score('alfred', 'a.txt', { 'a.txt': snippet({ keyword: 'a' }) }), 0);

console.log('Alfred import adapter: placeholders, fields and losses verified.');
