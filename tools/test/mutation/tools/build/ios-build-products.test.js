// tools/test/mutation/tools/build/ios-build-products.test.js

/**
 * ==============================================================================
 * MODULE: Products Of A Swift Build Tests
 * DESCRIPTION:
 * Holds where the measure of the iPhone finds the program of its tests and its
 * modules, in the folder each generation of Swift leaves.
 *
 * ROOT CAUSE ENCODED:
 * On 2026-12-31 the machines of the CI took Swift 6.4, whose builder names both
 * otherwise: after 630 green tests the measure found no program, and dev was red.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import swift from '../../../../coverage/phones/swift.cjs';

/** What Swift 6.2.4 left on Linux, then what Swift 6.4.3 did. */
const BEFORE = ['KeyboardCorePackageTests.xctest', 'Modules', 'codecov', 'word-replay'];
const NOW = [
	...['KeyboardCore.o', 'KeyboardCore.swiftmodule', 'KeyboardCoreTests-test-runner'],
	...['KeyboardCoreTests.so', 'KeyboardCoreTests.swiftmodule', 'codecov', 'libKeyboardCore.a'],
	'word-replay'
];

function built(t, names) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-ios-products-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	for (const name of names) fs.writeFileSync(path.join(folder, name), '');
	return folder;
}

test('the tests of each generation of Swift are found with their modules', (t) => {
	const before = built(t, BEFORE);
	assert.deepEqual(swift.productsOf(before), {
		suite: path.join(before, 'KeyboardCorePackageTests.xctest'),
		modules: path.join(before, 'Modules')
	});
	const now = built(t, NOW);
	assert.deepEqual(swift.productsOf(now), {
		suite: path.join(now, 'KeyboardCoreTests.so'),
		modules: now
	});
});

test('a build with no test program, or with two, stops and says what is there', (t) => {
	assert.throws(() => swift.productsOf(built(t, ['word-replay'])), /found: none$/);
	const two = built(t, ['KeyboardCoreTests.so', 'KeyboardCorePackageTests.xctest']);
	assert.throws(
		() => swift.productsOf(two),
		/found: KeyboardCorePackageTests\.xctest, KeyboardCoreTests\.so$/
	);
});
