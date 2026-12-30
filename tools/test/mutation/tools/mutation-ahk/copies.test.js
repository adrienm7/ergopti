// tools/test/mutation/tools/mutation-ahk/copies.test.js

/**
 * ==============================================================================
 * MODULE: The Copy Of The Driver A Worker Mutates
 * DESCRIPTION:
 * What is written there for the child scripts, how a source names it, and what puts
 * the copy back whatever a mutant did to it.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import {
	childFile,
	childInclude,
	forgetChildren,
	tellChildren
} from '../../../../mutation/ahk-child.cjs';
import { TreeGuard } from '../../../../mutation/ahk-tree.cjs';
import { digest } from '../../../../mutation/digest.cjs';
import { inFolder, writeFiles } from './lib/suite.js';

test('a child script is told of no mutant and no log until there is one', () =>
	inFolder((root) => {
		assert.equal(childInclude('/copy/one'), '#Include Z:\\copy\\one\\mutation_told.ahk');
		tellChildren(root);
		const told = () => fs.readFileSync(childFile(root), 'utf8');
		assert.equal(told(), 'class MutationTold {\n\tstatic Mutant := 0, Log := ""\n}\n');
		forgetChildren(root);
		forgetChildren(root);
		assert.ok(!fs.existsSync(childFile(root)), 'forgotten twice, it is only gone');
	}));

test('a state keeps the name the caches of earlier runs hold', () => {
	assert.equal(digest('a'), 'ca978112ca1bbdca');
	assert.equal(digest(Buffer.from('é')), digest('é'));
});

/** Watches two files of a copy in which something is done, then gives what the guard mends. */
const mended = (damage) =>
	inFolder((base) => {
		const [origin, copy] = ['origin', 'copy'].map((name) => path.join(base, name));
		const files = { 'core/deep/one.ahk': 'one', 'two.ahk': 'two' };
		for (const root of [origin, copy]) writeFiles(root, files);
		const guard = new TreeGuard(origin, [copy], Object.keys(files));
		damage(copy, guard);
		const put = guard.mend(0);
		for (const [file, text] of Object.entries(files))
			assert.equal(fs.readFileSync(path.join(copy, file), 'utf8'), text);
		assert.deepEqual(guard.mend(0), []);
		return put;
	});

test('a folder deleted with its files comes back', async () => {
	const gone = (copy) => fs.rmSync(path.join(copy, 'core'), { recursive: true });
	assert.deepEqual(await mended(gone), ['core/deep/one.ahk']);
});

test('a file a mutant made a folder of is a file again', async () => {
	const swap = (copy) => {
		fs.rmSync(path.join(copy, 'two.ahk'));
		writeFiles(copy, { 'two.ahk/inside.txt': 'x' });
	};
	assert.deepEqual(await mended(swap), ['two.ahk']);
});

test('a source is written where its folder is gone', async () => {
	const lost = (copy, guard) => {
		fs.rmSync(path.join(copy, 'core'), { recursive: true });
		guard.write(0, ['core/deep/one.ahk'], 'one');
	};
	assert.deepEqual(await mended(lost), [], 'what the lane wrote is no damage');
});
