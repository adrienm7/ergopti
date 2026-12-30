// tools/build/mobile/ios.cjs

/**
 * ==============================================================================
 * MODULE: iOS App Commands
 * DESCRIPTION:
 * Runs a tool of the iOS keyboard from its folder in the paths manifest, so that
 * package.json and the workflows name none of its files.
 *
 * USAGE:
 *   node {tools.build}/mobile/ios.cjs prepare            writes the resources, and on a Mac the project
 *   node {tools.build}/mobile/ios.cjs unit               writes the resources, runs the tests that need no screen
 *   node {tools.build}/mobile/ios.cjs ipa [variant]      builds the app for a device, for anyone to sign (Mac only)
 *   node {tools.build}/mobile/ios.cjs check-ipa <file>   says what is wrong with such a package
 *   node {tools.build}/mobile/ios.cjs simulator [type]…  builds the app and types with it (Mac only)
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');

const APP = repoPaths.abs('ergoptia.ios');

/** Runs a program; its exit code is ours. */
function run(program, args) {
	const result = spawnSync(program, args, { stdio: 'inherit' });
	if (result.error) throw result.error;
	if (result.status !== 0) process.exit(result.status ?? 1);
}

const tool = (name, args = []) => run(process.execPath, [path.join(APP, 'tools', name), ...args]);

const [command, ...args] = process.argv.slice(2);
if (command === 'prepare' && args.length === 0) {
	tool('make-resources.mjs');
	if (process.platform === 'darwin') tool('make-project.mjs');
} else if (command === 'unit' && args.length === 0) {
	tool('make-resources.mjs');
	const scratch = path.join(APP, 'out', 'core');
	// Optimized: every layout and every hotstring case then take seconds, not minutes.
	// A read past the end of the data ends the tests, as it ends the keyboard.
	const checked = ['-Xswiftc', '-assert-config', '-Xswiftc', 'Debug'];
	const optimized = ['-c', 'release', '-Xswiftc', '-enable-testing', ...checked];
	run('swift', ['test', '--package-path', APP, '--scratch-path', scratch, ...optimized]);
} else if (command === 'ipa' && args.length <= 1) tool('make-ipa.mjs', args);
else if (command === 'check-ipa' && args.length === 1) tool('check-ipa.mjs', args);
else if (command === 'simulator') tool('run-simulator.mjs', args);
else
	throw new Error(
		'usage: ios.cjs prepare | unit | ipa [variant] | check-ipa <file> | simulator [device type]…'
	);
