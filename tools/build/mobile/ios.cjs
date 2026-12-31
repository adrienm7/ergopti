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
 *                                                 (on Linux, measured: --places | --raise, see gate.cjs)
 *   node {tools.build}/mobile/ios.cjs ipa [variant]      builds the app for a device, for anyone to sign (Mac only)
 *   node {tools.build}/mobile/ios.cjs check-ipa <file>   says what is wrong with such a package
 *   node {tools.build}/mobile/ios.cjs simulator [part]…  builds the app and types with it, or « build » alone (Mac only)
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');

const APP = repoPaths.abs('ergoptia.ios');
const UNIT = ['--places', '--raise'];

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
} else if (command === 'unit' && args.length <= 1 && args.every((name) => UNIT.includes(name))) {
	tool('make-resources.mjs');
	const swift = require('../../coverage/phones/swift.cjs');
	const asked = Object.fromEntries(args.map((name) => [name.slice(2), true]));
	if (process.platform === 'linux')
		swift.measured(asked).catch((error) => {
			console.error(error.message);
			process.exitCode = 1;
		});
	else swift.plain();
} else if (command === 'ipa' && args.length <= 1) tool('make-ipa.mjs', args);
else if (command === 'check-ipa' && args.length === 1) tool('check-ipa.mjs', args);
else if (command === 'simulator') tool('run-simulator.mjs', args);
else
	throw new Error(
		'usage: ios.cjs prepare | unit [--places | --raise] | ipa [variant] | check-ipa <file> | simulator [part]…'
	);
