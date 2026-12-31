// tools/test/lib/android-emulator-workflow.cjs

/**
 * ==============================================================================
 * MODULE: Android Emulator Workflow Checks
 * DESCRIPTION:
 * What the workflow that types on emulated phones tries: which versions of Android,
 * the ones a person asks for or all, and with which tools.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const repoPaths = require('../../lib/repo-paths.cjs');

const Compared = require(repoPaths.abs('ergoptia.android', 'tools', 'compare-keyboards.cjs'));

/** What the longest keyboard took on the slowest phone, Android 16 on 2026-12-31, and the room a slower one needs. */
const SLOWEST_MS = 246000;
const ROOM = 1.25;

/** The oldest and the newest Android of the manifest are both tried. */
function checkSystems({ jobs, on }) {
	const text = fs.readFileSync(repoPaths.abs('ergoptia.android', 'AndroidManifest.xml'), 'utf8');
	const [, oldest, newest] = /minSdkVersion="(\d+)" android:targetSdkVersion="(\d+)"/.exec(text);
	const tried = JSON.parse(`[${on.workflow_dispatch.inputs.systems.default}]`);
	assert.equal(
		jobs.type.strategy.matrix.api,
		"${{ fromJSON(format('[{0}]', inputs.systems)) }}",
		'the versions asked for are the ones tried'
	);
	for (const api of [oldest, newest]) assert.ok(tried.includes(Number(api)), `Android ${api}`);
	const commands = jobs.type.steps.map(({ run }) => run ?? '').join('\n');
	assert.doesNotMatch(commands, /\$\{\{ *(matrix|inputs)\./, 'what a person types is no command');
	for (const script of [
		'type-on-systems.cjs',
		'type-with-keyboard.cjs',
		'compare-keyboards.cjs',
		'type-from-bundle.cjs',
		'type-in-fields.cjs',
		'hold-backspace.cjs',
		'offer-capture.cjs',
		'measure-frames.cjs',
		'measure-opening.cjs',
		'restore-backup.cjs'
	])
		assert.ok(commands.includes(script), script);
}

/** Each keyboard is tried by a step of its own, with room for a slower phone, and all are judged after the last. */
function checkComparison({ jobs }) {
	const { GIVEN_MS, JUDGE, WHO, judge } = Compared;
	const { steps } = jobs.type;
	const at = [...Object.keys(WHO), JUDGE].map((what) =>
		steps.findIndex(({ run }) => run?.endsWith(`compare-keyboards.cjs ${what}`))
	);
	assert.ok(!at.includes(-1), 'each keyboard has its step');
	assert.deepEqual(
		[...at].sort((a, b) => a - b),
		at,
		'all are tried before they are judged'
	);
	for (const i of at) assert.match(steps[i].if, /^always\(\)/, 'one that failed stops no other');
	for (const i of at.slice(0, -1))
		assert.ok(GIVEN_MS < steps[i]['timeout-minutes'] * 60000, 'it ends before it is stopped');
	assert.ok(GIVEN_MS >= SLOWEST_MS * ROOM, 'a phone a little slower is no fault of the keyboard');

	const did = (good, whole = true) => ({
		keyboard: 'a keyboard',
		counts: { deed: { good, tried: Compared.TIMES } },
		whole
	});
	const all = did(Compared.TIMES);
	const results = { android: all, ours: all, bare: all };
	assert.deepEqual(judge(results), []);
	assert.deepEqual(judge({ ...results, ours: did(0) }), ['deed']);
	assert.throws(() => judge({ ...results, android: did(0) }), /sees no keyboard/);
	for (const who of Object.keys(WHO)) {
		const { [who]: _, ...others } = results;
		assert.throws(() => judge(others), /not wholly tried/, `without ${who} nothing is judged`);
		assert.throws(() => judge({ ...others, [who]: did(1, false) }), /not wholly tried/);
	}
}

module.exports = Object.freeze({ checkComparison, checkSystems });
