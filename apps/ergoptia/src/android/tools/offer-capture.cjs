// apps/ergoptia/src/android/tools/offer-capture.cjs

/**
 * ==============================================================================
 * MODULE: Android Capture Offered
 * DESCRIPTION:
 * Takes a real capture of a running Android and looks for it in the bar of the keyboard: at once, after the keyboard was
 * closed for longer than a minute, after its process ended, small once a letter is typed, and gone once refused.
 *
 * ROOT CAUSE ENCODED:
 * On a tablet, on 2026-12-31, a capture was offered once: closing the keyboard, or waiting a minute, lost it.
 *
 * USAGE:  node {ergoptia.android}/tools/offer-capture.cjs   (after build-apk.cjs --test-key)
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('#paths');
const {
	APP,
	OUT,
	adb,
	api,
	choose,
	crashes,
	install,
	listen,
	shell,
	sleep,
	tap,
	until
} = require('./phone.cjs');
const { FIELDS, fieldOf, views } = require('./type-in-fields.cjs');

const KEPT = path.join(OUT, 'offered');
const FOLDER = '/sdcard/Pictures/Screenshots';
/** What the bar says of a capture, whether the field takes a picture or not. */
const OFFERED = /(?:Insérer|Copier) la capture$/;
const shared = (...file) =>
	JSON.parse(
		fs.readFileSync(repoPaths.abs('packages', 'features', 'touch-keyboard', ...file), 'utf8')
	);
const REFUSE = shared('catalog', 'common', 'texts.json').clips.refuse;
/** How long the keyboard stays closed, and what each step waits for. */
const STEPS = shared('tests', 'android', 'unit', 'capture_offered.json');
/** The permission that reads pictures has this name since Android 13. */
const IMAGES_SINCE = 33; // system-api: Build.VERSION_CODES.TIRAMISU, the first with READ_MEDIA_IMAGES

const said = (name) =>
	views().list.find((view) => view.package === APP && name.test(view['content-desc'] ?? ''));

/** Takes a capture and tells the store of pictures, as the buttons of a phone do. */
function capture() {
	const file = `${FOLDER}/Screenshot_test.png`;
	shell('mkdir', '-p', FOLDER);
	shell('screencap', '-p', file);
	shell(
		...['am', 'broadcast', '-a', 'android.intent.action.MEDIA_SCANNER_SCAN_FILE'],
		...['-d', `file://${file}`]
	);
}

function openField() {
	shell('am', 'start', '-W', ...FIELDS.find(({ name }) => name === 'new-contact').start);
	tap(until('A field', () => fieldOf(views())));
}

function close() {
	shell('input', 'keyevent', 'KEYCODE_HOME');
	until(STEPS.hidden, () => !said(/^Espace$/));
}

/** Another scenario may have written in this field, which its application keeps: a new one is empty. */
function empty() {
	openField();
	shell('am', 'force-stop', fieldOf(views()).package);
}

function follow() {
	const offered = (when) => until(when, () => said(OFFERED));
	empty();
	capture();
	openField();
	offered(STEPS.taken);
	close();
	sleep(STEPS.closedMs);
	openField();
	offered(STEPS.closed);
	close();
	shell('am', 'force-stop', APP);
	choose();
	openField();
	const whole = offered(STEPS.stopped);
	tap(until('A letter', () => said(/^e(?: majuscule)?$/i)));
	const small = until(STEPS.small, () => {
		const now = said(OFFERED);
		return now && now.x > whole.x ? now : null;
	});
	console.log(`offered at ${whole.x}, small at ${small.x}`);
	tap(until(STEPS.erase, () => said(/^Effacer/)));
	tap(until('The cross', () => said(new RegExp(`^${REFUSE}$`))));
	until(STEPS.refused, () => !said(OFFERED));
	close();
	openField();
	until('The keys', () => said(/^Espace$/));
	if (said(OFFERED)) throw new Error(STEPS.back);
}

function main() {
	fs.rmSync(KEPT, { recursive: true, force: true });
	fs.mkdirSync(KEPT, { recursive: true });
	const logged = listen();
	install('test.apk');
	choose();
	const images = api() >= IMAGES_SINCE ? 'READ_MEDIA_IMAGES' : 'READ_EXTERNAL_STORAGE';
	shell('pm', 'grant', APP, `android.permission.${images}`);
	try {
		follow();
		const [crash] = crashes(logged());
		if (crash) throw new Error(crash);
	} finally {
		fs.writeFileSync(path.join(KEPT, 'last.png'), adb(['exec-out', 'screencap', '-p']));
		fs.writeFileSync(path.join(KEPT, 'last.xml'), views().xml);
		fs.writeFileSync(path.join(KEPT, 'logcat.txt'), logged());
	}
	console.log(STEPS.done);
}

if (require.main === module) main();
