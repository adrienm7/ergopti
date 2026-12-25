// tools/test/tools-codegen/h-l/committed-check-mode.test.cjs

/**
 * ==============================================================================
 * MODULE: Committed Outputs Through Check Mode
 * DESCRIPTION:
 * Generators with a --check mode compare what they would write with the
 * committed files and write nothing: each must find the tree current, so a
 * change of any emitted byte is seen.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const path = require('node:path');
const { REPO_ROOT, expand } = require('#paths');

for (const name of [
	'config-schema-metrics',
	'hotstring-families',
	'linux-menu-icons',
	'site-data-keys',
	'tray-paused-icons'
]) {
	test(`${name} finds its committed outputs current`, () => {
		const script = path.join(REPO_ROOT, expand('{tools.codegen}'), `codegen-${name}.cjs`);
		const run = spawnSync(process.execPath, [script, '--check'], {
			cwd: REPO_ROOT,
			encoding: 'utf8'
		});
		assert.equal(run.status, 0, `${run.stdout}${run.stderr}`);
		assert.equal(run.stderr, '');
	});
}
