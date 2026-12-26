// tools/test/test-mutation-import-adapters-a-textexpander.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import TextExpander Adapter Tests
 * DESCRIPTION:
 * A TextExpander group (property list, printable HTML, CSV) read as the user
 * imports it: each abbreviation, text, label and group becomes an entry, each
 * % macro is translated or listed as lost, and snippets the app cannot type
 * are reported.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { read, score, outcomes } = require('./support/mutation-import-adapters-a.cjs');

const escaped = (text) => text.replace(/&/g, '&amp;').replace(/</g, '&lt;');
const value = (content) => {
	if (typeof content === 'number') return `<integer>${content}</integer>`;
	if (typeof content === 'string') return `<string>${escaped(content)}</string>`;
	if (Array.isArray(content)) return `<array>${content.map(value).join('')}</array>`;
	const entries = Object.entries(content).map(([key, child]) => `<key>${key}</key>${value(child)}`);
	return `<dict>${entries.join('')}</dict>`;
};
const plist = (content) => `<?xml version="1.0"?><plist version="1.0">${value(content)}</plist>`;
const group = (document, name = 'Work.textexpander') =>
	read('textexpander', name, { [name]: plist(document) });

/** Asserts what each body becomes, in order. */
function translates(cases) {
	const snippetsTE2 = cases.map(([plainText], i) => ({ abbreviation: `k${i}`, plainText }));
	const got = outcomes(group({ snippetsTE2 }));
	cases.forEach(([body, expected], index) => assert.equal(got[`k${index}`], expected, body));
}

// ====================================
// ======= 1/ Macros ==================
// ====================================

const unsupported = (macro) => `lost unsupported_variable ${macro}`;
const keys = {
	enter: 'Enter',
	return: 'Enter',
	Tab: 'Tab',
	esc: 'Escape',
	escape: 'Escape',
	left: 'Left',
	right: 'Right',
	up: 'Up',
	down: 'Down',
	home: 'Home',
	end: 'End',
	delete: 'Delete',
	backspace: 'Backspace',
	space: 'Space'
};

translates([
	['%clipboard', '{clipboard}'],
	['a%|b', 'a{cursor}b'],
	['100%% sure', '100% sure'],
	['100% sure', '100% sure'],
	// A doubled percent protects what follows from being read as a macro.
	['%%Y', '%Y'],
	['%%| %|', '%| {cursor}'],
	...Object.entries(keys).map(([name, key]) => [`%key:${name}%`, `{${key}}`]),
	['%key:f5%', unsupported('%key:f5%')],
	['%filltext:name=x%', 'lost form %filltext:name=x%'],
	['%fillpopup:name=x:a:b%', 'lost form %fillpopup:name=x:a:b%'],
	['%snippet:;sig%', 'lost nested_snippet %snippet:;sig%'],
	['%Y', '{datetime:YYYY}'],
	['%d/%m/%Y', '{datetime:DD/MM/YYYY}'],
	['%A %e %B %Y', '{datetime:dddd DD MMMM YYYY}'],
	['%H:%M:%S', '{datetime:HH:mm:ss}'],
	['%d, %m', '{datetime:DD\\, MM}'],
	['%d | %m', '{datetime:DD \\| MM}'],
	['%d~%m=%y', '{datetime:DD\\~MM\\=YY}'],
	['%@+1Y%Y', '{datetime:+1y,YYYY}'],
	['%@-2M%Y', '{datetime:-2m,YYYY}'],
	['%@+3D%d', '{datetime:+3d,DD}'],
	['%@+1h%@+2m%@-3s%H', '{datetime:+1h+2min-3s,HH}'],
	['%d\nthen %m', '{datetime:DD}\nthen {datetime:MM}'],
	['%d and then %m', '{datetime:DD} and then {datetime:MM}']
]);

// A token with no exact twin flags the entry.
{
	const result = group({ snippetsTE2: [{ abbreviation: 'e', plainText: '%e' }] });
	assert.deepEqual(result.items[0].lookalikes, ['date_token_approximated']);
}

// ====================================
// ======= 2/ Property List Fields ====
// ====================================

