// apps/ergoptia/src/android/tools/type-from-bundle.cjs

/**
 * ==============================================================================
 * MODULE: Android Keyboard From Its App Bundle
 * DESCRIPTION:
 * On a running Android, takes the keyboard away, installs it again from the APKs
 * bundletool makes of the App Bundle, as Google Play does, and types a sentence.
 *
 * USAGE:  node {ergoptia.android}/tools/type-from-bundle.cjs   (after build-probe.cjs)
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const Phone = require('./phone.cjs');
const { TEST_APKS, bundletool } = require('./build-bundle.cjs');
const libraries = require('./libraries.cjs');
const { WANTED, start, type } = require('./type-on-systems.cjs');
const { APP, OUT, adb, shell } = Phone;

const SHOTS = path.join(OUT, 'from-bundle');

/** Installs what a store would send this phone. */
function installFromBundle() {
	if (shell('pm', 'list', 'packages', APP).split(/\s+/).includes(`package:${APP}`))
		adb(['uninstall', APP]);
	const program = (process.env.PATH || '')
		.split(path.delimiter)
		.map((folder) => path.join(folder, 'adb'))
		.find((file) => fs.existsSync(file));
	bundletool(['install-apks', `--apks=${path.join(OUT, TEST_APKS)}`, `--adb=${program}`]);
}

function main() {
	fs.rmSync(SHOTS, { recursive: true, force: true });
	fs.mkdirSync(SHOTS, { recursive: true });
	adb(['logcat', '-c']);
	const state = start(installFromBundle);
	const pieces = shell('pm', 'path', APP).trim();
	const text = type(state);
	fs.writeFileSync(path.join(SHOTS, 'typed.png'), adb(['exec-out', 'screencap', '-p']));
	const log = adb(['logcat', '-d']).toString();
	fs.writeFileSync(path.join(SHOTS, 'logcat.txt'), log);
	console.log(`Installed from the bundle:\n${pieces}\nThe field holds « ${text} »`);
	const crashes = Phone.crashes(log);
	if (crashes.length > 0) throw new Error(crashes.join('\n'));
	if (!text.toLowerCase().includes(WANTED)) throw new Error(`« ${WANTED} » was expected`);
}

if (require.main === module) libraries.runTool(main);
