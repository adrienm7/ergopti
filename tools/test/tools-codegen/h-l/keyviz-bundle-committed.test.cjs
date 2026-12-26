// tools/test/tools-codegen/h-l/keyviz-bundle-committed.test.cjs

/**
 * ==============================================================================
 * MODULE: Committed Keyviz Bundles
 * DESCRIPTION:
 * The pages inline the committed bundles and stylesheet as they are, so the
 * generator must reproduce every byte of them from the package.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const path = require('node:path');
const { REPO_ROOT, expand } = require('#paths');

const SCRIPT = path.join(REPO_ROOT, expand('{tools.codegen}'), 'layouts/codegen-keyviz-bundle.cjs');

test('the generator reproduces the committed bundles and stylesheet', () => {
	const run = spawnSync(process.execPath, [SCRIPT, '--check'], { encoding: 'utf8' });
	assert.equal(run.status, 0, run.stderr);
	assert.equal(run.stdout.match(/^\[OK\] .+ is current\.$/gm).length, 3, run.stdout);
});
