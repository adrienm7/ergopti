// apps/ergoptia/src/android/tools/show-widgets.cjs

/**
 * ==============================================================================
 * MODULE: Android Widgets On A Home Screen
 * DESCRIPTION:
 * Puts every widget of the keyboard on a home screen of a running Android, in its
 * smallest and its largest size, by day and by night, keeps the pictures, touches some
 * of them, and looks at the private one while the phone is locked.
 *
 * FEATURES & RATIONALE:
 * 1. The home screen is ours (tests/device/Shelf.java): the launcher of each Android
 *    puts a widget by gestures of its own, and says nothing of what it then shows.
 * 2. Android itself makes the widget from what the keyboard sends, across two
 *    processes: Robolectric only imitates it. A picture that is too heavy, a layout
 *    refused or a receiver that never answers leaves a widget that says nothing.
 * 3. The typing is made up and always the same (Busy.java), so that pictures compare.
 *
 * USAGE:  node {ergoptia.android}/tools/show-widgets.cjs   (after build-probe.cjs)
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const Phone = require('./phone.cjs');
const { widgets } = require('./make-widgets.cjs');
const { SETTLE_MS, ask } = require('./type-on-systems.cjs');

const { APP, OUT, adb, shell, sleep, told, until } = Phone;
const SHOTS = path.join(OUT, 'widgets');
/** The night has a command since Android 10. */
const NIGHT_SINCE = 29; // system-api: the version that brought « cmd uimode »
/** What a launcher gives a number of cells on this phone, in dp: the pitch of its cells, less the room between two. */
const PITCH_DP = 88; // system-api: the grid of the launcher of the emulated phone
const BETWEEN_DP = 14; // system-api: the grid of the launcher of the emulated phone
/** The word the private note holds, and the code that locks the phone. */
const SECRET = 'bread';
const NOTE = Object.freeze(['note', '4x2']);
const CODE = '1234'; // system-api: any code « locksettings » accepts
const SETTINGS_PAGE = 'keyboard.Reglages';

const cells = (size) => size.split('x').map(Number);
const area = (size) => cells(size).reduce((wide, high) => wide * high);
const dp = (count) => PITCH_DP * count - BETWEEN_DP;
const wanted = (id, size) => [id, ...cells(size).map(dp)].join(':');
const middle = ([left, top, right, bottom]) => ({
	x: Math.round((left + right) / 2),
	y: Math.round((top + bottom) / 2)
});

/** Every widget once, in its smallest or its largest size; those of one height together, which leaves no hole. */
function sheet(pick) {
	return widgets()
		.map(({ id, sizes }) => ({
			id,
			size: sizes.reduce((best, size) => (pick(area(size), area(best)) ? size : best))
		}))
		.sort((a, b) => cells(a.size)[1] - cells(b.size)[1] || cells(a.size)[0] - cells(b.size)[0])
		.map(({ id, size }) => wanted(id, size));
}
const SHEETS = Object.freeze({
	small: (size, best) => size < best,
	large: (size, best) => size > best
});

/** Shows as many of these as there is room for, and waits until each says something; `mute` names those that never do. */
function show(list) {
	const count = Number(ask('SHELF', `show=${list.join(',')}`));
	if (!(count > 0)) throw new Error(`no room for ${list[0]}`);
	let state = [];
	const ready = () => {
		state = JSON.parse(ask('SHELF', 'state') ?? '[]');
		return state.length === count && state.every(({ drawn, says }) => drawn && says !== '');
	};
	try {
		until('The widgets', ready);
		sleep(SETTLE_MS);
	} catch {
		// Which ones, the caller says
	}
	return {
		state,
		mute: state.filter(({ drawn, says }) => !drawn || says === '').map(({ name }) => name)
	};
}

/** What one widget alone holds. */
function showOne(id, size) {
	openShelf();
	const { state, mute } = show([wanted(id, size)]);
	hear(mute);
	return state[0];
}

function hear(mute) {
	if (mute.length > 0) throw new Error(`${mute.join(', ')} shows nothing`);
}

