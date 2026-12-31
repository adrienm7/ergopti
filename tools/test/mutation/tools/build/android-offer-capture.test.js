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
import test from 'node:test';

import { scriptedPhone } from './lib/scripted-phone.js';

const CROSS = 'Ne plus proposer';
const node = (name, says, app, [left, top, right, bottom]) =>
	`<node class="${name}" content-desc="${says}" text="" package="${app}" bounds="[${left},${top}][${right},${bottom}]" />`;

/** The run on one phone; `loses` tells whether the bar lost the capture, from what happened to the keyboard. */
function offers(
	t,
	{ loses = () => false, moves = true, comesBack = false, log = '', api = 34 } = {}
) {
	const bar = { taken: false, refused: false, closed: 0, stopped: false };
	const world = scriptedPhone(t, {
		api,
		fault: (line, phone) => {
			const { APP } = world.Phone;
			if (line.startsWith('shell screencap')) bar.taken = true;
			if (line.startsWith('shell am force-stop')) bar.stopped = true;
			if (line.endsWith('KEYCODE_HOME')) bar.closed++;
			if (line === 'shell input tap 905 5') bar.refused = true;
			if (line === 'shell input tap 805 5') phone.text = '';
			if (line.startsWith('shell am start -W')) Object.assign(phone, { shown: true, text: '' });
			if (line.startsWith('logcat')) return log.replace('APP', APP);
			if (line !== 'shell cat /sdcard/views.xml') return undefined;
			const nodes = [node('android.widget.EditText', '', 'com.other', [0, 100, 100, 150])];
			const isRefused = bar.refused && !(comesBack && bar.closed > 2);
			if (phone.shown) {
				for (const { says, place } of phone.state().keys) nodes.push(node('Key', says, APP, place));
				nodes.push(node('Key', 'Effacer', APP, [800, 0, 810, 10]));
				if (bar.taken && !isRefused && !loses({ ...bar, slept: phone.slept })) {
					const isSmall = moves && phone.text !== '';
					nodes.push(
						node('Tip', 'Copier la capture', APP, isSmall ? [600, 0, 610, 10] : [0, 0, 10, 10])
					);
					if (!isSmall) nodes.push(node('Tip', CROSS, APP, [900, 0, 910, 10]));
				}
			}
			return `<hierarchy>${nodes.join('')}</hierarchy>`;
		}
	});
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
