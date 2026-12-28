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
const { placed } = require('./key-places.cjs');
const { WANTED, start, type } = require('./type-on-systems.cjs');
const { APP, OUT, adb, shell } = Phone;

const SHOTS = path.join(OUT, 'from-bundle');

/** What a store asks a phone to choose its APKs. */
function phone() {
	const property = (name) => shell('getprop', name).trim();
	const density = /(\d+)\s*$/.exec(shell('wm', 'density').trim());
	return {
		supportedAbis: property('ro.product.cpu.abilist').split(','),
		supportedLocales: [property('ro.product.locale') || 'en-US'],
		screenDensity: Number(density[1]),
		sdkVersion: Number(property('ro.build.version.sdk'))
	};
}

/**
 * Installs what a store would send this phone. bundletool chooses the APKs; adb installs
 * them, since bundletool's own way to a phone asks for libraries nothing else needs.
 */
function installFromBundle() {
	if (shell('pm', 'list', 'packages', APP).split(/\s+/).includes(`package:${APP}`))
		adb(['uninstall', APP]);
	const spec = path.join(SHOTS, 'phone.json');
	fs.writeFileSync(spec, JSON.stringify(phone(), null, '\t'));
	const chosen = path.join(SHOTS, 'apks');
	bundletool([
		...['extract-apks', `--apks=${path.join(OUT, TEST_APKS)}`],
		...[`--device-spec=${spec}`, `--output-dir=${chosen}`]
	]);
	const files = fs.readdirSync(chosen).map((file) => path.join(chosen, file));
	if (files.length === 0) throw new Error('bundletool chose no APK for this phone');
	adb(['install-multiple', ...files]);
}

function main() {
	fs.rmSync(SHOTS, { recursive: true, force: true });
	fs.mkdirSync(SHOTS, { recursive: true });
	const logged = Phone.listen();
	const state = start(installFromBundle, SHOTS);
	const pieces = shell('pm', 'path', APP).trim();
	// A key under the buttons of Android would press Home, and only the home screen would tell of it
	fs.writeFileSync(path.join(SHOTS, 'opened.json'), JSON.stringify(state, null, '\t'));
	fs.writeFileSync(path.join(SHOTS, 'opened.png'), adb(['exec-out', 'screencap', '-p']));
	const problems = placed(state, ' just after the installation');
	const text = type(state);
	fs.writeFileSync(path.join(SHOTS, 'typed.png'), adb(['exec-out', 'screencap', '-p']));
	const log = logged();
	fs.writeFileSync(path.join(SHOTS, 'logcat.txt'), log);
	console.log(`Installed from the bundle:\n${pieces}\nThe field holds « ${text} »`);
	const crashes = Phone.crashes(log);
	if (problems.length > 0) throw new Error(problems.join('; '));
	if (crashes.length > 0) throw new Error(crashes.join('\n'));
	if (!text.toLowerCase().includes(WANTED)) throw new Error(`« ${WANTED} » was expected`);
}

if (require.main === module) libraries.runTool(main);
