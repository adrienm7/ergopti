// tools/test/push_gates/file_naming.test.cjs

/**
 * ==============================================================================
 * MODULE: File Naming Units
 * DESCRIPTION:
 * Holds when a text names a repository file, one by one and through the index: the
 * two must find the same texts, or a push leaves out the check that names its file.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { rel } = require('../../lib/repo-paths.cjs');
const { createNameSearch } = require('../lib/file-naming.cjs');

/** Which of the texts name a file; `shared` basenames are those of several files. */
function naming(texts, file, shared = [], before = 8) {
	const counts = () => new Map([...shared.map((name) => [name, 2]), ['once.lua', 1]]);
	return createNameSearch(texts, counts, before)(file);
}
/** Whether one text names a file, by both searches. */
function names(text, file, shared) {
	const found = [8, 0].map((before) => naming([text], file, shared, before).length === 1);
	assert.equal(found[0], found[1], `both searches agree on ${text}`);
	return found[0];
}

test('a name only one file has is enough', () => {
	assert.equal(names("read('x/run.lua')", 'a/b/run.lua'), true);
	assert.equal(names("read('once.lua')", 'a/once.lua'), true);
	assert.equal(names("read('runner.lua')", 'a/b/run.lua'), false);
	assert.equal(names('prerun.luac', 'a/run.lua'), true, 'a longer name may be a path of it');
});

test('a name several files share needs its nearest telling folder just before it', () => {
	const file = 'top/network/engine/adapters/init.lua';
	const shared = ['init.lua'];
	assert.equal(names("'network/engine/adapters/init.lua'", file, shared), true);
	assert.equal(names("join('network', 'init.lua')", file, shared), true);
	assert.equal(names("'adapters/init.lua'", file, shared), false);
	assert.equal(names("'top/init.lua'", file, shared), false);
	assert.equal(names(`network${' '.repeat(73)}init.lua`, file, shared), true);
	assert.equal(names(`network${' '.repeat(74)}init.lua`, file, shared), false);
	assert.equal(names(`init.lua network`, file, shared), false);
	assert.equal(names(`init.lua, then network/init.lua`, file, shared), true);
	assert.equal(names("'engine/init.lua'", 'engine/ui/init.lua', shared), false, 'layers alone');
	assert.equal(names("'x/init.lua'", 'init.lua', shared), false);
	assert.equal(names("'undefined/init.lua'", 'engine/ui/init.lua', shared), false);
	for (const layer of ['engine', 'adapters', 'data', 'ui', 'native', 'ports', 'tests'])
		assert.equal(names(`'${layer}/init.lua'`, `top/${layer}/init.lua`, shared), false, layer);
});

test('a test kept beside its module is told apart by the folder its runner knows', () => {
	const kept = `${rel('packages')}/features/tap-hold/tests/linux/unit/init.lua`;
	assert.equal(names("'unit/tap_hold/init.lua'", kept, ['init.lua']), true);
	assert.equal(names("'unit/keyboard/init.lua'", kept, ['init.lua']), false);
});

test('a stem of two words or more names the file as a whole word', () => {
	for (const text of ['x.tap_hold_rows', 'tap_hold_rows', "('tap_hold_rows')", '-tap_hold_rows-'])
		assert.equal(names(text, 'a/tap_hold_rows.lua'), true, text);
	for (const text of ['my_tap_hold_rows', 'tap_hold_rows2', 'tap_hold_row'])
		assert.equal(names(text, 'a/tap_hold_rows.lua'), false, text);
	assert.equal(names('tap-hold', 'a/tap-hold.lua'), true, 'eight letters');
	assert.equal(names('tap-hol', 'a/tap-hol.lua'), false, 'seven letters');
	assert.equal(names('keyboards', 'a/keyboards.lua'), false, 'one word');
	assert.equal(names('tap_hold.test', 'a/tap_hold.test.lua'), true, 'one extension is dropped');
	assert.equal(names('tap_holdxtest', 'a/tap_hold.test.lua'), false);
	assert.equal(names('use tap_hold+(x)', 'a/tap_hold+(x).lua'), true, 'a name no index holds');
});

test('the texts are found in order, once each, by both searches', () => {
	const texts = ['tap_hold_rows tap_hold_rows', 'none', 'x/tap_hold_rows.lua', 'tap_hold_rows'];
	for (const before of [8, 0])
		assert.deepEqual(naming(texts, 'a/tap_hold_rows.lua', [], before), [0, 2, 3]);
	assert.deepEqual(naming(['b.lua a.lua', 'a.lua'], 'x/a.lua', [], 0), [0, 1]);
	assert.deepEqual(naming(['xa.lua', 'a.lua', 'za.lua'], 'x/a.lua', [], 0), [0, 1, 2]);
	assert.deepEqual(naming(['none'], 'x/a.lua', [], 0), []);
});

test('the texts are indexed after eight files, and each file is answered once', () => {
	let reads = 0;
	const text = {
		includes: (name) => {
			reads += 1;
			return 'known.lua'.includes(name);
		},
		matchAll: () => {
			reads += 100;
			return [['known.lua']];
		}
	};
	const search = createNameSearch([text], () => new Map());
	for (let index = 0; index < 8; index += 1) assert.deepEqual(search(`x/${index}.lua`), []);
	assert.equal(reads, 8);
	search('x/0.lua');
	assert.equal(reads, 8, 'an answer is kept');
	assert.deepEqual(search('x/known.lua'), [0]);
	assert.equal(reads, 109);
	assert.deepEqual(search('x/other.lua'), []);
	assert.equal(reads, 109, 'the index holds no such name');
});
