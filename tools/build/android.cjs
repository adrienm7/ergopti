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
 *   node {tools.build}/android.cjs bench [options]    measures what the keyboard costs
 *   node {tools.build}/android.cjs pictures           draws the keyboard for the website
 *   node {tools.build}/android.cjs store              draws the pictures of the store page
 *   node {tools.build}/android.cjs check-key          opens the signing key, or says why it cannot sign
 *   node {tools.build}/android.cjs release <folder>   signs the APK into a folder, with its
 *                                                     checksum, the App Bundle of Google Play
 *                                                     and the words of the computers, and
 *                                                     prints its version, size and SHA-256
 *   PHONE_DATA=offline node {tools.build}/android.cjs release <folder>
 *                                                     adds the app that carries its languages
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const products = require('../lib/product/products.cjs');
const Words = require('../lib/published-words.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const MEGA = 1_000_000;

const tool = (name) => repoPaths.abs('ergoptia.android', 'tools', name);

/** Runs a tool; its exit code, which tells a refused download from a red, is ours. */
function run(name, args) {
	const result = spawnSync(process.execPath, [tool(name), ...args], { stdio: 'inherit' });
	if (result.error) throw result.error;
	if (result.status !== 0) process.exit(result.status ?? 1);
}

/** Signs the APK that PHONE_DATA asks for and puts it in a folder beside its checksum; gives the folder of the build. */
function signed(folder) {
	run('build-apk.cjs', []);
	const { VERSION_NAME, apkOf } = require(tool('build-apk.cjs'));
	const { OUT } = require(tool('run-tool.cjs'));
	const apk = apkOf(require(tool('carried-files.cjs')).variant());
	fs.mkdirSync(folder, { recursive: true });
	const bytes = fs.readFileSync(path.join(OUT, apk));
	fs.writeFileSync(path.join(folder, apk), bytes);
	const digest = crypto.createHash('sha256').update(bytes).digest('hex');
	fs.writeFileSync(path.join(folder, `${apk}.sha256`), `${digest}  ${apk}\n`);
	return {
		OUT,
		said: `${apk} ${VERSION_NAME}, ${(bytes.length / MEGA).toFixed(1)} MB, SHA-256 ${digest}`
	};
}

/** The light app comes with its App Bundle and the words the computers download from the release; the offline one alone. */
function release(folder) {
	const { OUT, said } = signed(folder);
	if (require(tool('carried-files.cjs')).variant() === 'light') {
		run('build-bundle.cjs', []);
		const { BUNDLE } = require(tool('build-bundle.cjs'));
		fs.copyFileSync(path.join(OUT, BUNDLE), path.join(folder, BUNDLE));
		for (const language of Object.keys(Words.LANGUAGES))
			fs.writeFileSync(
				path.join(folder, Words.assetName(products.name('app', 'asset_stem'), language)),
				Words.packedWords(language)
			);
	}
	console.log(said);
}

const [command, ...args] = process.argv.slice(2);
if (command === 'libraries' && args.length === 0) run('libraries.cjs', []);
else if (command === 'test') run('run-tests.cjs', args);
else if (command === 'bench') run('bench.cjs', args);
else if (command === 'pictures' && args.length === 0) run('make-pictures.cjs', []);
else if (command === 'store' && args.length === 0) run('store-pictures.cjs', []);
else if (command === 'check-key' && args.length === 0) run('signing-key.cjs', []);
else if (command === 'release' && args.length === 1) release(path.resolve(args[0]));
else
	throw new Error(
		'usage: android.cjs libraries | test [--raise] | bench [options] | pictures | store | check-key | release <folder>'
	);
