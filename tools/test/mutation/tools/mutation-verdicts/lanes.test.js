// tools/test/mutation/tools/mutation-verdicts/lanes.test.js

/**
 * ==============================================================================
 * MODULE: Which Lane Lists and Judges a File
 * DESCRIPTION:
 * Each extension is listed by its language's operators, and each lane name opens
 * the lane of that language.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import { isolatedGitEnv } from '../../../lib/isolated-git-env.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

// Required, not imported: the mutation run hooks the loader, and a script it
// imports then resolves its own requires past the module cache a double sits in.
const load = createRequire(import.meta.url);
const { LISTERS, openLane } = load('../../../../mutation/lanes.cjs');

const list = (extension, source) =>
	LISTERS[extension](source, `file${extension}`).map(
		(mutant) => `${mutant.original} -> ${mutant.replacement}`
	);

test('every language of the tool has a lister for its extension', () => {
	assert.deepEqual(Object.keys(LISTERS).sort(), [
		'.ahk',
		'.c',
		'.cjs',
		'.go',
		'.h',
		'.js',
		'.lua',
		'.mjs',
		'.ps1',
		'.py',
		'.sh'
	]);
});

test('each extension reads its own language', () => {
	assert.deepEqual(list('.lua', 'x = a ~= b'), ['x = a ~= b -> do end', '~= -> ==']);
	assert.deepEqual(list('.ahk', 'x := a != b'), ['x := a != b -> ', '!= -> =']);
	assert.deepEqual(list('.py', 'f(a is b)\n'), ['f(a is b) -> pass', 'is -> is not']);
	assert.deepEqual(list('.sh', 'a && b'), ['a && b -> :', '&& -> ||']);
	for (const extension of ['.js', '.cjs', '.mjs'])
		assert.deepEqual(list(extension, 'x = a !== b'), ['!== -> ==='], extension);
});

/** A small committed repository and the folder of one worker beside it. */
function workspace() {
	const base = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-lanes-test-'));
	const source = path.join(base, 'source');
	fs.mkdirSync(source);
	fs.writeFileSync(path.join(source, 'kept'), 'x');
	const git = (...args) =>
		execFileSync('git', args, { cwd: source, env: isolatedGitEnv(), stdio: 'ignore' });
	git('init', '-q');
	git('add', '-A');
	git('-c', 'user.name=a', '-c', 'user.email=a@example.com', 'commit', '-q', '-m', 'x');
	const root = path.join(base, 'w0');
	fs.mkdirSync(root);
	return { base, source, root };
}

/** Opens a lane that has nothing to run and returns why it refuses. */
async function refusal(driver) {
	const { base, source, root } = workspace();
	try {
		const options = {
			driver,
			source,
			tree: source,
			repo: source,
			files: [],
			checks: [],
			mutated: [],
			covered: [],
			roots: [root],
			cache: new Map(),
			tests: () => true,
			each: async () => {}
		};
		const lane = await openLane(options);
		lane.dispose?.();
		return 'opened';
	} catch (error) {
		return error.message;
	} finally {
		fs.rmSync(base, { recursive: true, force: true });
	}
}

test('a Lua lane is opened for a driver name no other language claims', async () => {
	for (const driver of ['linux', 'macos'])
		assert.equal(await refusal(driver), `the ${driver} lane selects no unit test file`);
});

test('the Python and Node lanes are opened by their names', async () => {
	assert.match(await refusal('python'), /the python lane selects no test file/);
	assert.match(await refusal('node'), /the node lane selects no check/);
});

// The real lane reads the whole AutoHotkey suite of the checkout before it can
// refuse, so a double stands in for it.
test('the Windows lane is opened by its name', async () => {
	const file = load.resolve('../../../../mutation/ahk-lane.cjs');
	const real = load.cache[file];
	const options = { driver: 'windows' };
	load.cache[file] = { id: file, exports: { openAhkLane: async (given) => ({ given }) } };
	try {
		assert.equal((await openLane(options)).given, options);
	} finally {
		if (real) load.cache[file] = real;
		else delete load.cache[file];
	}
});

test('the Go, shell and PowerShell lanes are opened by their names', async () => {
	assert.match(await refusal('powershell'), /the (?:shell|powershell) lane/);
	assert.match(await refusal('go'), /the go lane|Go toolchain|go /);
	assert.match(await refusal('shell'), /shell lane/);
});

const noGo = spawnSync('go', ['version']).status !== 0 && 'no Go toolchain';

test(
	'a Go file is listed by the Go toolchain from its place in the checkout',
	{ skip: noGo },
	() => {
		const mutants = LISTERS['.go']('', repoPaths.rel('tools', 'mutation/go/main.go'));
		assert.ok(mutants.length > 0);
		for (const mutant of mutants) assert.equal(typeof mutant.original, 'string');
	}
);
