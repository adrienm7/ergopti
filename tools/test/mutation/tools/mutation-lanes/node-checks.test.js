// tools/test/mutation/tools/mutation-lanes/node-checks.test.js

/**
 * ==============================================================================
 * MODULE: Checks of the Node Lane
 * DESCRIPTION:
 * Which checks can judge a mutant: those the suites run with Node here, the
 * test files not registered yet, and only those whose files name the script.
 * A check missed is a false survivor.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { nodeChecks, reachingScripts } from '../../../../mutation/node-checks.cjs';

const TESTS = repoPaths.rel('tools.test');

/** Runs a body on a folder holding files. */
function inTree(files, body) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-checks-'));
	try {
		for (const [file, text] of Object.entries(files)) {
			fs.mkdirSync(path.dirname(path.join(root, file)), { recursive: true });
			fs.writeFileSync(path.join(root, file), text);
		}
		return body(root);
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

/** A feature suite of the given checks. */
function suite(checks) {
	const list = checks.map((check, index) => ({
		id: `check-${index}`,
		ordinal: index + 1,
		name: `check ${index}`,
		cmd: 'node',
		repro: 'node x',
		...check
	}));
	return {
		[`${TESTS}/features/sample/suite.json`]: JSON.stringify({
			schema_version: 1,
			feature: 'sample',
			checks: list
		})
	};
}

const elsewhere = process.platform === 'linux' ? 'win32' : 'linux';

test('the checks are those Node runs here, once each, with the script they start', () => {
	const files = suite([
		{ args: ['a.cjs'] },
		{ cmd: '$NODE_EXECUTABLE', args: ['--test', 'b.mjs', 'c.cjs'], exclusive: true },
		{ args: ['d.cjs'], platforms: [process.platform] },
		{ args: ['e.cjs'], platforms: [elsewhere] },
		{ cmd: 'npm', args: ['run', 'f.cjs'] },
		{ args: ['--version'] }
	]);
	const found = inTree(files, (root) => nodeChecks(root, []));
	assert.deepEqual(
		found.map(({ name, script, exclusive }) => [name, script, exclusive]),
		[
			['a.cjs', 'a.cjs', false],
			['--test b.mjs c.cjs', 'b.mjs', true],
			['d.cjs', 'd.cjs', false]
		]
	);
	assert.deepEqual(found[1].args, ['--test', 'b.mjs', 'c.cjs']);
	assert.ok(found.every(({ seconds }) => seconds > 0));
});

test('a test file not registered yet judges too, a registered one only once', () => {
	const files = suite([{ args: [`${TESTS}/test-known.cjs`] }]);
	const tree = [
		`${TESTS}/test-known.cjs`,
		`${TESTS}/test-new.cjs`,
		`${TESTS}/lot/one.test.mjs`,
		`${TESTS}/lot/helper.mjs`,
		`${TESTS}/fixtures/x.test.js`,
		`${TESTS}/lot/test-thing.py`,
		'other/test-new.cjs'
	];
	const found = inTree(files, (root) => nodeChecks(root, tree));
	assert.deepEqual(
		found.map(({ args, exclusive, seconds }) => [args.join(), exclusive, seconds > 0]),
		[
			[`${TESTS}/test-known.cjs`, false, true],
			[`${TESTS}/test-new.cjs`, false, false],
			[`${TESTS}/lot/one.test.mjs`, false, false]
		]
	);
});

/** Which of the files reach the first one. */
function reaching(files) {
	const found = inTree(files, (root) =>
		reachingScripts(root, Object.keys(files))(Object.keys(files)[0])
	);
	return [...found].sort();
}

test('a script is reached by those naming it, however far', () => {
	assert.deepEqual(
		reaching({
			'lib/target.cjs': '',
			'lib/user.cjs': "require('./target.cjs');",
			'test/top.test.mjs': "spawn(node, ['lib/user.cjs']);",
			'test/other.cjs': "require('./targets.cjs');",
			'test/json.cjs': "read('target.json');",
			'notes.txt': 'target.cjs'
		}),
		['lib/target.cjs', 'lib/user.cjs', 'test/top.test.mjs']
	);
});

test('a name in a comment line does not reach', () => {
	const files = {
		'target.cjs': '',
		'a.cjs': ' * see target.cjs\n// target.cjs\n/* target.cjs */\n',
		'b.cjs': "const x = 1; // then 'target.cjs'\n"
	};
	assert.deepEqual(reaching(files), ['b.cjs', 'target.cjs']);
});

test('two scripts naming each other end the walk, and a long name is read whole', () => {
	const long = 'n'.repeat(100);
	assert.deepEqual(
		reaching({
			[`${long}.cjs`]: "'other.cjs'",
			'other.cjs': `'${long}.cjs'`
		}),
		[`${long}.cjs`, 'other.cjs']
	);
});

test('a test file a registered check already starts with a flag is not added again', () => {
	const files = suite([{ args: ['--test', `${TESTS}/lot/one.test.mjs`] }]);
	const found = inTree(files, (root) => nodeChecks(root, [`${TESTS}/lot/one.test.mjs`]));
	assert.deepEqual(
		found.map(({ name }) => name),
		[`--test ${TESTS}/lot/one.test.mjs`]
	);
});

test('a check registered with a pattern is one check for each file it starts', () => {
	const files = suite([
		{ args: ['--test', 'web/*/*.test.js', 'one.test.cjs'], exclusive: true },
		{ args: ['--flag', '--test', 'web/unit/*.test.js'] },
		{ args: ['--test', 'web/unit/{a,b}.test.js'] },
		{ args: ['--test', 'gone/*.test.js'] }
	]);
	const tree = ['web/unit/a.test.js', 'web/unit/b.test.js', 'web/unit/help.js', 'one.test.cjs'];
	const found = inTree(files, (root) => nodeChecks(root, tree));
	assert.deepEqual(
		found.map(({ args, name, script, exclusive }) => [
			args.join(' ') === name,
			name,
			script,
			exclusive
		]),
		[
			[true, '--test web/unit/a.test.js', 'web/unit/a.test.js', true],
			[true, '--test web/unit/b.test.js', 'web/unit/b.test.js', true],
			[true, '--test one.test.cjs', 'one.test.cjs', true],
			[true, '--flag --test web/unit/a.test.js', 'web/unit/a.test.js', false],
			[true, '--flag --test web/unit/b.test.js', 'web/unit/b.test.js', false]
		],
		'each once, however many patterns name it'
	);
	const [first] = found;
	assert.equal(found.at(-1).seconds, found.at(-2).seconds);
	assert.ok(first.seconds > 0 && first.seconds < found.at(-1).seconds, 'its share of the time');
});

test('a name at the very start of a file is read whole', () => {
	assert.deepEqual(reaching({ 'target.cjs': '', 'list.cjs': 'target.cjs' }), [
		'list.cjs',
		'target.cjs'
	]);
});

test('a name past the hundred characters read back before an extension is cut', () => {
	const long = 'n'.repeat(101);
	assert.deepEqual(reaching({ [`${long}.cjs`]: '', 'list.cjs': `'${long}.cjs'` }), [`${long}.cjs`]);
});

test('an extension without a name reaches nothing', () => {
	assert.deepEqual(reaching({ '.cjs': '', 'list.cjs': "const extension = '.cjs';\n" }), ['.cjs']);
});
