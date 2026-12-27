// tools/test/test-mutation-import-adapters-b-markers.cjs

/**
 * ==============================================================================
 * MODULE: PhraseExpress and Typinator Import Test
 * DESCRIPTION:
 * States what the import makes of a PhraseExpress table and of a Typinator
 * export: which tables are recognized, each macro or marker that translates
 * and each one that lists the snippet.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { read, scoreOf, pairs, skips, run } = require('./support/mutation-import-adapters-b.cjs');

const phraseExpress = (table) => read('phraseexpress', { 'p.tsv': table });
const typinator = (table, file = 'My set.txt') => read('typinator', { [file]: table });
const one = (result) => {
	assert.deepEqual(skips(result), []);
	assert.equal(result.items.length, 1);
	return result.items[0];
};
const refused = (reader, cases) => {
	for (const [macro, code] of cases) {
		const result = reader(`k\ta ${macro}\n`);
		assert.deepEqual(result.items, [], macro);
		assert.deepEqual(skips(result), [[code, 'k', macro]], macro);
	}
};

// ====================================
// ======= 1/ PhraseExpress ===========
// ====================================

const KEYS = {
	tab: 'Tab',
	enter: 'Enter',
	esc: 'Escape',
	left: 'Left',
	right: 'Right',
	up: 'Up',
	down: 'Down',
	home: 'Home',
	end: 'End',
	bksp: 'Backspace',
	del: 'Delete',
	space: 'Space'
};

const phraseExpressCases = [
	[
		'a table showing its macros is recognized, a plain one is not',
		() => {
			for (const macro of ['{#insertclipboard}', '{#autotext x}', '{#Input -head a}'])
				assert.equal(scoreOf('phraseexpress', { 'p.tsv': `k\t${macro}\n` }), 0.6, macro);
			assert.equal(scoreOf('phraseexpress', { 'p.tsv': 'k\t{#TAB}\n' }), 0);
			assert.equal(
				scoreOf('phraseexpress', { 'a.tsv': 'k\t{#input}\n', 'b.tsv': 'k\t{#input}\n' }),
				0
			);
		}
	],
	[
		'each key macro presses its key',
		() => {
			for (const [macro, key] of Object.entries(KEYS))
				assert.equal(
					one(phraseExpress(`k\ta{#${macro.toUpperCase()}}\n`)).output,
					`a{${key}}`,
					macro
				);
		}
	],
	[
		'-count repeats a key',
		() => assert.equal(one(phraseExpress('k\ta{#LEFT -count 3}\n')).output, 'a{Left 3}')
	],
	[
		'the clipboard macro is the clipboard',
		() => assert.equal(one(phraseExpress('k\t{#insertclipboard}\n')).output, '{clipboard}')
	],
	[
		'a macro that asks, nests or computes lists the phrase',
		() =>
			refused(phraseExpress, [
				['{#input -head Name}', 'form'],
				['{#formtext}', 'form'],
				['{#autotext sig}', 'nested_snippet'],
				['{#insert sig}', 'nested_snippet'],
				['{#calc 1+1}', 'unsupported_variable']
			])
	],
	[
		'a header names the columns in any order',
		() => {
			for (const trigger of ['autotext', 'Abbreviation'])
				for (const output of ['phrase', 'content', 'text'])
					for (const label of ['description', 'name']) {
						const item = one(
							phraseExpress(`Folder\t${label}\t${output}\t${trigger}\nA\tL\tO\tT\n`)
						);
						assert.deepEqual(
							[item.trigger, item.output, item.label, item.category],
							['T', 'O', 'L', ['A']],
							`${trigger} ${output} ${label}`
						);
					}
		}
	],
	[
		'without a header the columns are autotext, phrase and description',
		() => {
			const item = one(phraseExpress('t\to\tl\n'));
			assert.deepEqual([item.trigger, item.output, item.label], ['t', 'o', 'l']);
		}
	]
];

// ====================================
// ======= 2/ Typinator ===============
// ====================================

const DATES = {
	YYYY: 'YYYY',
	YY: 'YY',
	MM: 'MM',
	M: 'MM',
	DD: 'DD',
	D: 'DD',
	NN: 'MMMM',
	hh: 'HH',
	mm: 'mm',
	ss: 'ss'
};

const typinatorCases = [
	[
		'an export showing its markers is recognized, a plain one is not',
		() => {
			for (const marker of ['{clip}', '{{?Name}}', '{YYYY}', '{/AppleScript x}', '{/Uppercase}'])
				assert.equal(scoreOf('typinator', { 't.txt': `k\t${marker}\n` }), 0.6, marker);
			assert.equal(scoreOf('typinator', { 't.txt': 'k\t{tab}\n' }), 0);
			assert.equal(scoreOf('typinator', { 'a.txt': 'k\t{clip}\n', 'b.txt': 'k\t{clip}\n' }), 0);
		}
	],
	[
		'each date marker writes its part of the date, one-digit ones flagged',
		() => {
			for (const [marker, token] of Object.entries(DATES)) {
				const item = one(typinator(`k\t{${marker}}\n`));
				assert.equal(item.output, `{date:${token}}`, marker);
				const flagged = marker === 'M' || marker === 'D';
				assert.deepEqual(item.lookalikes, flagged ? ['date_token_approximated'] : [], marker);
			}
		}
	],
	[
		'{clip}, {tab} and {return} are the clipboard and two keys',
		() => {
			assert.equal(one(typinator('k\t{clip}\n')).output, '{clipboard}');
			assert.equal(one(typinator('k\ta{tab}b{return}\n')).output, 'a{Tab}b{Enter}');
		}
	],
	[
		'a marker that asks, nests or runs code lists the snippet',
		() =>
			refused(typinator, [
				['{{?Name}}', 'form'],
				['{"sig"}', 'nested_snippet'],
				['{/AppleScript beep}', 'script']
			])
	],
	[
		'the set file name is the category',
		() => {
			for (const file of ['My set.txt', 'My set.TSV', 'My set.csv']) {
				const result = typinator('k\tx\n', file);
				assert.deepEqual(pairs(result), [['k', 'x']]);
				assert.deepEqual(result.items[0].category, ['My set'], file);
			}
		}
	]
];

run('PhraseExpress and Typinator', [...phraseExpressCases, ...typinatorCases]);