{
	const result = group({
		groupInfo: { groupName: 'Mail' },
		snippetsTE2: [
			{ abbreviation: ';a', plainText: 'A', label: 'Alpha', snippetType: 0, abbreviationMode: 0 },
			{ abbreviation: ';b', plainText: 'B', snippetType: 1, abbreviationMode: 1 },
			{ abbreviation: ';c', plainText: 'C', abbreviationMode: 2 },
			{ abbreviation: ';scpt', plainText: 'beep', snippetType: 2 },
			{ abbreviation: ';sh', plainText: 'ls', snippetType: 3 },
			{ abbreviation: ';pic', snippetType: 4 },
			'text',
			{ plainText: 'no abbreviation', label: 'Loose' },
			{ abbreviation: ';void' }
		]
	});
	assert.deepEqual(
		result.items.map((item) => [
			item.trigger,
			item.output,
			item.label,
			item.category,
			item.flags.is_case_sensitive,
			item.lookalikes,
			item.where.split('#')[1]
		]),
		[
			[';a', 'A', 'Alpha', ['Mail'], true, [], '1'],
			[';b', 'B', '', ['Mail'], false, [], '2'],
			[';c', 'C', '', ['Mail'], false, ['case_propagation'], '3']
		]
	);
	assert.deepEqual(
		result.skipped.map((row) => [row.code, row.label, row.where.split('#')[1]]),
		[
			['script', ';scpt', '4'],
			['script', ';sh', '5'],
			['image', ';pic', '6'],
			['no_trigger', 'Loose', '8'],
			['empty_output', ';void', '9']
		]
	);
	assert.deepEqual(
		result.warnings.map((row) => [row.code, row.where.split('#')[1]]),
		[
			['rich_text_flattened', '2'],
			['unreadable_entry', '7']
		]
	);
}

// Without a group name the file names the category, without its extension.
for (const name of ['Home.textexpander', 'Home.XML', 'Home.plist']) {
	const result = group({ snippetsTE2: [{ abbreviation: 'a', plainText: 'A' }] }, name);
	assert.deepEqual(result.items[0].category, ['Home'], name);
}

{
	const result = read('textexpander', 'folder', {
		// Cut off in the middle of its first snippet.
		'bad.textexpander': plist({ snippetsTE2: [{ abbreviation: 'a' }] }).slice(0, -30),
		'other.plist': plist({ name: 'x' }),
		'empty.plist': plist({ snippetsTE2: [] })
	});
	assert.deepEqual(result.warnings, [
		{ code: 'unreadable_entry', where: 'bad.textexpander', detail: null }
	]);
	assert.deepEqual(result.items, []);
}

// ====================================
// ======= 3/ HTML and CSV ============
// ====================================

{
	const html =
		'<title>TextExpander</title><TABLE class="s">' +
		'<tr><th>Abbreviation</th><th>Content</th></tr>' +
		'<tr id="1"><td> ;hi </td><td class="c">Hello &amp; %| bye</td></tr>' +
		'<tr><td>;one cell</td></tr></TABLE>';
	for (const name of ['Sheet.html', 'Sheet.htm']) {
		const result = read('textexpander', name, { [name]: html });
		assert.deepEqual(
			result.items.map((item) => [item.trigger, item.output, item.category, item.where]),
			[[';hi', 'Hello & {cursor} bye', ['Sheet'], `${name}#2`]],
			name
		);
		assert.deepEqual(result.skipped, []);
		assert.deepEqual(result.warnings, []);
	}
}

{
	const result = read('textexpander', 'Notes.csv', { 'Notes.csv': ';cb,%clipboard,Paste\n' });
	assert.deepEqual(
		result.items.map((item) => [item.trigger, item.output, item.label, item.category]),
		[[';cb', '{clipboard}', 'Paste', ['Notes']]]
	);
}

// ====================================
// ======= 4/ Recognition =============
// ====================================

const found = (name, text) => score('textexpander', name, { [name]: text });
const marker = '<key>snippetsTE2</key>';
for (const name of ['a.textexpander', 'a.xml', 'a.plist'])
	assert.equal(found(name, marker), 0.99, name);
for (const name of ['a.html', 'a.htm'])
	assert.equal(found(name, 'textexpander <table>'), 0.99, name);
assert.equal(found('a.txt', marker), 0);
assert.equal(found('a.plist', '<key>other</key>'), 0);
assert.equal(found('a.html', '<table>'), 0);
assert.equal(found('a.html', 'TextExpander'), 0);
assert.equal(found('a.xml', 'TextExpander <table>'), 0);

console.log('TextExpander import adapter: macros, fields and losses verified.');
