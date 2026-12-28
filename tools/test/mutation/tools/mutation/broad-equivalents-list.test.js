// tools/test/mutation/tools/mutation/broad-equivalents-list.test.js

/**
 * ==============================================================================
 * MODULE: Listing the Broad Equivalent Entries
 * DESCRIPTION:
 * The command lists, without running a test, the entries that name several
 * mutants, with how many, and fails while there is one.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { CONFIG, openShop, SPARE } from '../mutation-verdicts/lib/shop-repository.js';

const skip = process.platform === 'win32' && 'the sandbox copy needs a POSIX host';

test('an entry naming two mutants is listed, one naming a single mutant is not', { skip }, () => {
	const shop = openShop();
	try {
		const list = () =>
			spawnSync(
				process.execPath,
				[repoPaths.expand('{tools}/mutation/broad-equivalents.cjs'), '--entries', CONFIG],
				{ cwd: shop.root, encoding: 'utf8' }
			);
		shop.list([SPARE]);
		const alone = list();
		assert.equal(alone.status, 0, alone.stderr);
		assert.equal(alone.stdout, '');
		shop.write('shop.py', 'SPARE = 5\nSPARE = 5\n');
		const twice = list();
		assert.equal(twice.status, 1, twice.stderr);
		assert.match(twice.stdout, /^shop\t1 entries\t2 mutants\twidest 2\n {2}2\tshop\.py\t/);
		shop.list([{ ...SPARE, occurrence: 2 }]);
		assert.equal(list().status, 0);
	} finally {
		shop.dispose();
	}
});
