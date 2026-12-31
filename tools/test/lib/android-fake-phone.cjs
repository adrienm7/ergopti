// tools/test/lib/android-fake-phone.cjs

/**
 * ==============================================================================
 * MODULE: Android Fake Phone
 * DESCRIPTION:
 * Runs the visits of the comparison of keyboards on a phone made of answers, and
 * prints what they counted and how the screen was at each leaving for the Home screen.
 *
 * FEATURES & RATIONALE:
 * 1. Android forgets a turn asked from the Home screen, where each keyboard leaves
 *    the phone upright: the second one was then tried upright, under the name « on
 *    its side ». This phone starts there and forgets the same way.
 *    Android 14 also forgot, once on the Home screen, the turn of the page before it:
 *    the page came back upright each time. So does this phone.
 * 2. It can believe a keyboard shown that nobody sees, as Android 14 did when a page
 *    turned as it came: no touch brings it then, until the page is left.
 * 3. It runs in a process of its own: it takes the place of adb and of every wait.
 *
 * USAGE:  node {tools.test}/lib/android-fake-phone.cjs <compare-keyboards.cjs> turns|stays|loses
 * ==============================================================================
 */

'use strict';

const { mock } = require('node:test');
const programs = require('node:child_process');

const [, , comparison, how] = process.argv;
const API = 36;
/** The size, then the format, each of four bytes, as the points after them. */
const HEADER = 12;
const POINT = 4;
const [SHORT, LONG] = [20, 40];

const phone = { page: false, side: false, lost: false, hasLost: false };
/** Whether the screen was on its side, at each leaving. */
const left = [];

/** A picture with a color of its own at each point, as one with keys. */
function picture() {
	const [width, height] = phone.page && phone.side ? [LONG, SHORT] : [SHORT, LONG];
	const raw = Buffer.alloc(HEADER + width * height * POINT);
	raw.writeUInt32LE(width, 0);
	raw.writeUInt32LE(height, 4);
	for (let at = 0; at < width * height; at++) raw.writeUInt32LE(at, HEADER + at * POINT);
	return raw;
}

/** What each command of the phone does, and says. */
const answers = {
	am() {
		phone.page = true;
	},
	getprop: () => String(API),
	wm(words) {
		if (!phone.page || how === 'stays') return;
		const wasSide = phone.side;
		phone.side = words.at(-1) === '1';
		if (how === 'loses' && wasSide && !phone.side && !phone.hasLost)
			phone.lost = phone.hasLost = true;
	},
	input(words) {
		if (!words.includes('KEYCODE_HOME')) return;
		if (phone.page) left.push(phone.side);
		Object.assign(phone, { page: false, side: false, lost: false });
	},
	dumpsys: () =>
		phone.page && !phone.lost
			? '  Window #1 Window{a u0 InputMethod}:\n    isOnScreen=true isVisible=true\n'
			: ''
};

mock.method(Atomics, 'wait', () => 'timed-out');
mock.method(programs, 'spawnSync', (_program, [kind, ...words]) => ({
	status: 0,
	stdout: kind === 'shell' ? Buffer.from(answers[words[0]](words) ?? '') : picture(),
	stderr: ''
}));

const { VISITS, count } = require(comparison);
console.log(JSON.stringify({ ...count(VISITS, API, () => false), left }));
