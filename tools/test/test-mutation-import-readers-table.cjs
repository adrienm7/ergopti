// tools/test/test-mutation-import-readers-table.cjs

/**
 * ==============================================================================
 * MODULE: Import Delimited Table Test
 * DESCRIPTION:
 * Parses CSV and TSV text with its quotes and line endings, guesses the
 * separator, and reads tables with and without a header row, down to what the
 * preview lists for each row.
 *
 * ROOT CAUSE ENCODED:
 * A wrong separator, a row cut at a quoted line break or a header read as data
 * imports other hotstrings than the ones the file holds.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadReaders, plain } = require('./support/mutation-import-readers.cjs');

const { parts, Import } = loadReaders();

// ====================================
// ======= 1/ Cells and rows ==========
// ====================================

const rows = (text, delimiter = ',') =>
	plain(parts.parseDelimited(text, delimiter)).map((row) => [row.line, ...row.cells]);
const gives = (text, expected, delimiter) =>
	assert.deepEqual(rows(text, delimiter), expected, JSON.stringify(text));

gives('', []);
gives('a,b', [[1, 'a', 'b']]);
gives('a,b\n', [[1, 'a', 'b']]);
for (const end of ['\n', '\r\n', '\r'])
	gives(`a,b${end}c,d${end}${end}e,f${end}`, [
		[1, 'a', 'b'],
		[2, 'c', 'd'],
		[4, 'e', 'f']
	]);
gives('a\n\rb', [
	[1, 'a'],
	[3, 'b']
]);
gives('"a,1","say ""hi""","x\ny"\nz,w', [
	[1, 'a,1', 'say "hi"', 'x\ny'],
	[3, 'z', 'w']
]);
gives('"a\r\nb",c\r\nd,e', [
	[1, 'a\r\nb', 'c'],
	[3, 'd', 'e']
]);
gives('""', [[1, '']]);
gives('a"b",c"', [[1, 'a"b"', 'c"']]);
gives('a,', [[1, 'a', '']]);
gives(',', [[1, '', '']]);
gives('"open,\nand never closed', [[1, 'open,\nand never closed']]);
gives('a\tb c,d', [[1, 'a', 'b c,d']], '\t');

// ====================================
// ======= 2/ Separator ===============
// ====================================

const guesses = (text, delimiter) =>
	assert.equal(Import.guessDelimiter(text), delimiter, JSON.stringify(text.slice(0, 60)));

for (const delimiter of ['\t', ';', ',', '|'])
	guesses(`a${delimiter}b\nc${delimiter}d\n`, delimiter);
guesses('', ',');
guesses('one column\nonly', ',');
guesses('a;b\nc\n', ';');
guesses('a\tb;c\n', '\t');
guesses('a;b\nc;d\ne|f|g|h\n', ';');
// The number of columns most rows have wins over a wider odd row.
guesses('a;b\na;b\nc;d,e\nf;g;h;i;j,k\n', ';');
// Between two widths as frequent, the wider one counts.
guesses('a;b\nc,d\ne,f,g\nh\n', ',');
// The first character of the file counts like the others.
guesses(';a\nb;c\nd,e\nf,g\n', ';');
// The width most rows have decides, whichever of two as frequent comes first.
guesses('a,b,c,d\na,b\na;b;c\n', ',');
// A quoted line break makes fewer rows for one separator: the share of rows
// split alike decides, never their number.
guesses('a,"q\nw;x\ny;z\nt;u\nv;s",k\nend\n', ';');
guesses('a,b\n"x;y;z\n",c\nd,e\n', ',');
// Only the start of a file is sampled.
guesses(`${'x'.repeat(8192)};y`, ',');
guesses(`${'x'.repeat(8190)};y`, ';');

// ====================================
// ======= 3/ Stray apostrophe ========
// ====================================

for (const cell of ["'=1", "'+33", "'-x", "'@me", "'007"])
	assert.deepEqual(plain(parts.stripStrayApostrophe(cell)), { value: cell.slice(1), fixed: true });
for (const cell of ["'tis", "''", "a'=b", '', "l'@"])
	assert.deepEqual(plain(parts.stripStrayApostrophe(cell)), { value: cell, fixed: false });

assert.deepEqual(
	plain(parts.readCells({ cells: ["'+a", 'b'] }, { trigger: 0, output: 1, label: 7 })),
	{ fixed: ['trigger'], trigger: '+a', output: 'b', label: '', category: '', html: '' }
);

// ====================================
// ======= 4/ Tables ==================
// ====================================

const headers = {
	trigger: ['abbreviation'],
	output: ['text'],
	label: ['name'],
	category: ['group'],
	html: ['rich']
};

/** Reads a table and answers [items, warnings] as the preview gets them. */
function read(text, extra = {}) {
	const items = [];
	const warnings = [];
	const collect = {
		item: (entry) =>
			items.push([entry.trigger, entry.label, [...entry.category], entry.where, entry.builder]),
		warn: (code, where) => warnings.push([code, where])
	};
	parts.readTable({ path: 'f.csv', text }, collect, {
		headers,
		positional: ['trigger', 'output'],
		...extra
	});
	return {
		items: items.map(([trigger, label, category, where, builder]) => [
			trigger,
			builder.build().output,
			label,
			category,
			where
		]),
		warnings
	};
}
const item = (trigger, output, line, label = '', category = []) => [
	trigger,
	output,
	label,
	category,
	`f.csv:${line}`
];

