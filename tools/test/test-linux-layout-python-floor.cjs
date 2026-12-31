// tools/test/test-linux-layout-python-floor.cjs

/**
 * The « Installer tests on Python 3.8 » job of linux-layout.yml proves the
 * installers still run on the oldest interpreter Ubuntu 20.04 and Debian 11
 * ship. actions/setup-python has no 3.8 build for Ubuntu 26.04, so once
 * ubuntu-latest moved there the job stopped before any test. The job must name
 * an Ubuntu release that setup-python serves 3.8 for.
 *
 * The scripts that run on the computers of the users keep the same floor: the
 * argument « newline » of Path.write_text came with Python 3.10, and stopped
 * there the check of the generated xkb files.
 */
'use strict';
const { expand: repoPath } = require('#paths');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const repoPaths = require('#paths');
const pipeline = require('./ci-pipeline.cjs');

const REL = repoPath('{github.workflows}/linux-layout.yml');
// actions/python-versions versions-manifest.json, read on 2026-11-14: the
// releases holding the last 3.8 build (3.8.18) for linux x64.
const RELEASES_WITH_PYTHON_38 = new Set(['20.04', '22.04', '24.04']);

/**
 * Problems of the python-floor job in one workflow text.
 * @param {string} text Workflow text.
 * @returns {string[]}
 */
function problems(text) {
	const job = pipeline.jobsOfText(text, REL).find((candidate) => candidate.id === 'python-floor');
	if (!job) return ['no python-floor job'];
	const errors = [];
	if (!/python-version:\s*'3\.8'/.test(job.body)) errors.push('the floor is not Python 3.8');
	const runner = pipeline.field(job.body, 'runs-on');
	const release = /^ubuntu-(\d+\.\d+)$/.exec(runner || '');
	if (!release || !RELEASES_WITH_PYTHON_38.has(release[1]))
		errors.push(`runner ${runner} has no setup-python 3.8 build`);
	return errors;
}

const workflow = fs.readFileSync(path.join(pipeline.ROOT, REL), 'utf8');
assert.deepEqual(problems(workflow), []);
const floating = workflow.replace(/runs-on: ubuntu-24\.04\b/, 'runs-on: ubuntu-latest');
assert.notEqual(floating, workflow, 'the runner mutation changes the workflow');
assert.deepEqual(problems(floating), ['runner ubuntu-latest has no setup-python 3.8 build']);

/** The folders whose Python runs on whatever interpreter the computer of a user has. */
const ON_THE_FLOOR = [
	repoPaths.rel('ergoptia.linux', 'layouts'),
	repoPaths.rel('generator', 'src', 'linux'),
	repoPaths.rel('tools', 'dev', 'field-report')
];
/** Path.write_text with « newline », over as many lines as the call takes. */
const TOO_RECENT = /\.write_text\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\bnewline\s*=/;

for (const call of ['p.write_text(a(b), newline="")', 'p.write_text(\n\tt,\n\tnewline="\\n",\n)'])
	assert.match(call, TOO_RECENT);
assert.doesNotMatch('p.write_text(t)\nopen(p, "w", newline="")', TOO_RECENT);

const scripts = execFileSync('git', ['ls-files', '-z', '--', ...ON_THE_FLOOR], {
	cwd: pipeline.ROOT,
	encoding: 'utf8'
})
	.split('\0')
	.filter((file) => file.endsWith('.py'));
for (const folder of ON_THE_FLOOR)
	assert.ok(
		scripts.some((file) => file.startsWith(`${folder}/`)),
		`${folder} holds no Python: the list is out of date`
	);
assert.deepEqual(
	scripts.filter((file) =>
		TOO_RECENT.test(fs.readFileSync(path.join(pipeline.ROOT, file), 'utf8'))
	),
	[],
	'Path.write_text takes « newline » from Python 3.10 only: write_bytes keeps the line ends too'
);
console.log(
	`[OK] Linux layout Python floor: the 3.8 job names a runner setup-python serves, and ${scripts.length} scripts keep to it.`
);
