// tools/test/mutation/tools/build/build-domain-missing.test.js

/**
 * ==============================================================================
 * MODULE: Domain Build Pipeline, One Missing Output
 * DESCRIPTION:
 * A single declared output that no step produced must already fail the build
 * and be named: a file absent from disk has no diff, so the drift check alone
 * would pass it.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import toolLoader from './lib/tool-loader.cjs';

const MISSING = repoPaths.rel('ergoptia.windows', '_generated/prompt_builder.ahk');

test('one output missing from disk fails the build and is named', () => {
	const exits = [];
	const { out } = toolLoader.loadTool('generators/build-domain.cjs', {
		exit: (code) => exits.push(code),
		stubs: {
			child_process: { spawnSync: () => ({ status: 0 }) },
			fs: { existsSync: (file) => file !== path.resolve(repoPaths.REPO_ROOT, MISSING) }
		}
	});
	const report = out.join('\n');
	assert.match(report, /✗ {2}drift-check — 1 declared generated file\(s\) missing on disk/);
	assert.ok(out.includes(`       - ${MISSING}`), report);
	assert.deepEqual(exits, [1]);
});
