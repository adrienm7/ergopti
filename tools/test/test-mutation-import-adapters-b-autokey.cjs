// tools/test/test-mutation-import-adapters-b-autokey.cjs

/**
 * ==============================================================================
 * MODULE: AutoKey Import Test
 * DESCRIPTION:
 * States what the import makes of an AutoKey data folder: phrases and their
 * options, folders as categories, the cursor and date macros, and what it
 * lists or warns about instead of importing.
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

const meta = (abbreviation, rest = {}) =>
	JSON.stringify({
		type: 'phrase',
		abbreviation: { abbreviations: ['ab'], ...abbreviation },
		...rest
	});
/** One phrase of the folder « data/Work ». */
const phrase = (body, abbreviation, rest) =>
	read('autokey', {
		'data/Work/.p.json': meta(abbreviation || {}, rest),
		'data/Work/p.txt': body
	});

run('AutoKey', [
	[
		'a folder of descriptions is recognized',
		() => {
			for (const type of ['phrase', 'script'])
				assert.equal(
					scoreOf('autokey', { 'd/.p.json': meta({}, { type }), 'd/p.txt': 'x' }),
					0.95,
					type
				);
		}
	],
	[
		'JSON that is not a hidden phrase description is not',
		() => {
			assert.equal(scoreOf('autokey', { 'd/p.json': meta({}) }), 0);
			assert.equal(scoreOf('autokey', { 'd/.p.json': '{"abbreviation": {}}' }), 0);
			assert.equal(scoreOf('autokey', { 'd/.p.json': '{"type": "phrase"}' }), 0);
			assert.equal(
				scoreOf('autokey', { 'd/.p.json': '{"type": "folder", "abbreviation": {}}' }),
				0
			);
		}
	],
	[
		'the options of a phrase become the options of its hotstring',
		() => {
			const plain = phrase('text').items[0];
			assert.deepEqual(plain.flags, {
				is_word: true,
				auto_expand: false,
				is_case_sensitive: false,
				final_result: false
			});
			const set = phrase('text', { triggerInside: true, immediate: true, ignoreCase: false })
				.items[0];
			assert.deepEqual(
				[set.flags.is_word, set.flags.auto_expand, set.flags.is_case_sensitive],
				[false, true, true]
			);
		}
	],
	[
		'each abbreviation imports, under the folders and the description',
		() => {
			const result = phrase('text', { abbreviations: ['a', 'b'] }, { description: 'Hello' });
			assert.deepEqual(pairs(result), [
				['a', 'text'],
				['b', 'text']
			]);
			assert.deepEqual(
				[result.items[0].category, result.items[0].label, result.items[0].where],
				[['Work'], 'Hello', 'data/Work/.p.json']
			);
		}
	],
	[
		'a phrase at the root of the folder is read, under its file name',
		() => {
			const result = read('autokey', { '.p.json': meta({}), 'p.txt': 'x' });
			assert.deepEqual(pairs(result), [['ab', 'x']]);
			assert.deepEqual([result.items[0].category, result.items[0].label], [[], 'p']);
		}
	],
	[
		'a phrase only a hotkey types is left out, and told',
		() => {
			const description = '{"type":"phrase","description":"Sign","hotkey":{"hotKey":"s"}}';
			const result = read('autokey', { 'd/.p.json': description, 'd/p.txt': 'x' });
			assert.deepEqual(result.items, []);
			assert.deepEqual(result.skipped, [
				{ code: 'no_trigger', label: 'Sign', where: 'd/.p.json', detail: null }
			]);
		}
	],
	[
		'the description of a folder is not a phrase',
		() => {
			const result = read('autokey', {
				'data/Work/.folder.json': '{"type": "folder"}',
				'data/Work/.p.json': meta({}),
				'data/Work/p.txt': 'x'
			});
			assert.deepEqual(pairs(result), [['ab', 'x']]);
			assert.deepEqual([warnings(result), skips(result)], [[], []]);
		}
	],
	[
		'<cursor> places the caret and <date> is a date',
		() => {
			assert.equal(phrase('a<cursor>b').items[0].output, 'a{cursor}b');
			assert.equal(phrase('<date format="%Y">').items[0].output, '{date:YYYY}');
			assert.equal(phrase('<date format = "%H">').items[0].output, '{date:HH}');
		}
	],
	[
		'a date without format is answered as %c',
		() => {
			const bare = phrase('<date>');
			const explicit = phrase('<date format="%c">');
			assert.deepEqual([bare.items, skips(bare)], [explicit.items, skips(explicit)]);
		}
	],
	[
		'a macro that runs code or reads the disk lists the phrase',
		() => {
			for (const macro of ['<script name="x">', '<file path="/x">', '<system command="ls">']) {
				const result = phrase(`a ${macro}`);
				assert.deepEqual(result.items, [], macro);
				assert.deepEqual(skips(result), [['script', 'ab', macro]], macro);
			}
		}
	],
	[
		'a Python script is listed under its abbreviation, its description or its name',
		() => {
			const script = (rest) => skips(phrase('print(1)', {}, { type: 'script', ...rest }));
			assert.deepEqual(script({}), [['script', 'ab', null]]);
			assert.deepEqual(script({ abbreviation: {}, description: 'Run' }), [['script', 'Run', null]]);
			assert.deepEqual(script({ abbreviation: {} }), [['script', 'p', null]]);
		}
	],
	[
		'a phrase without a list of abbreviations has no trigger',
		() => {
			for (const abbreviations of [undefined, 'ab', []]) {
				const result = phrase('text', { abbreviations });
				assert.deepEqual(result.items, []);
				assert.deepEqual(skips(result), [['no_trigger', 'p', null]]);
			}
		}
	],
	[
		'an unreadable description or a missing text is reported',
		() => {
			for (const description of ['{', 'null']) {
				const result = read('autokey', { 'd/.p.json': description, 'd/p.txt': 'x' });
				assert.deepEqual(result.items, []);
				assert.deepEqual(warnings(result), [['unreadable_entry', 'd/.p.json']], description);
			}
			const lost = read('autokey', { 'd/.p.json': meta({}) });
			assert.deepEqual(warnings(lost), [['unreadable_entry', 'd/.p.json']]);
		}
	]
]);
