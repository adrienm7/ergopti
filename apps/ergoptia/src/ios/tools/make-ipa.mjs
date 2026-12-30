/**
 * ==============================================================================
 * MODULE: iOS Package To Sign Oneself
 * DESCRIPTION:
 * Builds the app for a real device and packs it in an .ipa that belongs to no
 * account: whoever installs it signs it with theirs. Needs a Mac with Xcode, and
 * the resources and the project of make-resources.mjs and make-project.mjs.
 *
 * FEATURES & RATIONALE:
 * 1. Xcode refuses to sign an app that shares a folder without an account, so it
 *    signs nothing. The rights are then written in a signature without identity:
 *    the tools that sign for a free account read there what to ask Apple for.
 * 2. An archive, not a plain build: only an archive leaves the symbols out.
 * 3. One build makes both applications: the offline one is the light one with the
 *    files of its languages in its keyboard, so they never differ otherwise.
 * 4. Neither is made of the files of the tests, whose key was thrown away: such an
 *    application would refuse every published file.
 *
 * USAGE:
 *   node make-ipa.mjs           builds the app and packs the light one
 *   node make-ipa.mjs offline   packs the offline one of that build, for the languages
 *                               that PHONE_LANGUAGES names, all of them without it
 * ==============================================================================
 */

import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import repoPaths from '#paths';
import { APP_ASSET, APP_BUILD, APP_VERSION } from './app-names.mjs';
import carriedFiles from '../../android/tools/carried-files.cjs';
import { faultsOf } from './check-ipa.mjs';
import { PACKAGED, carry, carryNothing, trialKey } from './language-files.mjs';

const OUT = path.join(repoPaths.abs('ergoptia.ios'), 'out');
const FOLDER = path.join(OUT, 'ipa');
const ARCHIVE = path.join(OUT, 'device', 'App.xcarchive');
const PAYLOAD = path.join(OUT, 'device', 'Payload');
/** A build that takes longer hangs: it must leave its log, not a canceled job. */
const LONGEST_BUILD = 20 * 60_000;

const run = (program, args, options) =>
	execFileSync(program, args, { stdio: 'inherit', ...options });

/** Removes every file of a variant that an earlier run left. */
function forget(name) {
	fs.mkdirSync(FOLDER, { recursive: true });
	for (const old of fs.readdirSync(FOLDER).filter((file) => file.includes(name)))
		fs.rmSync(path.join(FOLDER, old));
}

/** Builds the app, and writes beside it the version it was built with. */
function build() {
	fs.rmSync(path.dirname(ARCHIVE), { recursive: true, force: true });
	fs.mkdirSync(path.dirname(ARCHIVE), { recursive: true });
	run(
		'xcodebuild',
		[
			...['archive', '-quiet', '-project', path.join(OUT, 'Keyboard.xcodeproj')],
			...['-scheme', 'App', '-configuration', 'Release'],
			...['-destination', 'generic/platform=iOS'],
			...['-archivePath', ARCHIVE, '-derivedDataPath', path.join(OUT, 'build')],
			'-skipPackagePluginValidation',
			'CODE_SIGNING_ALLOWED=NO',
			// As text, for the check to read on any system.
			'INFOPLIST_OUTPUT_FORMAT=xml'
		],
		{ timeout: LONGEST_BUILD }
	);
}

const [variant = carriedFiles.VARIANTS[0], ...rest] = process.argv.slice(2);
if (!carriedFiles.VARIANTS.includes(variant) || rest.length > 0)
	throw new Error(`usage: make-ipa.mjs [${carriedFiles.VARIANTS.join(' | ')}]`);
if (trialKey()) throw new Error('the resources are those of the tests: run « ios.cjs prepare »');
const name = `${APP_ASSET}-ios${carriedFiles.ENDINGS[variant]}.ipa`;
forget(name);
const isOffline = variant === carriedFiles.OFFLINE;
if (isOffline) {
	if (!fs.existsSync(ARCHIVE)) throw new Error('build the light application first');
	await carry();
} else {
	carryNothing();
	build();
}

fs.rmSync(PAYLOAD, { recursive: true, force: true });
const app = path.join(PAYLOAD, 'App.app');
run('ditto', [path.join(ARCHIVE, 'Products', 'Applications', 'App.app'), app]);
if (isOffline)
	run('ditto', [PACKAGED, path.join(app, 'PlugIns', 'Keyboard.appex', carriedFiles.FOLDER)]);
// The keyboard first: the signature of the app covers it.
for (const [bundle, program] of [
	[path.join(app, 'PlugIns', 'Keyboard.appex'), 'Keyboard'],
	[app, 'App']
]) {
	const rights = path.join(OUT, 'Info', `${program}.entitlements`);
	run('codesign', ['--force', '--sign', '-', '--entitlements', rights, bundle]);
}
run('codesign', ['--verify', '--deep', '--strict', app]);

const file = path.join(FOLDER, name);
run('zip', ['-qryX', file, path.basename(PAYLOAD)], { cwd: path.dirname(PAYLOAD) });
const faults = await faultsOf(file, OUT);
if (faults.length > 0) {
	// Kept to be read without a Mac, under a name nobody takes for the right one.
	const refused = path.join(FOLDER, `REFUSED-${path.basename(file)}`);
	fs.renameSync(file, refused);
	fs.writeFileSync(`${refused}.txt`, `${faults.join('\n')}\n`);
	throw new Error(`the package is not right:\n${faults.join('\n')}`);
}

const bytes = fs.readFileSync(file);
const digest = createHash('sha256').update(bytes).digest('hex');
fs.writeFileSync(`${file}.sha256`, `${digest}  ${path.basename(file)}\n`);
console.log(
	`${path.basename(file)}: ${APP_VERSION} (${APP_BUILD}), ${bytes.length} bytes, SHA-256 ${digest}`
);
