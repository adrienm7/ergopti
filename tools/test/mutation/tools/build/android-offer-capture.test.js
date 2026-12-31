// tools/test/mutation/tools/build/android-offer-capture.test.js

/**
 * ==============================================================================
 * MODULE: Android Capture Offered Tests
 * DESCRIPTION:
 * Runs offer-capture.cjs ({ergoptia.android}/tools) on a scripted phone, whose bar offers a capture as it should, or
 * loses it in one of the ways a keyboard may.
 *
 * ROOT CAUSE ENCODED:
 * A capture lost when the keyboard closes, when a minute goes by or when Android ends the keyboard must be red.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '#paths';

import { scriptedPhone } from './lib/scripted-phone.js';

/** What the scenario reads of the keyboard: its texts, and its own steps. */
const SHARED = [
	['catalog', 'common', 'texts.json'],
	['tests', 'android', 'unit', 'capture_offered.json']
];
const CROSS = 'Ne plus proposer';
const node = (name, says, app, [left, top, right, bottom]) =>
	`<node class="${name}" content-desc="${says}" text="" package="${app}" bounds="[${left},${top}][${right},${bottom}]" />`;

/** What one command of the scenario does to the bar and to the field. */
const HAPPENS = [
	[/^shell screencap/, (bar) => (bar.taken = true)],
	// The application keeps the text of its field until it is stopped itself: another scenario wrote there before.
	[/^shell am force-stop com\.other$/, (_, phone) => (phone.text = '')],
	[/^shell am force-stop (?!com\.other$)/, (bar) => (bar.stopped = true)],
	[/KEYCODE_HOME$/, (bar) => bar.closed++],
	[/^shell input tap 905 5$/, (bar) => (bar.refused = true)],
	[/^shell input tap 805 5$/, (_, phone) => (phone.text = phone.text.slice(0, -1))],
	[/^shell input tap (?!50 125$)/, (bar) => (bar.begun = true)],
	[/^shell am start -W/, (bar) => (bar.begun = false)],
	[/^shell am start -W/, (_, phone) => (phone.shown = true)]
];

/** The capture in the bar: whole with its cross, or small at the end once something is typed. */
function offered(app, isSmall) {
	if (isSmall) return [node('Tip', 'Copier la capture', app, [600, 0, 610, 10])];
	return [
		node('Tip', 'Copier la capture', app, [0, 0, 10, 10]),
		node('Tip', CROSS, app, [900, 0, 910, 10])
	];
}

/** The keyboard on the screen, with the capture when this phone still offers it. */
function keyboard(app, bar, phone, { loses, moves, comesBack }) {
	const isRefused = bar.refused && !(comesBack && bar.closed > 2);
	const isOffered = bar.taken && !isRefused && !loses({ ...bar, slept: phone.slept });
	return [
		...phone.state().keys.map(({ says, place }) => node('Key', says, app, place)),
		node('Key', 'Effacer', app, [800, 0, 810, 10]),
		...(isOffered ? offered(app, moves && bar.begun && phone.text !== '') : [])
	];
}

/** The run on one phone; `loses` tells whether the bar lost the capture, from what happened to the keyboard. */
function offers(
	t,
	{ loses = () => false, moves = true, comesBack = false, log = '', api = 34 } = {}
) {
	const bar = { taken: false, refused: false, closed: 0, stopped: false, begun: false };
	const world = scriptedPhone(t, {
		api,
		fault: (line, phone) => {
			const { APP } = world.Phone;
			for (const [when, then] of HAPPENS) if (when.test(line)) then(bar, phone);
			if (line.startsWith('logcat')) return log.replace('APP', APP);
			if (line !== 'shell cat /sdcard/views.xml') return undefined;
			const field = node('android.widget.EditText', '', 'com.other', [0, 100, 100, 150]);
			const keys = phone.shown ? keyboard(APP, bar, phone, { loses, moves, comesBack }) : [];
			return `<hierarchy>${[field, ...keys].join('')}</hierarchy>`;
		}
	});
	for (const file of SHARED) {
		const copy = world.box.at('packages', 'features', 'touch-keyboard', ...file);
		fs.mkdirSync(path.dirname(copy), { recursive: true });
		fs.copyFileSync(repoPaths.abs('packages', 'features', 'touch-keyboard', ...file), copy);
	}
	world.phone.text = 'Bonjour';
	const { exports } = world.run('type-in-fields.cjs', { main: false });
	const run = () => world.run('offer-capture.cjs', { fakes: { './type-in-fields.cjs': exports } });
	return { ...world, run, read: (name) => world.out('offered', name) };
}

test('a capture that stays until it is refused is green, and its picture is kept', (t) => {
	const { run, phone, read, Phone } = offers(t);
	assert.deepEqual(run().console.out, [
		'offered at 5, small at 605',
		'ok  the capture stays offered until it is refused'
	]);
	assert.ok(
		phone.slept.some((ms) => ms > 60000),
		'closed for more than a minute'
	);
	assert.ok(
		phone.asked.includes(`shell pm grant ${Phone.APP} android.permission.READ_MEDIA_IMAGES`)
	);
	assert.equal(fs.readFileSync(read('last.png'), 'utf8'), 'picture');
});

test('before Android 13 the permission has its former name', (t) => {
	const { run, phone } = offers(t, { api: 30 });
	run();
	assert.ok(phone.asked.some((line) => line.endsWith('android.permission.READ_EXTERNAL_STORAGE')));
});

test('a capture lost in any way is red', (t) => {
	const lost = (how) => assert.throws(offers(t, how).run, how.says);
	lost({ loses: () => true, says: /The capture just taken never came/ });
	lost({ loses: ({ closed }) => closed > 0, says: /closed for more than a minute never came/ });
	lost({ loses: ({ stopped }) => stopped, says: /after the keyboard was stopped never came/ });
	lost({ moves: false, says: /The small capture never came/ });
	lost({ comesBack: true, says: /A refused capture came back/ });
	lost({ log: 'ANR in APP', says: /ANR in / });
});
