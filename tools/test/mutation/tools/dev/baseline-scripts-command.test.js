// tools/test/mutation/tools/dev/baseline-scripts-command.test.js

/**
 * ==============================================================================
 * MODULE: Baseline Bench Scripts Command Test
 * DESCRIPTION:
 * place-baseline-scripts.cjs run as the comparison job runs it: the checkout
 * named on the command line gets its scripts and the count is printed; without
 * a checkout it fails before touching anything.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import repoPaths from '../../../../lib/repo-paths.cjs';

const SCRIPT = repoPaths.abs('tools', 'dev', 'ahk/place-baseline-scripts.cjs');
const TOOLS = repoPaths.rel('tools');

const command = (args, cwd) =>
	spawnSync(process.execPath, [SCRIPT, ...args], { cwd, encoding: 'utf8' });

/** A checkout from before the split, holding one bench script. */
function checkout(t) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-baseline-cli-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	fs.mkdirSync(path.join(root, TOOLS, 'dev'), { recursive: true });
	fs.writeFileSync(path.join(root, TOOLS, 'dev', 'bench-ahk-reload.cjs'), "'as it was';\n");
	return root;
}

test('the named checkout gets its scripts, and their count is printed', (t) => {
	const root = checkout(t);
	const run = command([root]);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(run.stdout, '1 bench script(s) placed.\n');
	assert.equal(
		fs.readFileSync(path.join(root, TOOLS, 'dev', 'ahk', 'bench-ahk-reload.cjs'), 'utf8'),
		"'as it was';\n"
	);
	assert.equal(command([root]).stdout, '0 bench script(s) placed.\n');
});

test('without a checkout the command fails and places nothing', (t) => {
	const root = checkout(t);
	const run = command([], root);
	assert.equal(run.status, 1);
	assert.match(run.stderr, /Error: Give the checkout\./);
	assert.equal(run.stdout, '');
	assert.equal(fs.existsSync(path.join(root, TOOLS, 'dev', 'ahk')), false);
});
