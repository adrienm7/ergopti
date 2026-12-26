// tools/test/test-mutation-import-adapters-b-tables.cjs

/**
 * ==============================================================================
 * MODULE: Plain Table, aText and AutoCorrect Import Test
 * DESCRIPTION:
 * States what the import makes of a CSV or TSV table, with each column name it
 * understands, of an aText export and of an office AutoCorrect list.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	read,
	scoreOf,
	pairs,
	skips,
	warnings,
	run
} = require('./support/mutation-import-adapters-b.cjs');

const row = (table) => {
	const result = read('csv', { 't.csv': table });
	assert.deepEqual(skips(result), [], table);
	assert.equal(result.items.length, 1, table);
	const [item] = result.items;
	return [item.trigger, item.output, item.label, item.category];
};

const HEADERS = {
	trigger: [
		'trigger',
		'abbreviation',
		'abbr',
		'keyword',
		'shortcut',
		'snippet abbreviation',
		'Déclencheur',
		'abréviation'
	],
	output: [
		'output',
		'replacement',
		'text',
		'expansion',
		'content',
		'plain text',
		'value',
		'phrase',
		'snippet',
		'remplacement',
		'texte'
	],
	label: ['label', 'name', 'description', 'title', 'nom'],
	category: ['category', 'group', 'folder', 'collection', 'section', 'catégorie', 'dossier']
};

// ====================================
// ======= 1/ Plain tables ============
// ====================================

const csv = [
	[
		'one csv, tsv or txt file of split lines is recognized',
		() => {
			for (const file of ['a.csv', 'a.tsv', 'a.txt'])
				assert.equal(scoreOf('csv', { [file]: 'a,b\n' }), 0.3, file);
			assert.equal(scoreOf('csv', { 'a.md': 'a,b\n' }), 0);
			assert.equal(scoreOf('csv', { 'a.csv': 'a,b\n', 'b.csv': 'a,b\n' }), 0);
			assert.equal(scoreOf('csv', { 'a.csv': '' }), 0);
		}
	],
	[
		'at least three lines in five must be split',
		() => {
			assert.equal(scoreOf('csv', { 'a.txt': 'a,b\nc\td\ne;f\ng\nh\n' }), 0.3);
			assert.equal(scoreOf('csv', { 'a.txt': 'a|b\n\n\nc\nd\n' }), 0);
		}
	],
	[
		'each header name finds its column, wherever it is',
		() => {
			for (const name of HEADERS.trigger)
				assert.deepEqual(row(`text,${name}\nlong,k\n`), ['k', 'long', '', []], name);
			for (const name of HEADERS.output)
				assert.deepEqual(row(`${name},trigger\nlong,k\n`), ['k', 'long', '', []], name);
			for (const name of HEADERS.label)
				assert.deepEqual(row(`${name},trigger,text\nL,k,long\n`), ['k', 'long', 'L', []], name);
			for (const name of HEADERS.category)
				assert.deepEqual(row(`${name},trigger,text\nC,k,long\n`), ['k', 'long', '', ['C']], name);
		}
	],
	[
		'without a header the columns are trigger, text and label, braces typed',
		() => assert.deepEqual(row('k,{x},L\n'), ['k', '{{}x{}}', 'L', []])
	]
];

// ====================================
// ======= 2/ aText ===================
// ====================================

const atext = [
	[
		'an aText export is never picked by detection',
		() => assert.equal(scoreOf('atext', { 'a.csv': 'k,v,n\n' }), 0)
	],
	[
		'its columns are keyword, expansion and name, under the file name',
		() => {
			const [item] = read('atext', { 'Mail.CSV': 'k,v,n\n' }).items;
			assert.deepEqual(
				[item.trigger, item.output, item.label, item.category],
				['k', 'v', 'n', ['Mail']]
			);
		}
	]
];

// ====================================
// ======= 3/ AutoCorrect =============
// ====================================

const block = (attributes) => `<block-list:block ${attributes}/>`;
const entry = (short, long, rest = '') =>
	block(`block-list:abbreviated-name="${short}" block-list:name="${long}"${rest}`);
const list = (...blocks) =>
	`<block-list:block-list>\n${blocks.join('\n')}\n</block-list:block-list>`;

const autocorrect = [
	[
		'a LibreOffice list and an Office macro export are recognized',
		() => {
			const xml = list(entry('a', 'b'));
			assert.equal(scoreOf('autocorrect', { 'DocumentList.xml': xml }), 0.98);
			assert.equal(scoreOf('autocorrect', { 'DocumentList.xml': '<other/>' }), 0);
			assert.equal(scoreOf('autocorrect', { 'other.xml': xml }), 0);
			assert.equal(scoreOf('autocorrect', { 'o.txt': '\uFEFF# Office AutoCorrect\na\tb\n' }), 0.97);
			assert.equal(scoreOf('autocorrect', { 'o.txt': 'a\tb\n' }), 0);
		}
	],
	[
		'each entry is a word trigger, under the language of the list',
		() => {
			const result = read(
				'autocorrect',
				{ 'DocumentList.xml': list(entry('abd', 'and'), entry('a&amp;', '&lt;x&gt;')) },
				'acor_fr-FR.dat'
			);
			assert.deepEqual(pairs(result), [
				['abd', 'and'],
				['a&', '<x>']
			]);
			const [first] = result.items;
			assert.deepEqual(first.category, ['AutoCorrect fr-FR']);
			assert.deepEqual(
				[first.flags.is_word, first.flags.auto_expand, first.where],
				[true, false, 'DocumentList.xml#1']
			);
		}
	],
	[
		'an entry missing an attribute is listed',
		() => {
			const result = read('autocorrect', {
				'DocumentList.xml': list(
					block('block-list:abbreviated-name="e"'),
					block('block-list:name="n"')
				)
			});
			assert.deepEqual(result.items, []);
			assert.deepEqual(skips(result), [
				['empty_output', 'e', null],
				['no_trigger', '', null]
			]);
		}
	],
	[
		'a formatted entry is listed, its plain neighbors import',
		() => {
			const packaged = ' block-list:package-name="p"';
			const formatted = ' block-list:unformatted-text="false"';
			const result = read('autocorrect', {
				'DocumentList.xml': list(
					entry('f', 'F', packaged + formatted),
					entry('p', 'P', packaged + ' block-list:unformatted-text="true"'),
					entry('q', 'Q', formatted)
				)
			});
			assert.deepEqual(skips(result), [['unsupported_kind', 'f', null]]);
			assert.deepEqual(pairs(result), [
				['p', 'P'],
				['q', 'Q']
			]);
		}
	],
	[
		'only the list and Office exports of a source are read',
		() => {
			const result = read('autocorrect', {
				'DocumentList.xml': list(entry('a', 'b')),
				'mimetype.txt': 'x\ty\n'
			});
			assert.deepEqual(pairs(result), [['a', 'b']]);
			assert.deepEqual(result.items[0].category, ['AutoCorrect']);
		}
	],
	[
		'an Office export keeps the line numbers of the file',
		() => {
			const result = read('autocorrect', { 'o.txt': '# Office AutoCorrect\nabd\tand\nbroken\n' });
			assert.deepEqual(pairs(result), [['abd', 'and']]);
			assert.equal(result.items[0].where, 'o.txt:2');
			assert.deepEqual(warnings(result), [['unreadable_line', 'o.txt:3']]);
		}
	]
];

run('Tables, aText and AutoCorrect', [...csv, ...atext, ...autocorrect]);
