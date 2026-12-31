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
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { CONFIG, openShop, SPARE } from '../mutation-verdicts/lib/shop-repository.js';

const skip = process.platform === 'win32' && 'the sandbox copy needs a POSIX host';
const MODULES = repoPaths.expand('{tools}/mutation/modules');

/** Gives some work a repository and its listing command. */
function inShop(work) {
	const shop = openShop();
	const list = (...options) => {
		const { status, stdout, stderr } = spawnSync(
			process.execPath,
			[repoPaths.expand('{tools}/mutation/broad-equivalents.cjs'), ...options],
			{ cwd: shop.root, encoding: 'utf8' }
		);
		assert.equal(stderr, '');
		return { status, lines: stdout.split('\n').slice(0, -1) };
	};
	try {
		return work(shop, list);
	} finally {
		shop.dispose();
	}
}

test('an entry naming two mutants is listed, one naming a single mutant is not', { skip }, () =>
	inShop((shop, list) => {
		shop.list([SPARE]);
		assert.deepEqual(list('--entries', CONFIG), { status: 0, lines: [] });
		shop.write('shop.py', 'SPARE = 5\nSPARE = 5\n');
		assert.deepEqual(list('--entries', CONFIG), {
			status: 1,
			lines: ['shop\t1 entries\t2 mutants\twidest 2', '  2\tshop.py\tSPARE = 5\t5 -> 6']
		});
		assert.deepEqual(list(CONFIG).lines, ['shop\t1 entries\t2 mutants\twidest 2']);
		shop.list([{ ...SPARE, occurrence: 2 }]);
		assert.equal(list(CONFIG).status, 0);
	})
);

test('the widest entry comes first, and each text is cut at 70 characters', { skip }, () =>
	inShop((shop, list) => {
		const long = `"${'x'.repeat(90)}"`;
		shop.write('shop.py', 'A = 5\nA = 5\n');
		shop.write('wide.py', `${`LONG_NAME_OF_A_TEXT = ${long}\n`.repeat(3)}`);
		const wide = {
			file: 'wide.py',
			source: `LONG_NAME_OF_A_TEXT = ${long}`,
			original: long,
			replacement: '""',
			reason: 'Nothing of this module reads the long text.'
		};
		shop.list([{ ...SPARE, source: 'A = 5' }, wide], ['shop.py', 'wide.py']);
		assert.deepEqual(list('--entries', CONFIG).lines, [
			'shop\t2 entries\t5 mutants\twidest 3',
			`  3\twide.py\t${wide.source.slice(0, 70)}\t${long.slice(0, 70)} -> ""`,
			'  2\tshop.py\tA = 5\t5 -> 6'
		]);
		const swapped = { ...wide, original: '""', replacement: long };
		shop.write('wide.py', 'B = ""\n'.repeat(2));
		shop.list([{ ...swapped, source: 'B = ""' }], ['shop.py', 'wide.py']);
		assert.equal(list(CONFIG).status, 0, 'a replacement nobody lists names nothing');
	})
);

test('an entry of a file that is gone, or that no lane lists, names nothing', { skip }, () =>
	inShop((shop, list) => {
		shop.write('notes.txt', 'SPARE = 5\nSPARE = 5\n');
		shop.list(['gone.py', 'notes.txt'].map((file) => ({ ...SPARE, file })));
		assert.deepEqual(list(CONFIG), { status: 0, lines: [] });
	})
);

test('without a name, every configuration of the modules is read', { skip }, () =>
	inShop((shop, list) => {
		const modules = path.join(shop.root, MODULES);
		fs.rmSync(modules, { recursive: true });
		fs.mkdirSync(modules);
		assert.deepEqual(list(), { status: 0, lines: [] });
		shop.write('shop.py', 'SPARE = 5\nSPARE = 5\n');
		shop.list([SPARE]);
		fs.renameSync(path.join(shop.root, CONFIG), path.join(modules, CONFIG));
		fs.writeFileSync(path.join(modules, 'notes.json'), 'not a configuration');
		assert.deepEqual(list(), { status: 1, lines: ['shop\t1 entries\t2 mutants\twidest 2'] });
	})
);
