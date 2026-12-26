// tools/test/test-android-app.cjs

/**
 * ==============================================================================
 * MODULE: Android App Pipeline Gate
 * DESCRIPTION:
 * Holds how the Android keyboard is tested and published: which changes run it,
 * what happens without its tools, its network or its key, and that a signing key
 * reaches the two steps that need it alone.
 *
 * ROOT CAUSES:
 * 1. A change to the app was a « shared application tree »: it ran the three
 *    desktop lanes and never built the app.
 * 2. EngineCheck printed its differences and ended with success, so no run of it
 *    could fail.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const Android = require('../lib/android-app.cjs');
const Impact = require('../ci/change-impact.cjs');
const { ANDROID_JOB } = require('../ci/part-plan.cjs');
const products = require('../lib/products.cjs');

const TOOLS = repoPaths.abs('ergoptia.android', 'tools');
const { LOCK } = require(path.join(TOOLS, 'libraries.cjs'));
const workflow = (name) => fs.readFileSync(repoPaths.abs('github.workflows', name), 'utf8');
const app = (...parts) => repoPaths.rel('ergoptia.android', ...parts);

/** The app's files run its job and no desktop lane; the data it reads runs its job too. */
function checkScope() {
	const ports = {
		domains: [],
		closure: Object.fromEntries(Impact.LANES.map((lane) => [lane, new Set()])),
		named: () => false,
		siteClosure: new Set(),
		siteRead: () => false
	};
	const source = app('src', 'keyboard', 'Board.java');
	const plan = Impact.planImpact([source], ports);
	assert.equal(plan.android, source);
	assert.deepEqual(plan.lanes, { windows: false, macos: false, linux: false });
	assert.equal(plan.site, false);
	for (const file of [
		repoPaths.rel('layouts.registry', 'ergopti', 'ergopti.keylayout'),
		repoPaths.expand('{packages}/features/hotstrings/_generated/web/catalogue/index.json')
	])
		assert.equal(Impact.planImpact([file], ports).android, file, 'Shared data reaches the app');
	for (const file of [app('README.md'), repoPaths.rel('ergoptia.macos', 'init.lua')])
		assert.equal(Impact.planImpact([file], ports).android, '', `${file} runs no Android job`);
	for (const input of Android.INPUTS)
		assert.ok(fs.existsSync(path.join(repoPaths.REPO_ROOT, input)), `${input} exists`);
}

/** Runs a part of libraries.cjs with a curl of ours, and an empty folder of libraries. */
function fetchWith(curl) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-android-app-'));
	try {
		const bin = path.join(folder, 'bin');
		fs.mkdirSync(bin);
		fs.writeFileSync(path.join(bin, 'curl'), `#!/bin/sh\n${curl}\n`, { mode: 0o755 });
		const kept = path.join(folder, 'libraries');
		const { status, stderr } = spawnSync(
			process.execPath,
			[
				'-e',
				`const l = require(${JSON.stringify(path.join(TOOLS, 'libraries.cjs'))}); l.runTool(() => l.files('api'));`
			],
			{
				encoding: 'utf8',
				env: {
					...process.env,
					ANDROID_LIBRARIES: kept,
					PATH: `${bin}${path.delimiter}${process.env.PATH}`
				}
			}
		);
		return { status, stderr, kept: fs.readdirSync(kept) };
	} finally {
		fs.rmSync(folder, { recursive: true });
	}
}

/** The network's refusals and a wrong file are two different answers, and neither is kept. */
function checkDownloads() {
	const refused = fetchWith('echo "could not resolve host" >&2; exit 6');
	assert.equal(refused.status, Android.NETWORK_EXIT);
	assert.match(refused.stderr, /^Network: https:.*could not resolve host/m);
	assert.deepEqual(refused.kept, []);
	const wrong = fetchWith('while [ "$1" != -o ]; do shift; done; echo other > "$2"');
	assert.equal(wrong.status, 1);
	assert.match(wrong.stderr, /not the locked/);
	assert.deepEqual(wrong.kept, []);
	const names = LOCK.libraries.map((library) => path.posix.basename(library.path));
	assert.equal(new Set(names).size, names.length, 'Each library has a file name of its own');
	for (const { sha256, repository, path: file } of LOCK.libraries) {
		assert.match(sha256, /^[0-9a-f]{64}$/, file);
		assert.ok(Object.hasOwn(LOCK.repositories, repository), file);
	}
}

/** A host without the tools says what to install. */
function checkHost() {
	assert.match(Android.unavailable('/nowhere'), /aapt.*apt-get install aapt /);
	assert.match(workflow('ci-android.yml'), /tools\/lib\/android-app\.cjs packages/);
}

/** The steps of the workflow's job, each from its dash to the next. */
const steps = (text) => text.split(/\n(?= {6}- )/).slice(1);

function checkWorkflow() {
	const text = workflow('ci-android.yml');
	const secret = /secrets\.ANDROID_KEYSTORE/;
	const named = steps(text)
		.filter((step) => secret.test(step))
		.map((step) => /name: (.+)/.exec(step)[1]);
	assert.deepEqual(named, ['Look for the signing key', 'Sign the APK of the release']);
	const [head] = text.split(/\n {4}steps:\n/);
	assert.doesNotMatch(head, secret, 'The job hands the key to no other step');
	assert.match(text, /continue-on-error: \$\{\{ inputs\.release \}\}/);
	const [upload] = steps(text).filter((step) => step.includes('name: assets-android'));
	assert.match(upload, /if: inputs\.release && steps\.key\.outputs\.run == 'true'/);
	const apk = `${products.name('app', 'asset_stem')}-android.apk`;
	for (const file of [apk, `${apk}.sha256`])
		assert.ok(upload.includes(`${app('out', file)}\n`), `${file} is uploaded`);
	assert.ok(!/test\.apk/.test(upload), 'The APK of the tests is never published');
	const [caller, job] = ANDROID_JOB.split(' / ');
	assert.ok(text.includes(`name: '${job}'`));
	assert.ok(workflow('ci.yml').includes(`name: '${caller}'`));
	for (const file of ['ci-release.yml', 'prerelease-fast.yml'])
		assert.match(
			workflow(file),
			/uses: \.\/\.github\/workflows\/ci-android\.yml\n {4}with:\n {6}release: true\n/,
			`${file} signs the APK`
		);
}

/** EngineCheck can fail: each of its findings is counted, and a count ends it in error. */
function checkEngineCheck() {
	const java = fs.readFileSync(
		repoPaths.abs('ergoptia.android', 'tests', 'unit', 'EngineCheck.java'),
		'utf8'
	);
	for (const word of ['DIFF', 'LOST', 'OUT', 'OVERLAP', 'MISSING', 'STAR', 'NOTHING'])
		assert.match(java, new RegExp(`problem\\(\\s*"${word}`), `${word} is counted`);
	assert.match(java, /if \(problems > 0\) \{[^}]*System\.exit\(1\);/);
}

checkScope();
checkDownloads();
checkHost();
checkWorkflow();
checkEngineCheck();
console.log(`Android app: ${Android.INPUTS.length} inputs, ${LOCK.libraries.length} libraries OK`);
