// tools/test/tools-codegen/a-g/entry-guards.test.cjs

/**
 * ==============================================================================
 * MODULE: Generator Entry Guards
 * DESCRIPTION:
 * A repository tool that can be required must do nothing when it is: gates and
 * tests load generators for their functions, and one that also ran its command
 * would rewrite the tree, print, or end the process of whoever loaded it.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT, expand } = require('#paths');

// A tool that exports something is meant to be required.
const EXPORTS = /^module\.exports\b/m;

const scripts = [expand('{tools.codegen}'), `${expand('{tools}')}/agents`].flatMap((folder) =>
	fs
		.readdirSync(path.join(REPO_ROOT, folder), { recursive: true })
		.filter((name) => /\.c?js$/.test(name))
		.map((name) => `${folder}/${name.split(path.sep).join('/')}`)
		.filter((file) => EXPORTS.test(fs.readFileSync(path.join(REPO_ROOT, file), 'utf8')))
);

test('loading a tool that exports functions prints nothing and succeeds', () => {
	assert.ok(scripts.length > 30, `only ${scripts.length} exporting tools found`);
	// One process for all: a command that ran would print, fail or exit early.
	// A command that finds its output current prints nothing, so writes are
	// reported too, and held back from the tree.
	const loader = `
		const fs = require('node:fs');
		for (const name of ['writeFileSync', 'mkdirSync'])
			fs[name] = (target) => process.stdout.write(name + ' ' + target + '\\n');
		for (const file of process.argv.slice(1)) require(file);
		process.on('exit', () => process.stdout.write('loaded'));
	`;
	const run = spawnSync(
		process.execPath,
		['-e', loader, ...scripts.map((file) => path.join(REPO_ROOT, file))],
		{ cwd: REPO_ROOT, encoding: 'utf8' }
	);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(run.stdout, 'loaded');
	assert.equal(run.stderr, '');
});
