// tools/build/mobile/android.cjs

/**
 * ==============================================================================
 * MODULE: Android App Commands
 * DESCRIPTION:
 * Runs a tool of the Android keyboard from its folder in the paths manifest, so
 * that package.json and the workflows name none of its files.
 *
 * USAGE:
 *   node {tools.build}/mobile/android.cjs libraries          downloads the locked libraries
 *   node {tools.build}/mobile/android.cjs test [--raise]     builds the app and runs its suites
 *   node {tools.build}/mobile/android.cjs bench [options]    measures what the keyboard costs
 *   node {tools.build}/mobile/android.cjs pictures           draws the keyboard for the website
 *   node {tools.build}/mobile/android.cjs store              draws the pictures of the store page
 *   node {tools.build}/mobile/android.cjs release <folder>   signs the APK into a folder, with its
 *                                                     checksum, and the App Bundle of Google
 *                                                     Play, and prints its version
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../../lib/repo-paths.cjs');

const tool = (name) => repoPaths.abs('ergoptia.android', 'tools', name);

/** Runs a tool; its exit code, which tells a refused download from a red, is ours. */
function run(name, args) {
	const result = spawnSync(process.execPath, [tool(name), ...args], { stdio: 'inherit' });
	if (result.error) throw result.error;
	if (result.status !== 0) process.exit(result.status ?? 1);
}

/** Signs the APK and puts it in a folder of its own beside its checksum, the languages it downloads and its App Bundle. */
function release(folder) {
	run('build-apk.cjs', []);
	run('build-bundle.cjs', []);
	const { APK, VERSION_NAME } = require(tool('build-apk.cjs'));
	const { OUT } = require(tool('run-tool.cjs'));
	fs.mkdirSync(folder, { recursive: true });
	const signed = fs.readFileSync(path.join(OUT, APK));
	fs.writeFileSync(path.join(folder, APK), signed);
	const digest = crypto.createHash('sha256').update(signed).digest('hex');
	fs.writeFileSync(path.join(folder, `${APK}.sha256`), `${digest}  ${APK}\n`);
	const languages = path.join(OUT, 'languages');
	for (const file of fs.readdirSync(languages))
		fs.copyFileSync(path.join(languages, file), path.join(folder, file));
	const { BUNDLE } = require(tool('build-bundle.cjs'));
	fs.copyFileSync(path.join(OUT, BUNDLE), path.join(folder, BUNDLE));
	console.log(`${APK} ${VERSION_NAME}`);
}

const [command, ...args] = process.argv.slice(2);
if (command === 'libraries' && args.length === 0) run('libraries.cjs', []);
else if (command === 'test') run('run-tests.cjs', args);
else if (command === 'bench') run('bench.cjs', args);
else if (command === 'pictures' && args.length === 0) run('make-pictures.cjs', []);
else if (command === 'store' && args.length === 0) run('store-pictures.cjs', []);
else if (command === 'release' && args.length === 1) release(path.resolve(args[0]));
else
	throw new Error(
		'usage: android.cjs libraries | test [--raise] | bench [options] | pictures | store | release <folder>'
	);
