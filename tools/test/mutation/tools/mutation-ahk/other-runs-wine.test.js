// tools/test/mutation/tools/mutation-ahk/other-runs-wine.test.js

/**
 * ==============================================================================
 * MODULE: Runs That Stop, And Runs After A Change
 * DESCRIPTION:
 * A run no test could judge stops with its reason and closes its desktops; one after
 * a changed helper judges again what no test killed.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { inFolder, writeFiles } from './lib/suite.js';
import { DRIVER, judge, skip, writeShop } from './lib/wine-shop.js';

const UNIT = `${DRIVER}/tests/unit/apps`;
const SOURCE = ['Scale(A) {', '\treturn A + 1', '}'];

/** Why a run of a driver with these test files stopped, its desktops closed. */
const stopped = (tests, chosen) =>
	inFolder((root) => {
		writeShop(root, SOURCE, tests, chosen);
		const { status, said, open } = judge(root);
		assert.deepEqual([status, open], [2, []]);
		return said;
	});

test('a run without a test file stops before it opens a desktop', { skip }, async () => {
	const said = await stopped({ 'helpers.ahk': ['Known() => 4'] }, [`${UNIT}/helpers.ahk`]);
	assert.match(said, /the windows lane selects no unit test file/);
});

test('a test file that does not load stops the run with the line at fault', { skip }, async () => {
	const said = await stopped({ 'test_broken.ahk': ['Test("cut", () => ('] });
	assert.match(
		said,
		/the coverage of unit\/apps\/test_broken\.ahk ran nothing without any mutant:/
	);
	assert.match(said, /test_broken\.ahk \(1\) : ==> /);
});

test('a test file the suite does not include yet judges like the others', { skip }, () =>
	inFolder((root) => {
		writeShop(root, SOURCE, { 'helpers.ahk': ['Known() => 4'] });
		writeFiles(root, {
			[`${UNIT}/test_new.ahk`]: 'Test("new", () => AssertEqual(Scale(1), 2))\n'
		});
		const { mutants } = judge(root);
		assert.deepEqual([mutants.killed.length, mutants.survivors.length], [3, 0]);
	})
);

test('a changed helper of a test has its survivors judged again, no other', { skip }, () =>
	inFolder((root) => {
		writeShop(root, SOURCE, {
			'test_scale.ahk': ['Test("one", () => AssertEqual(Scale(Known()) > 1, true))'],
			'helpers.ahk': ['Known() => 4'],
			'spare_part.ahk': ['SparePart() => 4']
		});
		const kept = () => Number(/(\d+) verdicts were kept/.exec(judge(root).said)?.[1] ?? 0);
		assert.equal(kept(), 0);
		assert.equal(kept(), 3);
		writeFiles(root, { [`${UNIT}/spare_part.ahk`]: 'SparePart() => 5\n' });
		assert.equal(kept(), 3);
		writeFiles(root, { [`${UNIT}/helpers.ahk`]: 'Known() => 5\n' });
		assert.equal(kept(), 0);
	})
);
