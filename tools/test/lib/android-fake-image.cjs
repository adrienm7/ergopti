// tools/test/lib/android-fake-image.cjs

/**
 * ==============================================================================
 * MODULE: Android Fake Image
 * DESCRIPTION:
 * Downloads the system of the emulated phone with the commands of the workflow, from a
 * server made of a few lines that cuts the archive so many times or refuses it.
 *
 * ROOT CAUSE:
 * The server closed the archive of Android 8 before its end (« Premature EOF »), and the
 * run was red before anything was tried on the keyboard (2026-12-31).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const programs = require('node:child_process');
const { bashExecutable } = require('../../lib/host/git-bash.cjs');

const DOWNLOAD = 'Download the system of the phone';
const CUT = 'Warning: An error occurred while preparing SDK package System Image: Premature EOF.';
const REFUSED = "Warning: Failed to find package 'system-images;android-0'";

/**
 * Runs the step against a server that fails so many times with this message.
 * @returns {{status: number, stdout: string, stderr: string, asked: string[]}}
 */
function downloadAfter(failures, message, run) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'android-image-'));
	try {
		const tools = path.join(root, 'cmdline-tools', 'latest', 'bin');
		fs.mkdirSync(tools, { recursive: true });
		const asked = path.join(root, 'asked');
		fs.writeFileSync(
			path.join(tools, 'sdkmanager'),
			[
				'#!/bin/bash',
				'[ "$1" = --install ] || exit 0',
				`echo "$*" >> "${asked}"`,
				`[ "$(wc -l < "${asked}")" -gt ${failures} ] && exit 0`,
				`echo "${message}" >&2`,
				'exit 1',
				''
			].join('\n'),
			{ mode: 0o755 }
		);
		const { status, stdout, stderr } = programs.spawnSync(bashExecutable(), ['-e', '-c', run], {
			encoding: 'utf8',
			env: {
				PATH: process.env.PATH,
				ANDROID_HOME: root,
				RUNNER_TEMP: root,
				IMAGE: 'the image',
				PAUSE_SECONDS: '0'
			}
		});
		return { status, stdout, stderr, asked: fs.readFileSync(asked, 'utf8').trim().split('\n') };
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

/** The system is asked for three times at most, before the phone is made; what the server refuses is asked once. */
function checkImage(steps) {
	const at = steps.findIndex(({ name }) => name === DOWNLOAD);
	const makes = steps.findIndex(({ run }) => run?.includes('create avd'));
	assert.ok(at >= 0 && at < makes, 'the system is there before the phone is made');
	const others = steps.filter(({ run }, i) => i !== at && /sdkmanager/.test(run ?? ''));
	assert.deepEqual(others, [], 'nothing else is downloaded without another try');
	assert.ok(Number(steps[at].env.PAUSE_SECONDS) > 0, 'the server has some time between two tries');
	if (process.platform !== 'linux') return;
	const { run } = steps[at];
	const first = downloadAfter(0, CUT, run);
	assert.deepEqual([first.status, first.asked.length], [0, 1], first.stderr);
	assert.match(first.asked[0], /platform-tools emulator the image$/);
	const third = downloadAfter(2, CUT, run);
	assert.deepEqual([third.status, third.asked.length], [0, 3], third.stderr);
	assert.match(third.stdout, /::warning::.*\(try 1 of 3\)/);
	const never = downloadAfter(3, CUT, run);
	assert.deepEqual([never.status, never.asked.length], [1, 3], never.stderr);
	assert.match(never.stderr, /Premature EOF/, 'what the server said is shown');
	assert.match(never.stdout, /::error::.*the keyboard was not tried/);
	const refused = downloadAfter(3, REFUSED, run);
	assert.deepEqual([refused.status, refused.asked.length], [1, 1], 'a refusal is not asked again');
	assert.match(refused.stderr, /Failed to find package/);
}

module.exports = Object.freeze({ checkImage });
