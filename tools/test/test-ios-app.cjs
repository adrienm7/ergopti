// tools/test/test-ios-app.cjs

/**
 * ==============================================================================
 * MODULE: iOS Keyboard Pipeline Gate
 * DESCRIPTION:
 * Holds when the iOS keyboard is tested: for its own files, for the shared data it
 * reads, and again after a red, but for no change of the Android app itself.
 *
 * ROOT CAUSES:
 * 1. The keyboard was tested on its own branch alone: a change of the shared words or
 *    of the shared settings could break it on dev and no run would have said so.
 * 2. A setting added to the shared pages stopped the iOS build on dev, and the push had
 *    said nothing: a host without Swift skipped the whole build. The settings need none.
 * 3. The Swift engine and the Java one are held together by the replay of the words,
 *    which skips Swift where no toolchain is: only the job of this gate always has one.
 * 4. Android gave some layouts a last part (« ansi »), and the iOS build, which reads what
 *    Android writes, stopped: only the job with Swift had said so.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const YAML = require('yaml');
const repoPaths = require('../lib/repo-paths.cjs');
const Ios = require('../lib/ios-app.cjs');
const { LANES } = require('../ci/scope/change-impact.cjs');
const { IOS_JOB } = require('../ci/scope/part-plan.cjs');
const { pushAfter } = require('./lib/phone-push.cjs');

const app = (...parts) => repoPaths.rel('ergoptia.ios', ...parts);
const dictionary = (...parts) => repoPaths.rel('dictionary.package', ...parts);

/** What the keyboard reads runs its tests, the Android app's own files do not. */
function checkScope() {
	for (const file of [
		app('src', 'core', 'Board.swift'),
		app('data', 'settings.toml'),
		dictionary('src', 'ios', 'engine', 'WordEngine.swift'),
		dictionary('src', 'android', 'engine', 'WordEngine.java'),
		dictionary('catalog', 'languages', 'context.toml'),
		repoPaths.expand('{packages}/features/touch-keyboard/catalog/common/settings/pages.json'),
		repoPaths.rel('ergoptia.android', 'tools', 'make-assets.mjs')
	]) {
		assert.ok(fs.existsSync(path.join(repoPaths.REPO_ROOT, file)), `${file} exists`);
		assert.ok(Ios.reaches(file), `${file} runs the iOS tests`);
	}
	for (const file of [
		app('README.md'),
		repoPaths.rel('ergoptia.android', 'src', 'keyboard', 'Board.java'),
		repoPaths.rel('ergoptia.macos', 'init.lua')
	])
		assert.ok(!Ios.reaches(file), `${file} runs no iOS test`);
	for (const input of Ios.INPUTS)
		assert.ok(fs.existsSync(path.join(repoPaths.REPO_ROOT, input)), `${input} exists`);
}

/** A push runs them for its change and for an older red, and never a desktop lane. */
function checkPlan() {
	const changed = pushAfter(IOS_JOB, 'success', [app('src', 'core', 'Board.swift')]);
	assert.equal(changed.ios, 'true');
	assert.equal(changed.android, 'false');
	for (const lane of LANES) assert.equal(changed[`lane_${lane}`], 'false', lane);
	assert.equal(changed.common_site, 'false');
	assert.equal(pushAfter(IOS_JOB, 'success', ['TODO.md']).ios, 'false');
	const carried = pushAfter(IOS_JOB, 'failure', ['TODO.md']);
	assert.equal(carried.ios, 'true', 'An older red runs it again');
	assert.equal(carried.carried_reds, IOS_JOB);
}

/** The job runs the tests, may fail the run, and compares both engines where Swift is. */
function checkJob() {
	const read = (file) =>
		YAML.parse(fs.readFileSync(repoPaths.abs('github.workflows', file), 'utf8')).jobs;
	const job = read('ci.yml').ios;
	assert.equal(job.name, IOS_JOB, 'The change plan reads this job as the proof');
	assert.equal(job['continue-on-error'], undefined);
	const commands = job.steps.map(({ run }) => run).filter(Boolean);
	for (const command of ['npm run test:ios', 'npm run test:word-context'])
		assert.ok(commands.includes(command), `the job runs « ${command} »`);
	assert.ok(job.steps.every((step) => step['continue-on-error'] === undefined));
}

/** Each shared setting is used by the keyboard or left out with its reason, on any host. */
function checkSettings() {
	const tool = repoPaths.abs('ergoptia.ios', 'tools', 'make-resources.mjs');
	const said = execFileSync(process.execPath, [tool, 'settings'], { encoding: 'utf8' });
	assert.match(said, /^[1-9]\d* settings, checked\.$/m);
}

/** The iOS build reads each layout the Android build writes, and refuses what it does not know. */
async function checkLayouts() {
	const pack = repoPaths.abs('ergoptia.android', 'tools', 'layout-pack.mjs');
	const { DEAD, readLayout, writeLayout } = await import(pathToFileURL(pack));
	const layout = {
		name: 'One',
		language: 'fr',
		rows: { KeyQ: ['q', null, `${DEAD}circ`, null], KeyW: ['', null, null, null] },
		dead: { circ: { a: 'â', [`${DEAD}circ`]: '^' } }
	};
	const bare = { name: 'Two', language: '', rows: {}, dead: {} };
	for (const written of [layout, bare, { ...layout, ansi: true }, { ...bare, ansi: true }])
		assert.deepEqual(readLayout(writeLayout(written)), written);
	const [part] = writeLayout(bare).slice(-1);
	for (const text of [
		'Two',
		`${writeLayout(bare)}${part}other`,
		`${writeLayout({ ...bare, ansi: true })}${part}`
	])
		assert.throws(() => readLayout(text), /^Error: Two: these are not the parts of a layout$/);
}

/** A host without Swift says so, and where to find it. */
function checkHost() {
	assert.match(Ios.unavailable(''), /swift not installed/);
}

checkScope();
checkPlan();
checkJob();
checkSettings();
checkHost();
checkLayouts().then(() => console.log(`iOS keyboard: ${Ios.INPUTS.length} inputs of its own OK`));
