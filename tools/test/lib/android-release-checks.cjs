// tools/test/lib/android-release-checks.cjs

/**
 * ==============================================================================
 * MODULE: Checks Of The Android Release
 * DESCRIPTION:
 * What a release of the Android keyboard holds, which steps make it and who calls
 * them: the part of test-android-app.cjs that reads the workflows.
 *
 * FEATURES & RATIONALE:
 * 1. R8 joins methods and classes, so a crash report needs the mapping of its own
 *    version: a release without it is refused.
 * 2. The signing key reaches the two steps that need it, and no test.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const zlib = require('node:zlib');
const YAML = require('yaml');
const { gather, mappingAsset } = require('../../build/android.cjs');
const { ANDROID_JOB } = require('../../ci/scope/part-plan.cjs');
const products = require('../../lib/product/products.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');

const { APK: ANDROID_APK, MAPPING } = require(
	repoPaths.abs('ergoptia.android', 'tools', 'build-apk.cjs')
);

const actionPath = (name) => repoPaths.rel('github', `actions/${name}`);
const readYaml = (file) =>
	YAML.parse(fs.readFileSync(path.join(repoPaths.REPO_ROOT, file), 'utf8'));

/** Both jobs that build the app take its packages from one action, whose tries all fit in the job. */
function checkPackages(release) {
	const { build } = readYaml(repoPaths.rel('github.workflows', 'android-emulator.yml')).jobs;
	const TOOLS = actionPath('install-android-tools');
	for (const steps of [release, build.steps]) {
		assert.equal(steps.filter(({ uses }) => uses === `./${TOOLS}`).length, 1);
		assert.ok(!steps.some(({ run }) => run?.includes('ubuntu_apt')), 'one way to install them');
	}
	const { steps } = readYaml(`${TOOLS}/action.yml`).runs;
	const names = `node ${repoPaths.rel('tools.lib', 'android-app.cjs')} packages`;
	const [install, ...others] = steps.filter(({ run }) => run?.includes('ubuntu_apt.py'));
	assert.ok(install.run.includes(names) && others.length === 0);
	const [, seconds] = / --download-attempt-seconds=(\d+) /.exec(install.run);
	const apt = fs.readFileSync(repoPaths.abs('tools.ci', 'runner/ubuntu_apt.py'), 'utf8');
	const [, bounds] = /^APT_DOWNLOAD_ATTEMPT_TIMEOUTS_SECONDS = \(([\d, ]+)\)$/m.exec(apt);
	// The index keeps the usual tries, and the archives take as many of the length named here.
	const tries = bounds.split(',').map(Number);
	const slowest = tries.reduce((sum, bound) => sum + bound + Number(seconds), 0);
	assert.ok(slowest < build['timeout-minutes'] * 60, 'the job outlives every try of a download');
}

/** The key goes where it is needed, and every file of a release is uploaded. */
function checkAction() {
	const text = fs.readFileSync(repoPaths.abs('github', 'actions/build-android/action.yml'), 'utf8');
	const { steps } = YAML.parse(text).runs;
	checkPackages(steps);
	const keyed = steps.filter((step) => JSON.stringify(step).includes('inputs.keystore'));
	assert.deepEqual(
		keyed.map(({ name }) => name),
		['Require the signing key of a release', 'Sign the APK of the release'],
		'The key reaches no test and no package'
	);
	const upload = steps.find((step) => step.with?.name === 'assets-android');
	assert.equal(upload.if, "inputs.release == 'true'");
	const suffix = ANDROID_APK.slice(products.name('app', 'asset_stem').length);
	assert.deepEqual(upload.with.path.trim().split('\n'), [
		`\${{ runner.temp }}/android-apk/*${suffix}`,
		`\${{ runner.temp }}/android-apk/*${suffix}.sha256`,
		// The languages and the pictures the app downloads: the publication attaches every file it receives.
		`\${{ runner.temp }}/android-apk/*${suffix.replace('.apk', '-words-*.gz')}`,
		`\${{ runner.temp }}/android-apk/*${suffix.replace('.apk', '-pictures.zip')}`,
		`\${{ runner.temp }}/android-apk/*${mappingAsset(suffix, MAPPING)}`
	]);
	const publisher = repoPaths.abs('github', 'actions/publish-release/action.yml');
	assert.ok(
		fs
			.readFileSync(publisher, 'utf8')
			.includes(`! -s release-assets/${mappingAsset(ANDROID_APK, MAPPING)} ]`),
		'an APK whose crash reports nobody could read is not published'
	);
}

/** A release holds, outside its APK, what turns a crash report into lines of the sources. */
function checkRelease() {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'android-release-'));
	try {
		const [out, folder] = [path.join(root, 'out'), path.join(root, 'release')];
		for (const beside of ['languages', 'pictures'])
			fs.mkdirSync(path.join(out, beside), { recursive: true });
		const made = { 'a-android.apk': 'app', 'a.aab': 'bundle', 'mapping.txt': 'lines' };
		const beside = { 'languages/a-words-fr.gz': 'words', 'pictures/a-pictures.zip': 'drawings' };
		for (const [name, text] of Object.entries({ ...made, ...beside }))
			fs.writeFileSync(path.join(out, name), text);
		gather(out, folder, { APK: 'a-android.apk', BUNDLE: 'a.aab', MAPPING: 'mapping.txt' });
		assert.deepEqual(fs.readdirSync(folder).sort(), [
			...['a-android-mapping.txt.gz', 'a-android.apk', 'a-android.apk.sha256'],
			...['a-pictures.zip', 'a-words-fr.gz', 'a.aab']
		]);
		const lines = fs.readFileSync(path.join(folder, 'a-android-mapping.txt.gz'));
		assert.equal(zlib.gunzipSync(lines).toString(), 'lines');
		fs.rmSync(path.join(out, 'mapping.txt'));
		assert.throws(
			() => gather(out, folder, { APK: 'a-android.apk', BUNDLE: 'a.aab', MAPPING: 'mapping.txt' }),
			/ENOENT.*mapping\.txt/
		);
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

/** The step of a job that runs the action. */
function call(file, job) {
	const body = YAML.parse(fs.readFileSync(repoPaths.abs('github.workflows', file), 'utf8')).jobs[
		job
	];
	const step = body.steps.find(
		({ uses }) => uses === `./${repoPaths.rel('github', 'actions/build-android')}`
	);
	assert.ok(step, `${file}: ${job} builds the app`);
	return { body, step };
}

/** A change's red is fatal; a release goes on without the app, and says it. */
function checkCallers() {
	const tests = call('ci.yml', 'android');
	assert.equal(tests.body.name, ANDROID_JOB, 'The change plan reads this job as the proof');
	assert.equal(tests.step['continue-on-error'], undefined);
	assert.deepEqual(tests.step.with, { release: 'false' });
	for (const [file, job, publisher, plan] of [
		['ci-release.yml', 'android-apk', 'release', 'publication-plan'],
		['prerelease-fast.yml', 'android', 'publish', 'plan']
	]) {
		const { step } = call(file, job);
		assert.equal(step['continue-on-error'], true, `${file}: the release goes on`);
		assert.equal(step.with.release, 'true');
		assert.equal(
			step.with.tag,
			`\${{ needs.${plan}.outputs.tag }}`,
			'The app downloads from there'
		);
		const { jobs } = YAML.parse(fs.readFileSync(repoPaths.abs('github.workflows', file), 'utf8'));
		assert.ok(jobs[publisher].needs.includes(job), `${file}: the release waits for the APK`);
	}
}

module.exports = Object.freeze({ checkAction, checkCallers, checkRelease });
