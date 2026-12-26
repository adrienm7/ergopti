// apps/ergoptia/src/android/tools/type-in-fields.cjs

/**
 * ==============================================================================
 * MODULE: Android Keyboard In Real Fields
 * DESCRIPTION:
 * Installs the test build on a running Android, turns the keyboard on, opens a
 * field in several applications and presses the keys where a screen reader finds
 * them. The text is then read back from the field itself.
 *
 * FEATURES & RATIONALE:
 * 1. Nothing is simulated: Android starts the service, draws it and gives it its
 *    connection to the field, which Robolectric only imitates.
 * 2. The keys are found by the names a screen reader says, so the test needs no
 *    coordinates and proves those names on the way.
 * 3. Every field leaves a picture and its tree in out/e2e, whatever its result.
 *
 * USAGE:  node {ergoptia.android}/tools/type-in-fields.cjs   (after build-apk.cjs --test-key)
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('#paths');
const { manifest } = require('#products');

const OUT = repoPaths.abs('ergoptia.android', 'out');
const SHOTS = path.join(OUT, 'e2e');
const APP = `${manifest.reverse_dns.current}.clavier`;
const SERVICE = `${APP}/keyboard.Clavier`;
/** What is pressed: a hotstring that ★ ends, one that a space ends. The field must then hold WANTED. */
const PRESSED = ['b', 'j', 'r', '★', ' ', 'e', 't', 'a', 'i', 't', ' '];
const WANTED = 'bonjour était';
const WAIT_MS = 1000;
const TRIES = 20;

const FIELDS = [
	{ name: 'settings-of-the-keyboard', start: ['-n', `${APP}/keyboard.Reglages`] },
	{
		name: 'new-contact',
		start: ['-a', 'android.intent.action.INSERT', '-t', 'vnd.android.cursor.dir/contact']
	},
	{ name: 'message', start: ['-a', 'android.intent.action.SENDTO', '-d', 'sms:5550100'] },
	{ name: 'search-of-the-settings', start: ['-a', 'android.settings.APP_SEARCH_SETTINGS'] }
];

/** Runs adb; its output, or an error that says what it said. */
function adb(args, options = {}) {
	const result = spawnSync('adb', args, { maxBuffer: 64 << 20, ...options });
	if (result.error) throw result.error;
	if (result.status !== 0)
		throw new Error(`adb ${args.join(' ')} failed: ${result.stderr}${result.stdout}`);
	return result.stdout;
}
const shell = (...args) => adb(['shell', ...args]).toString();
const sleep = (ms) => Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms);

/** Asks again until there is an answer. */
function until(what, ask) {
	for (let i = 0; i < TRIES; i++) {
		const answer = ask();
		if (answer) return answer;
		sleep(WAIT_MS);
	}
	throw new Error(`${what} never came`);
}

/** Every view on the screen, those of the keyboard included. */
function views() {
	const file = '/sdcard/views.xml';
	shell('uiautomator', 'dump', '--windows', file);
	const xml = shell('cat', file);
	const list = [...xml.matchAll(/<node ([^>]*?)\/?>/g)].map(([, text]) => {
		const attributes = Object.fromEntries(
			[...text.matchAll(/([\w-]+)="([^"]*)"/g)].map(([, key, value]) => [
				key,
				value
					.replace(/&quot;/g, '"')
					.replace(/&#(\d+);/g, (_, code) => String.fromCodePoint(Number(code)))
					.replace(/&lt;/g, '<')
					.replace(/&gt;/g, '>')
					.replace(/&amp;/g, '&')
			])
		);
		const [left, top, right, bottom] = (attributes.bounds.match(/-?\d+/g) || []).map(Number);
		return { ...attributes, x: Math.round((left + right) / 2), y: Math.round((top + bottom) / 2) };
	});
	return { xml, list };
}

const tap = ({ x, y }) => shell('input', 'tap', String(x), String(y));
const fieldOf = ({ list }) =>
	list.find((view) => view.class === 'android.widget.EditText' && view.package !== APP) ||
	list.find((view) => view.class === 'android.widget.EditText');

/** Where each key to press stands, by its name; a capital at the start of a sentence says so. */
function keysOf({ list }) {
	const named = (names) =>
		list.find((view) => view.package === APP && names.includes(view['content-desc']));
	const places = new Map();
	for (const sign of new Set(PRESSED)) {
		const names = { ' ': ['Espace'], '★': ['Touche magique ★'] }[sign] || [
			sign,
			`${sign.toUpperCase()} majuscule`
		];
		const view = named(names);
		if (!view) return null;
		places.set(sign, view);
	}
	return places;
}

/** Keeps the picture and the tree of the screen. */
function keep(name) {
	fs.writeFileSync(path.join(SHOTS, `${name}.png`), adb(['exec-out', 'screencap', '-p']));
	try {
		fs.writeFileSync(path.join(SHOTS, `${name}.xml`), views().xml);
	} catch (error) {
		fs.writeFileSync(path.join(SHOTS, `${name}.txt`), String(error));
	}
}

/** Types in one field and reads it. */
function tryField({ name, start }) {
	const began = Date.now();
	try {
		// The Home key acts when it likes, which covered the first field once it was open: this waits.
		shell(
			'am',
			'start',
			'-W',
			'-a',
			'android.intent.action.MAIN',
			'-c',
			'android.intent.category.HOME'
		);
		shell('am', 'start', '-W', ...start);
		tap(until('A field', () => fieldOf(views())));
		const keys = until('The keys', () => keysOf(views()));
		for (const sign of PRESSED) tap(keys.get(sign));
		sleep(WAIT_MS);
		const { text } = fieldOf(views());
		if (!text.toLowerCase().includes(WANTED)) throw new Error(`the field holds « ${text} »`);
		return { name, ok: true, seconds: (Date.now() - began) / 1000 };
	} catch (error) {
		return { name, ok: false, seconds: (Date.now() - began) / 1000, why: error.message };
	} finally {
		keep(name);
	}
}

function main() {
	fs.rmSync(SHOTS, { recursive: true, force: true });
	fs.mkdirSync(SHOTS, { recursive: true });
	adb(['logcat', '-c']);
	adb(['install', '-r', path.join(OUT, 'test.apk')]);
	// Android lists a new keyboard a moment after it has installed it
	until(`The keyboard ${SERVICE}`, () =>
		shell('ime', 'list', '-a', '-s').split(/\s+/).includes(SERVICE)
	);
	shell('ime', 'enable', SERVICE);
	shell('ime', 'set', SERVICE);
	const results = FIELDS.map(tryField);
	const log = adb(['logcat', '-d']).toString();
	fs.writeFileSync(path.join(SHOTS, 'logcat.txt'), log);
	for (const { name, ok, seconds, why } of results)
		console.log(`${ok ? 'ok' : 'RED'}  ${name}  ${seconds.toFixed(0)} s${why ? `  ${why}` : ''}`);
	const crash = log.split('\n').filter((line) => line.includes('FATAL EXCEPTION'));
	if (crash.length > 0) console.log(`${crash.length} crash(es), see logcat.txt`);
	if (crash.length > 0 || results.some(({ ok }) => !ok)) process.exitCode = 1;
}

main();
