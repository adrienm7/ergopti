// tools/test/test-js-suite-failure-diagnostics.cjs

/**
 * Verify what the JS suite tells of a run, and that CI keeps it. How a red is told and
 * kept has its tests in the check runner.
 */
'use strict';

const assert = require('node:assert/strict');
const { dispatch } = require('./fixtures/js-suite-dispatch.cjs');
const { MEASURED_PREFIX } = require('./lib/bound-measurements.cjs');
const { SKIP_PREFIX } = require('./lib/host-capabilities.cjs');
const { expectedSeconds } = require('./lib/unit-durations.cjs');

const measured = dispatch([], { env: { GITHUB_SHA: 'not-a-commit', GITHUB_RUN_ID: '0' } });
assert.ifError(measured.error);
assert.equal(measured.exitCode, 0);
assert.ok(measured.checks.length > 1, 'the real runner must execute its registered checks');
const { header, words, marks, jobs, secondsOf, onRed } = measured.options;
assert.equal(header.suite, 'js');
assert.equal(header.mode, 'default');
assert.equal(
	header.ci_source_sha,
	null,
	'a local working tree must not claim a CI source identity'
);
assert.equal(header.ci_run_id, null);
assert.equal(header.ci_run_attempt, null);
assert.equal(jobs, 1);
assert.equal(words.title, 'Ergopti+ JS validation suite');
assert.match(words.advice, /--full/);
assert.equal(secondsOf(measured.checks[0]), expectedSeconds('js', measured.checks[0].id));
assert.match(measured.options.folder, /ergopti-js-suite-\w{6}$/, 'the folder CI uploads from');
// A case that did not run, and a value measured against its bound, must reach the log of
// a passing check.
assert.deepEqual({ ...marks }, { skipped: SKIP_PREFIX, measured: MEASURED_PREFIX });

const full = dispatch(['--full'], { env: { GITHUB_SHA: 'a'.repeat(40) } });
assert.equal(full.options.header.mode, 'full');
assert.equal(full.options.header.ci_source_sha, 'a'.repeat(40));
assert.deepEqual(
	Array.from(full.checks.slice(measured.checks.length), ({ id, repro }) => [id, repro]),
	[
		['slow-properties', 'npm run test:properties'],
		['slow-mutation', 'npm run test:mutation']
	],
	'full mode still enrolls the optional property and mutation suites'
);
assert.equal(new Set(full.checks.map((check) => check.ordinal)).size, full.checks.length);
assert.equal(full.options.words.title, 'Ergopti+ JS validation suite (full)');
assert.equal(full.options.words.advice, null);

assert.equal(dispatch([], { isGreen: false }).exitCode, 1, 'a red check keeps the aggregate red');
const failure = new Error('synthetic disk failure');
const broken = dispatch([], { failure });
assert.deepEqual([broken.exitCode, broken.errors], [1, [failure]], 'a run cut short is a failure');

// GitHub's annotations name the red check, on one line, and hold nothing it wrote.
onRed({ check: { name: 'unseen' } });
assert.equal(measured.output.length, 0, 'outside CI nothing is annotated');
const hosted = dispatch([], { env: { GITHUB_ACTIONS: 'true' } });
hosted.options.onRed({ check: { name: '100 % of\r\nit' }, stderr: 'private-child-output' });
assert.deepEqual(hosted.output, [
	'::error title=Shared validation check failed::100 %25 of%0D%0Ait'
]);

const pipeline = require('./ci-pipeline.cjs');
const timingStep = pipeline.findStep(
	'Retain shared validation timings, including interrupted runs'
);
assert.equal(timingStep.file, '.github/workflows/ci-common.yml');
assert.equal(timingStep.job, 'shared-validation');
const upload = timingStep.body;
const core = pipeline.job('shared-validation');
assert(core.indexOf(upload) > core.indexOf(pipeline.step(core, 'Run shared validation suite')));
assert.equal(
	pipeline.stepField(upload, 'if'),
	"always() && steps.common-lot.outputs.suite == 'js'"
);
assert.equal(pipeline.stepField(upload, 'uses'), 'actions/upload-artifact@v4');
assert.match(
	upload,
	/^ {10}name: core-js-timings-\$\{\{ steps\.common-lot\.outputs\.feature \}\}$/m
);
assert.match(upload, /^ {10}overwrite: true$/m);
assert.match(upload, /^ {10}path: \$\{\{ runner.temp \}\}\/ergopti-js-suite-\*\/timings\.ndjson$/m);
assert.doesNotMatch(
	upload,
	/assets-qualification/,
	'timings are not a native qualification receipt'
);

const failureStep = pipeline.findStep('Retain captured JS failure output');
assert.equal(failureStep.file, '.github/workflows/ci-common.yml');
assert.equal(failureStep.job, 'shared-validation');
const failureUpload = failureStep.body;
assert(
	core.indexOf(failureUpload) > core.indexOf(pipeline.step(core, 'Run shared validation suite'))
);
assert.equal(
	pipeline.stepField(failureUpload, 'if'),
	"always() && steps.common-lot.outputs.suite == 'js'"
);
assert.equal(pipeline.stepField(failureUpload, 'uses'), 'actions/upload-artifact@v4');
assert.match(
	failureUpload,
	/^ {10}name: core-js-failures-\$\{\{ steps\.common-lot\.outputs\.feature \}\}$/m
);
assert.match(
	failureUpload,
	/^ {10}path: \$\{\{ runner.temp \}\}\/ergopti-js-suite-\*\/failures\/\*\*$/m
);
assert.match(failureUpload, /^ {10}if-no-files-found: ignore$/m);
assert.match(failureUpload, /^ {10}overwrite: true$/m);
assert.doesNotMatch(failureUpload, /continue-on-error|core-js-timings|assets-qualification/);
const download = pipeline.findStep('Download completed feature timings').body;
assert.match(download, /^ {10}pattern: core-js-timings-\*$/m);
assert.doesNotMatch(download, /core-js-failures/, 'raw text cannot enter the strict timing union');

console.log('JS suite failure diagnostics: OK');
