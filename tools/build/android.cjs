// tools/build/android.cjs

/**
 * ==============================================================================
 * MODULE: Android App Commands
 * DESCRIPTION:
 * Runs a tool of the Android keyboard from its folder in the paths manifest, so
 * that package.json and the workflows name none of its files.
 *
 * USAGE:
 *   node {tools.build}/android.cjs libraries          downloads the locked libraries
 *   node {tools.build}/android.cjs test [--raise]     builds the app and runs its suites
 *   PHONE_FILES_RELEASE=<tag> PHONE_FILES_FOLDER=<folder> node {tools.build}/android.cjs read
 *                                                     reads the files of the languages of a release as
 *                                                     the application that will download them
 *   node {tools.build}/android.cjs bench [options]    measures what the keyboard costs
 *   node {tools.build}/android.cjs pictures           draws the keyboard for the website
 *   node {tools.build}/android.cjs store              draws the pictures of the store page
 *   node {tools.build}/android.cjs check-key          opens the signing key, or says why it cannot sign
 *   node {tools.build}/android.cjs release <folder>   signs the APK into a folder, with its
 *                                                     checksum, the lines its crash reports
 *                                                     need and the App Bundle of Google Play,
 *                                                     and prints its version, size and SHA-256
 *   PHONE_DATA=light node {tools.build}/android.cjs release <folder>
 *                                                     adds the app that carries its languages
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');

const MEGA = 1_000_000;

const tool = (name) => repoPaths.abs('ergoptia.android', 'tools', name);

/** Runs a tool; its exit code, which tells a refused download from a red, is ours. */
function run(name, args) {
	const result = spawnSync(process.execPath, [tool(name), ...args], { stdio: 'inherit' });
	if (result.error) throw result.error;
	if (result.status !== 0) process.exit(result.status ?? 1);
}

/** The published file that gives a crash report of an APK the lines of the sources. */
const mappingAsset = (apk, mapping) => apk.replace(/\.apk$/, `-${mapping}.gz`);

/**
 * Puts an APK in the folder of its release, beside its checksum.
 * @param {string} OUT Where the build wrote.
 * @param {string} folder The folder of the release.
 * @param {string} apk The file of the application.
 * @returns {string} Its size and its SHA-256, as a person reads them.
 */
function gather(OUT, folder, apk) {
	fs.mkdirSync(folder, { recursive: true });
	const bytes = fs.readFileSync(path.join(OUT, apk));
	fs.writeFileSync(path.join(folder, apk), bytes);
	const digest = crypto.createHash('sha256').update(bytes).digest('hex');
	fs.writeFileSync(path.join(folder, `${apk}.sha256`), `${digest}  ${apk}\n`);
	return `${(bytes.length / MEGA).toFixed(1)} MB, SHA-256 ${digest}`;
}

/**
 * Puts beside the complete app what goes with it: its App Bundle, and what reads the crash reports. The light app
 * holds the same classes, so one file reads the reports of both.
 * @param {string} OUT Where the build wrote.
 * @param {string} folder The folder of the release.
 * @param {{APK: string, BUNDLE: string, MAPPING: string}} names The files of the build.
 */
function gatherCompanions(OUT, folder, { APK, BUNDLE, MAPPING }) {
	const mapping = zlib.gzipSync(fs.readFileSync(path.join(OUT, MAPPING)), { level: 9 });
	fs.writeFileSync(path.join(folder, mappingAsset(APK, MAPPING)), mapping);
	fs.copyFileSync(path.join(OUT, BUNDLE), path.join(folder, BUNDLE));
}

/** Signs the APK that PHONE_DATA asks for; the complete one comes with its companions, the light one alone. */
function release(folder) {
	run('build-apk.cjs', []);
	const { MAPPING, VERSION_NAME, apkOf } = require(tool('build-apk.cjs'));
	const { OUT } = require(tool('run-tool.cjs'));
	const { COMPLETE, variant: variantOf } = require(tool('carried-files.cjs'));
	const variant = variantOf();
	const APK = apkOf(variant);
	const said = gather(OUT, folder, APK);
	if (variant === COMPLETE) {
		run('build-bundle.cjs', []);
		const { BUNDLE } = require(tool('build-bundle.cjs'));
		gatherCompanions(OUT, folder, { APK, BUNDLE, MAPPING });
	}
	console.log(`${APK} ${VERSION_NAME}, ${said}`);
}

function main([command, ...args]) {
	if (command === 'libraries' && args.length === 0) run('libraries.cjs', []);
	else if (command === 'test') run('run-tests.cjs', args);
	else if (command === 'read' && args.length === 0) run('run-tests.cjs', ['--published']);
	else if (command === 'bench') run('bench.cjs', args);
	else if (command === 'pictures' && args.length === 0) run('make-pictures.cjs', []);
	else if (command === 'store' && args.length === 0) run('store-pictures.cjs', []);
	else if (command === 'check-key' && args.length === 0) run('signing-key.cjs', []);
	else if (command === 'release' && args.length === 1) release(path.resolve(args[0]));
	else
		throw new Error(
			'usage: android.cjs libraries | test [--raise] | read | bench [options] | pictures | store | check-key | release <folder>'
		);
}

module.exports = Object.freeze({ gather, gatherCompanions, mappingAsset });

if (require.main === module) main(process.argv.slice(2));
