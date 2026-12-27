// tools/test/test-ci-apt-steps.cjs

/**
 * ==============================================================================
 * MODULE: Ubuntu Packages Install In A Step Of Their Own
 * DESCRIPTION:
 * Refuses a CI step that fetches Ubuntu packages under the short time limit of
 * the test it runs next. The limit then measures the mirror, not the test.
 *
 * ROOT CAUSE ENCODED:
 * « Qualify X11 input source activation » had three minutes for its packages
 * and its test. On 2026-12-27 the mirror gave 100 KB/s: the index of the
 * archive alone took them, the step was red and the version was not published.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const YAML = require('yaml');
const repoPaths = require('../lib/repo-paths.cjs');

/** The least a step that fetches packages is given, by the steps that do only that. */
const LEAST_MINUTES = 10;
const INSTALLS = /ubuntu_apt\.py|\bapt(?:-get)? (?:-\S+ )*install\b/;

/**
 * The steps of a workflow that fetch packages under a shorter limit.
 * @param {string} text A workflow.
 * @returns {string[]} Their job and name.
 */
function hurried(text) {
	return Object.entries(YAML.parse(text).jobs ?? {}).flatMap(([job, { steps = [] }]) =>
		steps
			.filter((step) => INSTALLS.test(step.run ?? ''))
			.filter((step) => step['timeout-minutes'] < LEAST_MINUTES)
			.map((step) => `${job}: ${step.name}`)
	);
}

const step = (minutes, run) =>
	YAML.stringify({ jobs: { a: { steps: [{ name: 'b', 'timeout-minutes': minutes, run }] } } });
const INSTALL = 'sudo python3 "$GITHUB_WORKSPACE/x/ubuntu_apt.py" -y xvfb\npython3 test.py';
assert.deepEqual(hurried(step(3, INSTALL)), ['a: b']);
assert.deepEqual(hurried(step(3, 'sudo apt-get -y install xvfb')), ['a: b']);
assert.deepEqual(hurried(step(20, INSTALL)), []);
assert.deepEqual(hurried(step(undefined, INSTALL)), [], 'the limit of the job is another matter');
assert.deepEqual(hurried(step(3, 'python3 test.py')), []);

const folder = repoPaths.abs('github.workflows');
const files = fs.readdirSync(folder).filter((name) => /\.ya?ml$/.test(name));
const texts = files.map((name) => fs.readFileSync(path.join(folder, name), 'utf8'));
assert.ok(
	texts.some((text) => INSTALLS.test(text)),
	'the scan must find the steps that install'
);
assert.deepEqual(
	texts.flatMap((text, index) => hurried(text).map((found) => `${files[index]}, ${found}`)),
	[],
	'install in a step of its own, « Install prerequisites for … », with 20 minutes'
);
console.log('[OK] No CI step fetches Ubuntu packages under the time limit of a test.');
