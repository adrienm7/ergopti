// tools/test/test-editor-mutation-workspace-stored.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Workspace Stored Text Tests
 * DESCRIPTION:
 * Runs the package's workspace.js in this realm and checks
 * the stored workspace text and its refusals.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { W, invalid } = require('./lib/editor-mutation-workspace-fixtures.cjs');
const { createSuite } = require('./lib/editor-mutation-workspace-suite.cjs');

const { test, run } = createSuite('layout editor workspace stored text tests');

// ==================================
// ==================================
// ======= 1/ The stored text =======
// ==================================
// ==================================

test('the published bounds and names', () => {
	assert.equal(W.SCHEMA, 1);
	assert.equal(W.AUTOSAVE_DELAY_MS, 300);
	assert.equal(W.MAX_VERSIONS, 20);
	assert.equal(W.MAX_VERSION_NAME, 80);
	assert.equal(W.BACKUP_FILENAME, 'ergopti-studio-layouts.zip');
	for (const name of ['a.toml', 'a.TOML', 'b.keylayout', 'b.KeyLayout'])
		assert.ok(W.IMPORTED.test(name), name);
	for (const name of ['a.toml.bak', 'atoml', 'b.keylayouts', 'keylayout', 'a.zip'])
		assert.ok(!W.IMPORTED.test(name), name);
});

const version = (over) => Object.assign({ name: 'v', text: 'toml', at: 5 }, over);
const stored = (tabs, active = 0) => JSON.stringify({ schema: 1, active, tabs });
const oneTab = (versions) => [{ text: 'a', dirty: false, versions }];

test('the stored text of the tabs', () => {
	const text = W.serialize(
		[
			{ text: 'a = 1', dirty: true, versions: [] },
			{ text: 'b = 2', dirty: 'yes', extra: 'dropped' },
			{ text: 'c = 3', versions: [version({ from: 0, base: true, extra: 1 }), version({ at: 0 })] }
		],
		2
	);
	assert.deepEqual(JSON.parse(text), {
		schema: 1,
		active: 2,
		tabs: [
			{ text: 'a = 1', dirty: true },
			{ text: 'b = 2', dirty: false },
			{
				text: 'c = 3',
				dirty: false,
				versions: [
					{ name: 'v', text: 'toml', at: 5, from: 0, base: true },
					{ name: 'v', text: 'toml', at: 0 }
				]
			}
		]
	});
	assert.deepEqual(W.parse(text), {
		active: 2,
		tabs: [
			{ text: 'a = 1', dirty: true, versions: [] },
			{ text: 'b = 2', dirty: false, versions: [] },
			{
				text: 'c = 3',
				dirty: false,
				versions: [
					{ name: 'v', text: 'toml', at: 5, from: 0, base: true },
					{ name: 'v', text: 'toml', at: 0 }
				]
			}
		]
	});
});

test('what cannot be stored is refused', () => {
	const tab = { text: 'a', dirty: false };
	for (const tabs of [undefined, null, 'ab', { length: 1 }, []])
		assert.throws(() => W.serialize(tabs, 0), invalid('tabs'));
	for (const active of [-1, 1, 0.5, '0', undefined, NaN])
		assert.throws(() => W.serialize([tab], active), invalid('active'), String(active));
	for (const text of [undefined, '', 3, ['x']])
		assert.throws(() => W.serialize([tab, { text }], 0), invalid('tabs[1].text'));
	assert.throws(() => W.serialize([{ text: 'a', versions: 'x' }], 0), invalid('tabs[0].versions'));
	assert.throws(
		() => W.serialize([tab, { text: 'a', versions: [version(), version({ name: '', at: 6 })] }], 0),
		invalid('tabs[1].versions[1]')
	);
});

test('a stored workspace that does not read is refused by its first bad field', () => {
	for (const text of ['', '{', 'nope']) assert.throws(() => W.parse(text), invalid('json'), text);
	for (const text of ['null', '3', '"a"', '[]', '{}', '{"schema":2,"active":0,"tabs":[]}'])
		assert.throws(() => W.parse(text), invalid('schema'), text);
	for (const tabs of [undefined, 'ab', { length: 1 }, []])
		assert.throws(() => W.parse(stored(tabs)), invalid('tabs'));
	const good = { text: 'a', dirty: false };
	for (const bad of [
		null,
		5,
		{ dirty: false },
		{ text: '', dirty: false },
		{ text: 4, dirty: false },
		{ text: 'a' },
		{ text: 'a', dirty: 'no' }
	])
		assert.throws(() => W.parse(stored([good, bad])), invalid('tabs[1]'), JSON.stringify(bad));
	for (const active of [-1, 1, 0.5, '0', null])
		assert.throws(() => W.parse(stored([good], active)), invalid('active'), String(active));
});

test('each field of a saved version is checked', () => {
	const read = (over) => W.parse(stored(oneTab([version(over)]))).tabs[0].versions[0];
	const refused = (over) =>
		assert.throws(
			() => W.parse(stored(oneTab([version(over)]))),
			invalid('tabs[0].versions[0]'),
			JSON.stringify(over)
		);
	assert.deepEqual(read({}), { name: 'v', text: 'toml', at: 5 });
	assert.deepEqual(read({ at: 0, from: 3 }), { name: 'v', text: 'toml', at: 0, from: 3 });
	assert.deepEqual(read({ base: true }), { name: 'v', text: 'toml', at: 5, base: true });
	// The bound counts characters, not UTF-16 units.
	assert.equal(read({ name: '😀'.repeat(80) }).name, '😀'.repeat(80));
	assert.equal(read({ name: 'n'.repeat(80) }).name.length, 80);
	for (const name of [undefined, 3, ['a'], '', '  \t', 'n'.repeat(81)]) refused({ name });
	for (const text of [undefined, '', 3, ['a']]) refused({ text });
	for (const at of [undefined, -1, 1.5, '5', 2 ** 53, null]) refused({ at });
	for (const from of [-1, 1.5, '3', null, 2 ** 53]) refused({ from });
	for (const base of [false, 1, 'true', null]) refused({ base });
	assert.throws(() => W.parse(stored(oneTab([null]))), invalid('tabs[0].versions[0]'));
});

test('a tab keeps at most twenty versions, with distinct ids and one base', () => {
	const many = (n) => Array.from({ length: n }, (_, at) => version({ at }));
	assert.equal(W.parse(stored(oneTab(many(20)))).tabs[0].versions.length, 20);
	for (const versions of [many(21), 'x', null, { length: 0 }])
		assert.throws(() => W.parse(stored(oneTab(versions))), invalid('tabs[0].versions'));
	assert.throws(
		() => W.parse(stored(oneTab([version(), version({ name: 'w' })]))),
		invalid('tabs[0].versions')
	);
	assert.throws(
		() => W.parse(stored(oneTab([version({ base: true }), version({ at: 6, base: true })]))),
		invalid('tabs[0].versions')
	);
});

// ====================================

run();
