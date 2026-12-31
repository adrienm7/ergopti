// apps/ergoptia/src/android/tools/try-panes.cjs

/**
 * ==============================================================================
 * MODULE: Android Keyboard Under One Pane
 * DESCRIPTION:
 * The measures behind the mode « under the field »: on a running Android with a
 * wide screen, a keyboard as wide as half of it tells its height in three ways to
 * an application in two panes, then to two applications side by side.
 *
 * FEATURES & RATIONALE:
 * 1. It judges nothing: it writes a table, out/panes/results.json and one picture
 *    a row, for the research page under_the_field.md.
 * 2. The keyboard and the application are those of the probe, so that nothing of
 *    ours hides what Android does.
 * 3. The phone is given the screen of a tablet, and its own back at the end.
 *
 * USAGE:  node {ergoptia.android}/tools/try-panes.cjs   (after build-probe.cjs)
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const Phone = require('./phone.cjs');
const { SETTLE_MS, ask } = require('./type-on-systems.cjs');
const { APP, OUT, adb, openPage, shell, sleep, tap, until } = Phone;

const FOLDER = path.join(OUT, 'panes');
const SERVICE = `${APP}.probe/probe.Under`;
/** A tablet of eleven inches on its side: 1280 x 800 dp. */
const SCREEN = { size: '2560x1600', density: '320' };
const WAYS = ['declared', 'floating', 'mixed'];
const KINDS = ['view', 'web'];
const GIVES_WAY = ['resize', 'pan', 'nothing'];
/** Android parts the screen for « beside » since its version 12L. */
const PARTS_SINCE = 32; // system-api: the number of Android 12L

const state = (action) => JSON.parse(ask(action, 'state'));

/** How much of the field lies under the keys, in percent of its height. */
function hidden([, top, , bottom], keys) {
	const under = Math.min(bottom, keys[3]) - Math.max(top, keys[1]);
	return Math.round((100 * Math.max(0, under)) / Math.max(1, bottom - top));
}

/** Opens the keyboard on the field, under the half of the screen at this side, and tells what became of both. */
function measure(name, side, way) {
	ask('UNDER', `${way}:${side}`);
	ask('PANES', 'show');
	until(`The keyboard for ${name}`, () => state('UNDER').shown);
	sleep(SETTLE_MS);
	const { keys, field, line, boundsAsked, cursorAsked } = state('UNDER');
	const before = state('PANES');
	fs.writeFileSync(path.join(FOLDER, `${name}.png`), adb(['exec-out', 'screencap', '-p']));
	// Beside the keys, at their height: does the application get the touch?
	const [left, top, right, bottom] = before.list;
	tap({
		x: Math.round((left + right) / 2),
		y: Math.round(Math.max(top, bottom - (bottom - keys[1]) / 2))
	});
	sleep(SETTLE_MS);
	return {
		name,
		toldOfKeyboard: before.keyboard,
		scrolled: before.scrolled,
		listBottom: bottom,
		writingBottom: before.writing[3],
		keysTop: keys[1],
		fieldHiddenPercent: hidden(before.field, keys),
		touchBesideKeys: state('PANES').touches > before.touches,
		fieldAnnounced: field,
		cursorAnnounced: line,
		...{ boundsAsked, cursorAsked, several: before.several }
	};
}

/** Closes the keyboard, so that the next row begins as this one. */
function close(name) {
	if (state('UNDER').shown) shell('input', 'keyevent', 'KEYCODE_BACK');
	until(`The keyboard closed after ${name}`, () => !state('UNDER').shown);
	sleep(SETTLE_MS);
}

/** A row that Android refused is written as such, and the others go on. */
function row(rows, name, act) {
	try {
		rows.push(act());
	} catch (error) {
		rows.push({ name, refused: error.message });
	}
	console.log(JSON.stringify(rows.at(-1)));
}

function main() {
	fs.rmSync(FOLDER, { recursive: true, force: true });
	fs.mkdirSync(FOLDER, { recursive: true });
	const api = Phone.api();
	Phone.install('probe.apk');
	const rows = [];
	try {
		shell('wm', 'size', SCREEN.size);
		shell('wm', 'density', SCREEN.density);
		until(`${SERVICE} among the keyboards`, () => Phone.keyboards().includes(SERVICE));
		shell('ime', 'enable', SERVICE);
		shell('ime', 'set', SERVICE);
		shell('settings', 'put', 'secure', 'show_ime_with_hard_keyboard', '1'); // system-api: a setting of Android
		openPage('Panes');
		// Android starts a keyboard at the first field that asks for it.
		until(`An answer of ${SERVICE}`, () => {
			ask('PANES', 'show');
			return ask('UNDER', 'state');
		});
		until(`${SERVICE} on the screen`, () => state('UNDER').shown);
		close(SERVICE);
		for (const kind of KINDS)
			for (const adjust of GIVES_WAY)
				for (const way of WAYS) {
					const name = `${api}-${kind}-${adjust}-${way}`;
					row(rows, name, () => {
						ask('PANES', `make:${kind}:${adjust}`);
						sleep(SETTLE_MS);
						const found = measure(name, 'right', way);
						close(name);
						return found;
					});
				}
		if (api >= PARTS_SINCE) {
			ask('PANES', 'make:view:resize');
			ask('PANES', 'beside');
			sleep(SETTLE_MS);
			for (const way of WAYS) {
				const name = `${api}-two-applications-${way}`;
				row(rows, name, () => {
					const alone = Number(ask('FIELD', 'height'));
					const found = measure(name, 'left', way);
					const other = { otherBefore: alone, otherAfter: Number(ask('FIELD', 'height')) };
					close(name);
					return { ...found, ...other };
				});
			}
		}
	} finally {
		fs.writeFileSync(path.join(FOLDER, 'results.json'), JSON.stringify(rows, null, '\t'));
		shell('wm', 'size', 'reset');
		shell('wm', 'density', 'reset');
	}
}

if (require.main === module) main();
