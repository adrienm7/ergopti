// tools/test/mutation/tools/build/import-count-tables-shard-read.test.js

/**
 * ==============================================================================
 * MODULE: Count Table Shard Reading Behavior Tests
 * DESCRIPTION:
 * A Google Books shard that cannot be read, or not to its end, fails the import
 * with its cause and is never counted short.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import loader from './lib/tool-loader.cjs';
import { books } from './lib/count-tables.cjs';

const { loadTool } = loader;
const TOOL = 'imports/import-count-tables.cjs';

// ===================================
// ======= 1/ Unreadable input =======
// ===================================

test('a shard missing from the archive folder fails the import with its cause', async (t) => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'count-tables-shard-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	const tool = loadTool(TOOL, { expose: ['booksCounts'] });
	const source = books(['https://books.example/absent.gz', '']);
	await assert.rejects(tool.internals.booksCounts(source, {}, { archiveDir: folder }), {
		code: 'ENOENT'
	});
	assert.equal(tool.out.length, 2, 'the shard is tried again before the import fails');
});
