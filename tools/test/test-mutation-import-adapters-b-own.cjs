// tools/test/test-mutation-import-adapters-b-own.cjs

/**
 * ==============================================================================
 * MODULE: Own Export and macOS Text Replacements Import Test
 * DESCRIPTION:
 * States that the file the editor exports reads back with every option, that a
 * damaged or hostile one is reported and runs nothing, and what the import
 * makes of the macOS Text Replacements property list.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');
const {
	read,
	scoreOf,
	pairs,
	skips,
	warnings,
	run,
	plain
} = require('./support/mutation-import-adapters-b.cjs');

const context = vm.createContext({});
vm.runInContext(
	fs.readFileSync(path.join(shared('ui'), 'hotstring_editor', 'library_export.js'), 'utf8'),
	context
);
const exporter = vm.runInContext('LIBRARY_EXPORT', context);

const FORMAT = '"format": "personal-hotstrings/1"';
const own = (sections) =>
	read('own_export', { 'x.json': JSON.stringify({ format: 'personal-hotstrings/1', sections }) });

// ====================================
// ======= 1/ The editor export =======
// ====================================

const ownExport = [
	[
		'the file the editor writes reads back with every option',
		() => {
			const entries = [
				{
					trigger: 'a "q" \\ é',
					output: 'line\n{x}',
					is_word: true,
					auto_expand: true,
					is_case_sensitive: true,
					final_result: true,
					priority: 3,
					enabled: false
				},
				{ trigger: 'b', output: '{date:YYYY}', template: true },
				{ trigger: 'c', output: 'one', template: true, alternatives: ['two'], pick: 'random' }
			];
			const { content } = exporter.build([
				{ section: { name: 'work', description: 'Work' }, entries }
			]);
			assert.equal(scoreOf('own_export', { 'x.json': content }), 1);
			const result = read('own_export', { 'x.json': content });
			assert.deepEqual([skips(result), warnings(result)], [[], []]);
			const back = result.items.map((item) => {
				const entry = { trigger: item.trigger, output: item.output };
				for (const flag of Object.keys(item.flags)) if (item.flags[flag]) entry[flag] = true;
				for (const key of ['alternatives', 'pick', 'priority', 'enabled'])
					if (item[key] !== undefined) entry[key] = item[key];
				if (item.template) entry.template = true;
				return entry;
			});
			assert.deepEqual(back, plain(entries));
			assert.deepEqual(result.items[0].category, ['Work']);
			assert.equal(result.items[2].where, 'x.json#Work:3');
		}
	],
	[
		'another JSON file is not recognized',
		() => assert.equal(scoreOf('own_export', { 'x.json': '{"format": "other/1"}' }), 0)
	],
	[
		'a damaged file is reported',
		() => {
			const result = read('own_export', { 'x.json': `{${FORMAT},` });
			assert.deepEqual(warnings(result), [['unreadable_entry', 'x.json']]);
			assert.deepEqual(result.items, []);
		}
	],
	[
		'a file without a list of sections or entries gives nothing',
		() => {
			for (const sections of [undefined, 5, {}, [null], [{ name: 'n' }], [{ entries: 4 }]]) {
				const result = own(sections);
				assert.deepEqual([result.items, warnings(result)], [[], []], JSON.stringify(sections));
			}
		}
	],
	[
		'an entry without a trigger or a text is reported, the others import',
		() => {
			const result = own([
				{
					entries: [
						null,
						{ trigger: 1, output: 'x' },
						{ trigger: 'a', output: 2 },
						{ trigger: 'ok', output: 'fine', is_word: 'yes' }
					]
				}
			]);
			assert.deepEqual(pairs(result), [['ok', 'fine']]);
			assert.deepEqual(
				warnings(result),
				[1, 2, 3].map((n) => ['unreadable_entry', `x.json#:${n}`])
			);
			const [item] = result.items;
			assert.deepEqual([item.category, item.where, item.flags.is_word], [[], 'x.json#:4', false]);
		}
	],
	[
		'an entry that runs an action is listed, never imported',
		() => {
			const result = own([{ name: 'n', entries: [{ trigger: 'a', output: 'x', action: 'open' }] }]);
			assert.deepEqual(result.items, []);
			assert.deepEqual(skips(result), [['action', 'a', 'open']]);
		}
	]
];

// ====================================
// ======= 2/ macOS replacements ======
// ====================================

const plist = (body) =>
	`<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0">${body}</plist>`;
const dict = (shortcut, phrase) =>
	`<dict>${phrase === null ? '' : `<key>phrase</key><string>${phrase}</string>`}` +
	`${shortcut === null ? '' : `<key>shortcut</key><string>${shortcut}</string>`}</dict>`;
const macos = (files) => read('macos_text_replacements', files);

const replacements = [
	[
		'a property list of shortcuts and phrases is recognized',
		() => {
			const id = 'macos_text_replacements';
			assert.equal(scoreOf(id, { 'T.plist': plist(`<array>${dict('a', 'b')}</array>`) }), 0.98);
			assert.equal(scoreOf(id, { 'T.plist': plist(`<array>${dict('a', null)}</array>`) }), 0);
			assert.equal(scoreOf(id, { 'T.plist': plist(`<array>${dict(null, 'b')}</array>`) }), 0);
			assert.equal(scoreOf(id, { 'T.xml': plist(`<array>${dict('a', 'b')}</array>`) }), 0);
		}
	],
	[
		'each replacement is a word trigger typing its phrase as written',
		() => {
			const result = macos({
				'T.plist': plist(`<array>${dict('omw', 'On {my} way')}</array>`),
				'notes.txt': 'not a list'
			});
			assert.deepEqual(pairs(result), [['omw', 'On {{}my{}} way']]);
			const [item] = result.items;
			assert.deepEqual(
				[item.flags.is_word, item.flags.auto_expand, item.where],
				[true, false, 'T.plist#1']
			);
			assert.deepEqual(warnings(result), []);
		}
	],
	[
		'an incomplete row is listed, a row that is not one reported',
		() => {
			const rows = `${dict('a', null)}${dict(null, 'b')}<string>text</string>`;
			const result = macos({ 'T.plist': plist(`<array>${rows}</array>`) });
			assert.deepEqual(result.items, []);
			assert.deepEqual(skips(result), [
				['empty_output', 'a', null],
				['no_trigger', '', null]
			]);
			assert.deepEqual(warnings(result), [['unreadable_entry', 'T.plist#3']]);
		}
	],
	[
		'a list that cannot be read or is no array is reported',
		() => {
			for (const body of ['<array><dict>', '<dict></dict>']) {
				const result = macos({ 'T.plist': plist(body) });
				assert.deepEqual(result.items, [], body);
				assert.deepEqual(warnings(result), [['unreadable_entry', 'T.plist']], body);
			}
		}
	]
];

run('Own export and macOS replacements', [...ownExport, ...replacements]);
