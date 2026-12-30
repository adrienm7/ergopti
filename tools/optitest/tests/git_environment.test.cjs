// tests/git_environment.test.cjs

/**
 * ==============================================================================
 * TEST MODULE: Git Away From A Hook
 * DESCRIPTION:
 * What a hook tells Git of its own repository reaches no Git the tool starts, and the
 * rest of the environment does.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const Isolated = require('../src/git_environment.cjs');

const REDIRECTING = [
	'GIT_DIR',
	'GIT_WORK_TREE',
	'GIT_INDEX_FILE',
	'GIT_OBJECT_DIRECTORY',
	'GIT_ALTERNATE_OBJECT_DIRECTORIES',
	'GIT_COMMON_DIR',
	'GIT_NAMESPACE',
	'GIT_PREFIX',
	'GIT_CEILING_DIRECTORIES',
	'GIT_DISCOVERY_ACROSS_FILESYSTEM',
	'GIT_QUARANTINE_PATH'
];

test('what names another repository is left out of an environment, in any case', () => {
	assert.deepEqual([...Isolated.REDIRECTING].sort(), [...REDIRECTING].sort());
	const given = { ...Object.fromEntries(REDIRECTING.map((name) => [name, 'x'])), PATH: 'p' };
	assert.deepEqual(Isolated.isolatedGitEnvironment(given), { PATH: 'p' });
	assert.equal(Object.keys(given).length, REDIRECTING.length + 1, 'the given one is kept');
	assert.deepEqual(Isolated.isolatedGitEnvironment({ git_dir: 'x', GIT_AUTHOR_NAME: 'a' }), {
		GIT_AUTHOR_NAME: 'a'
	});
	assert.equal(Isolated.isolatedGitEnvironment().PATH, process.env.PATH);
});

test('a process isolates itself for every child it starts, and says what it removed', () => {
	Isolated.isolateProcessGitEnvironment();
	process.env.GIT_DIR = 'x';
	process.env.GIT_PREFIX = 'y';
	assert.deepEqual(Isolated.isolateProcessGitEnvironment().sort(), ['GIT_DIR', 'GIT_PREFIX']);
	assert.equal(process.env.GIT_DIR, undefined);
	assert.ok(process.env.PATH ?? process.env.Path);
	assert.deepEqual(Isolated.isolateProcessGitEnvironment(), []);
});