assert.deepEqual(read(''), { items: [], warnings: [] });
assert.deepEqual(read('\n\r\n'), { items: [], warnings: [] });
assert.deepEqual(read('a,b'), { items: [item('a', 'b', 1)], warnings: [] });
assert.deepEqual(
	read(' Text ,GROUP,Name,Abbreviation\nhello,Work / Mail>x\\y,Greet, hi '),
	{ items: [item('hi', 'hello', 2, 'Greet', ['Work', 'Mail', 'x', 'y'])], warnings: [] },
	'the header names the columns, in any order and case'
);
assert.deepEqual(
	read('abbreviation,note\na,b').items,
	[item('abbreviation', 'note', 1), item('a', 'b', 2)],
	'a header without a text column is no header'
);
assert.deepEqual(
	read('text,note\na,b').items,
	[item('text', 'note', 1), item('a', 'b', 2)],
	'a header without a trigger column is no header'
);
assert.deepEqual(read('a,b\nc,d', { category: ['Imported'] }).items[1], [
	'c',
	'd',
	'',
	['Imported'],
	'f.csv:2'
]);
assert.deepEqual(read('a,b\nlonely\nc,d'), {
	items: [item('a', 'b', 1), item('c', 'd', 3)],
	warnings: [['unreadable_line', 'f.csv:2']]
});
assert.deepEqual(read('rich,abbreviation\n<p>one</p><p>two</p>,a\nx\n'), {
	items: [item('a', 'one\ntwo', 2)],
	warnings: [
		['rich_text_flattened', 'f.csv:2'],
		['unreadable_line', 'f.csv:3']
	]
});
assert.deepEqual(
	read('abbreviation,text,rich\na,plain,<b>rich</b>\nb,,<i>only</i>\nc,,'),
	{
		items: [item('a', 'plain', 2), item('b', 'only', 3), item('c', '', 4)],
		warnings: [['rich_text_flattened', 'f.csv:3']]
	},
	'the plain text wins over the rich one'
);

// The apostrophe a spreadsheet adds: said once a row, for what gets typed.
const apostrophes = read(
	[
		'abbreviation,text,name,group,rich',
		"'+a,b",
		"c,'-d",
		"e,f,'=name",
		"g,h,,'@cat",
		"i,,,,'=rich",
		"j,k,,,'=rich"
	].join('\n')
);
assert.deepEqual(apostrophes.items, [
	item('+a', 'b', 2),
	item('c', '-d', 3),
	item('e', 'f', 4, '=name'),
	item('g', 'h', 5, '', ['@cat']),
	item('i', '=rich', 6),
	item('j', 'k', 7)
]);
assert.deepEqual(
	apostrophes.warnings.filter(([code]) => code === 'stray_apostrophe').map(([, where]) => where),
	['f.csv:2', 'f.csv:3', 'f.csv:5', 'f.csv:6']
);

// A reader that knows its tool's placeholders translates the text itself.
const translated = read('a,b', {
	translate: (body) => ({ builder: parts.output().text(body.toUpperCase()), skip: null })
});
assert.deepEqual(translated.items, [item('a', 'B', 1)]);

console.log('ok - import delimited tables');
