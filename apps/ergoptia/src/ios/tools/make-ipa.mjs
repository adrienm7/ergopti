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
 *
 * USAGE: node make-ipa.mjs [variant]   offline by default: every word is inside
 * ==============================================================================
 */

import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import repoPaths from '#paths';
import { APP_ASSET, APP_BUILD, APP_VERSION, EXTENSIONS } from './app-names.mjs';
import { CARRIED, faultsOf } from './check-ipa.mjs';

const OUT = path.join(repoPaths.abs('ergoptia.ios'), 'out');
const FOLDER = path.join(OUT, 'ipa');
const ARCHIVE = path.join(OUT, 'device', 'App.xcarchive');
const PAYLOAD = path.join(OUT, 'device', 'Payload');
/** What a package may carry; its name says which. */
const VARIANTS = ['offline'];
/** A build that takes longer hangs: it must leave its log, not a canceled job. */
const LONGEST_BUILD = 20 * 60_000;

const run = (program, args, options) =>
	execFileSync(program, args, { stdio: 'inherit', ...options });

const [variant = VARIANTS[0]] = process.argv.slice(2);
if (!VARIANTS.includes(variant)) throw new Error(`${variant}: not one of ${VARIANTS.join(', ')}`);
for (const folder of [FOLDER, path.dirname(ARCHIVE)]) {
	fs.rmSync(folder, { recursive: true, force: true });
	fs.mkdirSync(folder, { recursive: true });
}
run(
	'xcodebuild',
	[
		...['archive', '-quiet', '-project', path.join(OUT, 'Keyboard.xcodeproj'), '-scheme', 'App'],
		...['-configuration', 'Release', '-destination', 'generic/platform=iOS'],
		...['-archivePath', ARCHIVE, '-derivedDataPath', path.join(OUT, 'build')],
		'-skipPackagePluginValidation',
		'CODE_SIGNING_ALLOWED=NO',
		// As text, for the check to read on any system.
		'INFOPLIST_OUTPUT_FORMAT=xml'
	],
	{ timeout: LONGEST_BUILD }
);

const app = path.join(PAYLOAD, 'App.app');
run('ditto', [path.join(ARCHIVE, 'Products', 'Applications', 'App.app'), app]);
// The extensions first: the signature of the app covers it.
for (const [bundle, name] of [
	...EXTENSIONS.map(({ name }) => [path.join(app, 'PlugIns', `${name}.appex`), name]),
	[app, 'App']
]) {
	const rights = path.join(OUT, 'Info', `${name}.entitlements`);
	run('codesign', ['--force', '--sign', '-', '--entitlements', rights, bundle]);
}
run('codesign', ['--verify', '--deep', '--strict', app]);

const file = path.join(FOLDER, `${APP_ASSET}-ios-${variant}.ipa`);
run('zip', ['-qryX', file, path.basename(PAYLOAD)], { cwd: path.dirname(PAYLOAD) });
const faults = await faultsOf(file, CARRIED);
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
