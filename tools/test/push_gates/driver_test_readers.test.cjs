// tools/test/push_gates/driver_test_readers.test.cjs

/** The driver tests a changed file concerns though no feature links them. */
'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const { test } = require('node:test');
const { DriverTestReaders } = require('../lib/driver-test-readers.cjs');
const { APP_ROOT } = require('../lib/change-features.cjs');

const at = (file) => `${APP_ROOT}/${file}`;

/** The readers over a checkout of these files, and how often each was read. */
function readersOf(files) {
	const reads = [];
	const counts = new Map();
	for (const file of Object.keys(files)) {
		const base = path.posix.basename(file);
		counts.set(base, (counts.get(base) || 0) + 1);
	}
	const readers = new DriverTestReaders({
		trackedFiles: () => Object.keys(files),
		readTracked: (file) => {
			reads.push(file);
			return files[file] ?? '';
		},
		basenameCounts: () => counts
	});
	return { readers, reads };
}

const LINUX = {
	[at('linux/tests/unit/test_direct.lua')]: "read('platform_rows.lua')",
	[at('linux/tests/unit/test_far.lua')]: "require('tests.support.near_helper')",
	[at('linux/tests/unit/test_other.lua')]: 'nothing',
	[at('linux/tests/support/near_helper.lua')]: "require('tests.support.deep_helper')",
	[at('linux/tests/support/deep_helper.lua')]: "read('platform_rows.lua')",
	[at('macos/tests/unit/test_direct.lua')]: "read('platform_rows.lua')"
};

test('a test reads a file it names, or through any number of helpers', () => {
	const { readers, reads } = readersOf(LINUX);
	const source = at('linux/platform/platform_rows.lua');
	assert.deepEqual(readers.runnableNaming('linux', source), [
		at('linux/tests/unit/test_direct.lua')
	]);
	assert.deepEqual(readers.testsReading('linux', source), [
		at('linux/tests/unit/test_direct.lua'),
		at('linux/tests/unit/test_far.lua')
	]);
	assert.deepEqual(readers.testsReading('macos', source), [at('macos/tests/unit/test_direct.lua')]);
	const before = reads.length;
	readers.testsReading('linux', at('linux/platform/other_rows.lua'));
	assert.equal(reads.length, before, 'the tests are read once');
});

test('an AutoHotkey test that quotes a function reads its body', () => {
	const { readers, reads } = readersOf({
		[at('windows/a.ahk')]: 'DeadKey(x) {\n\tInner()\n}\n Indented() {\n}\nBoth() {\n}',
		[at('windows/a.lua')]: 'DeadKey(x)',
		[at('windows/tests/unit/test_double.ahk')]: '_DriverFuncBody("DeadKey")',
		[at('windows/tests/unit/test_single.ahk')]: "Body('Both') Body('DeadKey')",
		[at('windows/tests/unit/test_comment.ahk')]: '  ; Body("DeadKey")\nBody("DeadKey\')',
		[at('windows/tests/unit/test_indented.ahk')]: 'Body("Indented") Body("Inner")',
		[at('windows/tests/unit/test_gone.ahk')]: 'Body("Gone")',
		[at('windows/tests/support/helper.ahk')]: 'Body("DeadKey")'
	});
	const tests = (...names) => names.map((name) => at(`windows/tests/unit/test_${name}.ahk`));
	assert.deepEqual(readers.testsExtracting(at('windows/a.ahk')), tests('double', 'single'));
	assert.deepEqual(
		readers.testsExtracting(at('windows/absent.ahk'), '-Gone(x) {\n+Both()\n-\tDeadKey()'),
		tests('gone'),
		'a function the change deletes'
	);
	assert.deepEqual(readers.testsExtracting(at('windows/a.lua')), []);
	assert.deepEqual(readers.testsExtracting(at('windows/tests/a.ahk'), '-Gone('), []);
	const quoted = reads.filter((file) => file.includes('test_double')).length;
	assert.equal(quoted, 1, 'the tests are read once');
});

test('the tests that list folders are the meta tests of the Lua drivers', () => {
	const { readers } = readersOf({
		[at('linux/tests/meta/test_a.lua')]: '',
		[at('linux/tests/meta/helper.lua')]: '',
		[at('linux/tests/unit/test_b.lua')]: '',
		[at('macos/tests/meta/test_c.lua')]: '',
		[at('windows/tests/meta/test_d.ahk')]: ''
	});
	assert.deepEqual(readers.scanningTests('linux'), [at('linux/tests/meta/test_a.lua')]);
	assert.equal(readers.scanningTests('linux'), readers.scanningTests('linux'));
	assert.deepEqual(readers.scanningTests('macos'), [at('macos/tests/meta/test_c.lua')]);
	assert.deepEqual(readers.scanningTests('windows'), []);
});

test('a test that reads a file of the tooling is found on its driver', () => {
	const { readers } = readersOf({
		[at('linux/tests/unit/test_a.lua')]: "local x\nread('ci-lane.yml')",
		[at('linux/tests/unit/test_b.lua')]: '-- run by ci-lane.yml',
		[at('macos/tests/unit/test_c.lua')]: 'x = 1\n  * ci-lane.yml',
		[at('windows/tests/unit/test_d.ahk')]: '  ; ci-lane.yml',
		[at('windows/tests/unit/test_e.ahk')]: 'Read("ci-lane.yml") ; why'
	});
	assert.deepEqual(readers.testsOfTooling('.github/ci-lane.yml'), [
		['windows', [at('windows/tests/unit/test_e.ahk')]],
		['macos', []],
		['linux', [at('linux/tests/unit/test_a.lua')]]
	]);
	assert.deepEqual(readers.testsOfTooling('docs/ci-lane.md'), []);
	assert.deepEqual(readers.testsOfTooling(at('linux/ci-lane.yml')), []);
});
