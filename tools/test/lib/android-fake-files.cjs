// tools/test/lib/android-fake-files.cjs

/**
 * ==============================================================================
 * MODULE: Files Of A Made-Up Phone
 * DESCRIPTION:
 * Plays the labels Android puts on files, to prove that what a test places in the
 * application is readable there.
 *
 * ROOT CAUSE ENCODED:
 * On 2026-12-31 three of the four backups of Android 14 came back empty. The test
 * had placed files the phone labeled for an installation already gone.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const programs = require('node:child_process');
const { mock } = require('node:test');
const repoPaths = require('../../lib/repo-paths.cjs');

const [GONE, HERE] = ['c195', 'c197'].map((own) => `u:object_r:app_data_file:s0:${own},c768`);

/** Places a file on a phone whose adb still labels for an installation that is gone; prints each label. */
function play() {
	const labels = {};
	mock.method(programs, 'spawnSync', (_program, [verb, ...args]) => {
		if (verb === 'push') labels[args[1]] = GONE;
		const [, label, folder] = /^chcon -R (\S+) (\S+)$/.exec(args.join(' ')) ?? [];
		for (const file of Object.keys(labels))
			if (path.posix.dirname(file) === folder) labels[file] = label;
		const said = args[0] === 'ls' ? `${HERE} ${args.at(-1)}\n` : '';
		return { status: 0, stdout: Buffer.from(said), stderr: '' };
	});
	const { DATA, put } = require(repoPaths.abs('ergoptia.android', 'tools', 'restore-backup.cjs'));
	put('files/words.json', '{}');
	console.log(JSON.stringify({ file: `${DATA}/files/words.json`, labels }));
}

/** What the backup test places carries the label of the application installed now. */
function checkPlaced() {
	const { status, stdout, stderr } = programs.spawnSync(process.execPath, [__filename], {
		encoding: 'utf8'
	});
	assert.equal(status, 0, stderr);
	const { file, labels } = JSON.parse(stdout);
	assert.deepEqual(labels, { [file]: HERE }, 'the application can read what was placed');
}

if (require.main === module) play();

module.exports = Object.freeze({ checkPlaced });
