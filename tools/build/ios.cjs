// tools/build/ios.cjs

/**
 * ==============================================================================
 * MODULE: iOS App Commands
 * DESCRIPTION:
 * Runs a tool of the iOS keyboard from its folder in the paths manifest, so that
 * package.json and the workflows name none of its files.
 *
 * USAGE:
 *   node {tools.build}/ios.cjs prepare [--test-key]
 *                                                 writes the resources, and on a Mac the project
 *   node {tools.build}/ios.cjs unit               writes the resources, runs the tests that need no screen
 *   PHONE_FILES_RELEASE=<tag> PHONE_FILES_FOLDER=<folder> node {tools.build}/ios.cjs read
 *                                                 reads the files of the languages of a release as the
 *                                                 application that will download them
 *   node {tools.build}/ios.cjs ipa                builds the light app for a device, for anyone to sign (Mac only)
 *   node {tools.build}/ios.cjs ipa offline        makes the offline one of that same build
 *   node {tools.build}/ios.cjs check-ipa <file>   says what is wrong with such a package
 *   node {tools.build}/ios.cjs simulator [type]…  builds the app and types with it (Mac only)
 * PHONE_DATA=offline before « prepare » gives the simulator every language too; the files that --test-key makes are
 * signed with a throwaway key, and no package is made of them.
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');

const APP = repoPaths.abs('ergoptia.ios');

/** Runs a program; its exit code is ours. */
function run(program, args) {
	const result = spawnSync(program, args, { stdio: 'inherit' });
	if (result.error) throw result.error;
	if (result.status !== 0) process.exit(result.status ?? 1);
}

const tool = (name, args = []) => run(process.execPath, [path.join(APP, 'tools', name), ...args]);

const [command, ...args] = process.argv.slice(2);
if (command === 'prepare' && args.every((arg) => arg === '--test-key') && args.length <= 1) {
	tool('make-resources.mjs', args);
	if (process.platform === 'darwin') tool('make-project.mjs');
} else if (['unit', 'read'].includes(command) && args.length === 0) {
	const isRead = command === 'read';
	if (isRead) tool('read-files.mjs');
	else tool('make-resources.mjs', ['--test-key']);
	const scratch = path.join(APP, 'out', 'core');
	// Optimized: every layout and every hotstring case then take seconds, not minutes.
	// A read past the end of the data ends the tests, as it ends the keyboard.
	const checked = ['-Xswiftc', '-assert-config', '-Xswiftc', 'Debug'];
	const optimized = ['-c', 'release', '-Xswiftc', '-enable-testing', ...checked];
	const chosen = isRead ? ['--filter', 'PublishedFilesTests'] : [];
	run('swift', ['test', '--package-path', APP, '--scratch-path', scratch, ...optimized, ...chosen]);
} else if (command === 'ipa' && args.length <= 1) tool('make-ipa.mjs', args);
else if (command === 'check-ipa' && args.length === 1) tool('check-ipa.mjs', args);
else if (command === 'simulator') tool('run-simulator.mjs', args);
else
	throw new Error(
		'usage: ios.cjs prepare [--test-key] | unit | read | ipa [variant] | check-ipa <file> | simulator [device type]…'
	);
