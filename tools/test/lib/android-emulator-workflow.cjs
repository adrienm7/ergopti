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
		'measure-frames.cjs',
		'measure-opening.cjs',
		'restore-backup.cjs'
	])
		assert.ok(commands.includes(script), script);
}

module.exports = Object.freeze({ checkSystems });