const keep = (name) =>
	fs.writeFileSync(path.join(SHOTS, `${name}.png`), adb(['exec-out', 'screencap', '-p']));

/** Opens the home screen, once more after the night came: Android then makes the page anew. */
function openShelf() {
	Phone.openPage('Shelf');
	until('The shelf', () => ask('SHELF', 'state'));
	sleep(SETTLE_MS);
}

/** One picture for each screen the sheet fills. */
function photograph(name, list) {
	openShelf();
	const silent = [];
	const said = {};
	for (let done = 0, page = 1; done < list.length; page++) {
		const { state, mute } = show(list.slice(done));
		keep(`${name}-${page}`);
		silent.push(...mute);
		for (const { name: widget, says } of state) said[widget] = says;
		done += state.length;
	}
	fs.writeFileSync(path.join(SHOTS, `${name}.json`), JSON.stringify(said, null, '\t'));
	hear(silent);
}

/** Touches one place of a widget: a page of the keyboard must open. */
function touch(id, size, pick) {
	Phone.tap(middle(pick(showOne(id, size))));
	until('The settings', () =>
		told('dumpsys', 'activity', 'activities')
			.split('\n')
			.some((line) => /ResumedActivity/.test(line) && line.includes(SETTINGS_PAGE))
	);
}

/** The private note says its word, and no longer once the phone is locked. */
function lock(name) {
	if (!showOne(...NOTE).says.includes(SECRET)) throw new Error('the note is not there');
	shell('locksettings', 'set-pin', CODE);
	try {
		shell('input', 'keyevent', 'KEYCODE_POWER');
		sleep(SETTLE_MS);
		shell('input', 'keyevent', 'KEYCODE_WAKEUP');
		const { says } = showOne(...NOTE);
		keep(name);
		if (says.includes(SECRET)) throw new Error('the locked phone shows the note');
	} finally {
		// The next test finds the phone open
		shell('locksettings', 'clear', '--old', CODE);
		shell('wm', 'dismiss-keyguard');
	}
}

function main() {
	fs.rmSync(SHOTS, { recursive: true, force: true });
	fs.mkdirSync(SHOTS, { recursive: true });
	const logged = Phone.listen();
	const api = Phone.api();
	Phone.install('test.apk');
	Phone.install('probe.apk');
	console.log(shell('am', 'instrument', `${APP}.probe/probe.Probe`).trim());
	shell('appwidget', 'grantbind', '--package', `${APP}.probe`, '--user', '0');
	until('The probe', () => ask('KEYBOARD', `busy:${SECRET}`));
	const rows = [];
	const row = (name, act) => {
		let problem = '';
		try {
			act(name);
		} catch (error) {
			problem = error.message;
			keep(`${name}-red`);
		}
		rows.push({ name, problem });
	};
	for (const theme of api >= NIGHT_SINCE ? ['light', 'dark'] : ['light']) {
		if (api >= NIGHT_SINCE) shell('cmd', 'uimode', 'night', theme === 'dark' ? 'yes' : 'no');
		for (const [size, pick] of Object.entries(SHEETS))
			row(`${api}-${theme}-${size}`, (name) => photograph(name, sheet(pick)));
	}
	if (api >= NIGHT_SINCE) shell('cmd', 'uimode', 'night', 'no');
	row(`${api}-touched`, () => touch('goal', '2x2', ({ place }) => place));
	row(`${api}-button`, () => touch('mine', '4x4', ({ touched }) => touched.at(-1)));
	row(`${api}-locked`, lock);
	for (const { name, problem } of rows)
		console.log(`${problem === '' ? 'ok ' : 'RED'}  ${name}  ${problem}`);
	const log = logged();
	fs.writeFileSync(path.join(SHOTS, 'logcat.txt'), log);
	const crashes = Phone.crashes(log);
	if (crashes.length > 0) console.log(`RED  ${crashes.length} crash(es): ${crashes.join('\n')}`);
	if (crashes.length > 0 || rows.some(({ problem }) => problem !== '')) process.exitCode = 1;
}

if (require.main === module) main();
