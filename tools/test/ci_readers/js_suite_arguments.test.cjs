// tools/test/ci_readers/js_suite_arguments.test.cjs

/**
 * ==============================================================================
 * MODULE: JavaScript Suite Arguments Tests
 * DESCRIPTION:
 * The command lines run-js-suite.cjs refuses, before it runs or writes anything.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const test = require('node:test');
const { run } = require('./support/suite_run.cjs');

for (const [message, ...uses] of [
	['A nonempty --feature selector is required.', ['--feature'], ['--feature=']],
	[
		'--jobs requires a positive integer or auto.',
		['--jobs=0'],
		['--jobs=-1'],
		['--jobs=1.5'],
		['--jobs='],
		['--jobs=many']
	],
	[
		'--only requires a comma-separated list of check ids.',
		['--feature=alpha', '--only='],
		['--feature=alpha', '--only=green,']
	],
	['--checks requires a comma-separated list of check ids.', ['--checks='], ['--checks=green,']],
	[
		'--feature, --checks, --always, --list-features and --full are mutually exclusive.',
		['--full', '--always'],
		['--feature=alpha', '--checks=green'],
		['--list-features', '--full'],
		['--feature=alpha', '--list-features']
	],
	['--only narrows a --feature lot.', ['--only=green'], ['--checks=green', '--only=green']],
	['--full runs its checks one after another.', ['--full', '--jobs=2']],
	['--only names checks this lot does not hold: red, x', ['--feature=alpha', '--only=green,red,x']],
	['Unknown or duplicate JS suite argument: --other', ['--other']],
	['Unknown or duplicate JS suite argument: --full', ['--full', '--full']],
	[
		'Unknown or duplicate JS suite argument: --list-features',
		['--list-features', '--list-features']
	],
	['Unknown or duplicate JS suite argument: --feature=beta', ['--feature=alpha', '--feature=beta']],
	['Unknown or duplicate JS suite argument: --jobs=2', ['--jobs=1', '--jobs=2']],
	['Unknown or duplicate JS suite argument: --always', ['--always', '--always']],
	['Unknown or duplicate JS suite argument: --checks=red', ['--checks=green', '--checks=red']],
	[
		'Unknown or duplicate JS suite argument: --only=last',
		['--feature=alpha', '--only=green', '--only=last']
	]
])
	test(`refused: ${message}`, (t) => {
		for (const use of uses) {
			const { status, stdout, stderr, folder } = run(t, use);
			assert.deepEqual([status, stdout], [1, ''], use.join(' '));
			assert.ok(stderr.includes(`\nError: ${message}\n`), stderr);
			assert.deepEqual(fs.readdirSync(folder), []);
		}
	});
