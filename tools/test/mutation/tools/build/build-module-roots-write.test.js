// tools/test/mutation/tools/build/build-module-roots-write.test.js

/**
 * ==============================================================================
 * MODULE: Module Roots Table, The Writing
 * DESCRIPTION:
 * Writes the table of build-module-roots.cjs ({tools.build}) in a temporary tree:
 * when it is missing, when a mount changed, and never when it is the same.
 *
 * ROOT CAUSE ENCODED:
 * The gate of the table reads the committed file. A write that skips a changed table
 * leaves the Lua drivers with the paths of before, and nothing observed the writing.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';

import Roots from '../../../../build/mounts/build-module-roots.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

const { tmpTree } = createRequire(import.meta.url)('./lib/tmp-tree.cjs');

test('the table is written when it is missing or changed, and only then', (t) => {
	const root = tmpTree(t, 'module-roots-', {
		[Roots.OUTPUT]: 'old',
		'lib/a.lua': '',
		'one.lua': ''
	});
	const file = path.join(root, Roots.OUTPUT);
	const linux = repoPaths.rel(Roots.ROOTS.linux);
	const mounts = [{ to: `${linux}/feature`, from: ['lib'] }];
	const read = () => fs.readFileSync(file, 'utf8');
	assert.equal(Roots.write(mounts, root), true, 'an old table is replaced');
	const first = read();
	assert.match(
		first,
		/\tlinux = \{\n\t\t\{ path = "feature", kind = "folder", sources = \{ "lib" \} \},\n/
	);
	const { mtimeMs, ino } = fs.statSync(file);
	assert.equal(Roots.write(mounts, root), false);
	assert.deepEqual([fs.statSync(file).mtimeMs, fs.statSync(file).ino], [mtimeMs, ino]);
	const more = [...mounts, { to: `${linux}/one.lua`, from: ['one.lua'] }];
	assert.equal(Roots.write(more, root), true);
	assert.match(read(), /path = "one\.lua", kind = "file"/);
	fs.rmSync(file);
	assert.equal(Roots.write(mounts, root), true, 'a missing table is written');
	assert.equal(read(), first);
});
