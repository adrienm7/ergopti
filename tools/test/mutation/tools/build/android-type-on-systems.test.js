// tools/test/mutation/tools/build/android-type-on-systems.test.js

/**
 * ==============================================================================
 * MODULE: Android Keyboard Under The System's Bar Tests
 * DESCRIPTION:
 * Runs type-on-systems.cjs ({ergoptia.android}/tools) on a scripted phone: a phone
 * where all is well passes, and each thing that goes wrong is a red that says it.
 *
 * ROOT CAUSE ENCODED:
 * This run is the only one that sees the keyboard on a real Android. A fault it
 * reads and does not tell, or a phone that stops answering, must not pass.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

import { OTHER, scriptedPhone } from './lib/scripted-phone.js';

const TOOL = 'type-on-systems.cjs';
const STATE = 'shell am broadcast -a probe.KEYBOARD --es what state';
const said = (data) => `Broadcast completed: result=1, data="${data}"`;

/** The whole run on one phone. */
function typed(t, options) {
	const world = scriptedPhone(t, options);
	const { process, console: told } = world.run(TOOL);
	const read = (name) => fs.readFileSync(world.out('systems', name), 'utf8');
	const rows = JSON.parse(read('results.json'));
	const problems = Object.fromEntries(rows.map((row) => [row.name, row.problems]));
	return { ...world, rows, problems, told, red: process.exitCode === 1, read };
}

/** A phone whose probe changes what it says of the keyboard. */
const changed = (change) => (line, phone) => {
	if (line !== STATE || !phone.isOurs()) return undefined;
	const state = phone.state();
	change(state, phone);
	return said(JSON.stringify(state));
};

/** The tool without its run, on a phone where our keyboard is open. */
function opened(t, options) {
	const world = scriptedPhone(t, options);
	Object.assign(world.phone, { chosen: world.Phone.SERVICE, page: 'Field', shown: true });
	return { ...world, ...world.run(TOOL, { main: false }).exports };
}

test('a keyboard that is right passes with gestures and buttons, upright and on its side', (t) => {
	const { rows, problems, told, red, read, phone, Phone } = typed(t);
	assert.deepEqual(problems, {
		'34-gestures-upright': [],
		'34-gestures-side': [],
		'34-buttons-upright': [],
		'34-buttons-side': [],
		'34-remade': [],
		'34-wallpaper': []
	});
	assert.equal(red, false);
	assert.equal(rows.at(-1).behind, '101418');
	assert.equal(rows[0].text, 'bonjour était la ');
	assert.equal(rows[0].figures.navigationBars, '100');
	assert.deepEqual(rows[0].figures.buttons, ['Retour', '?']);
	assert.equal(rows[3].figures.navigationBars, '0 (0/50)');
	assert.deepEqual([rows[3].reopened.covered, rows[3].chosen.covered], [0, 0]);
	assert.equal(told.out.filter((line) => line.startsWith('ok ')).length, 6);
	assert.deepEqual(
		phone.installed.map((file) => file.split('/').at(-1)),
		['test.apk', 'probe.apk']
	);
	assert.ok(phone.asked.includes(`shell ime enable ${OTHER}`), 'Android draws a globe for two');
	assert.ok(phone.asked.includes(`shell ime set ${Phone.SERVICE}`));
	assert.equal(phone.side, false, 'the next tool finds the phone upright');
	assert.equal(read('34-gestures-upright.png'), 'picture');
	assert.equal(phone.asked.filter((line) => line.includes('input swipe')).length, 4);
	const [upright, side] = ['shell input swipe 450 1550 450 1999 600', ' 450 999 600'];
	assert.ok(phone.asked.includes(upright), 'the keyboard floats as low as the screen goes');
	assert.ok(phone.asked.some((line) => line.endsWith(side)));
});

test('an Android before the gestures is measured with its buttons alone', (t) => {
	const { rows, red, phone } = typed(t, { api: 26 });
	assert.deepEqual(
		rows.map(({ name }) => name),
		['26-buttons-upright', '26-buttons-side', '26-remade', '26-wallpaper']
	);
	assert.equal(red, false);
	assert.deepEqual(JSON.parse(rows[0].figures.bars), { left: 0, top: 0, right: 0, bottom: 100 });
	assert.ok(!phone.asked.some((line) => line.includes('cmd overlay')));
});

test('a covered key and keys that move are told, once for each way the keyboard was opened', (t) => {
	const { rows, red } = typed(t, {
		fault: changed((state, phone) => {
			state.insets.navigationBars = { ...state.insets.navigationBars, bottom: 150 };
			if (phone.text) for (const { place } of state.keys) place[0] += 5;
		})
	});
	assert.equal(red, true);
	const [upright, side] = rows;
	assert.match(
		upright.problems[0],
		/^the keys moved while typing: « a » from 0,1800,20,1900 to 5,/
	);
	assert.match(upright.problems[1], /^under the bar of Android: a, b, c, /);
	const all = upright.problems.join('\n');
	for (const when of ['once opened again', 'once chosen again', 'while floating'])
		assert.match(all, new RegExp(`under the bar of Android ${when}: `));
	const again = side.problems.filter((problem) => /at opening \d+ of 10: /.test(problem));
	assert.equal(again.length, 10, 'each opening on its side');
	assert.ok(rows.at(-2).problems.some((problem) => problem.includes('at turn 5 of 5: ')));
});

test('a keyboard that writes nothing is red, and so is one that does not come', (t) => {
	const mute = typed(t, {
		fault: (line) => (line.includes('FIELD --es what text') ? said('') : undefined)
	});
	assert.deepEqual(mute.problems['34-gestures-upright'], ['the field holds «  »']);
	// It comes at first, then never again: the picture of that moment is kept.
	const gone = typed(t, {
		fault: (line, phone) =>
			phone.side && line === STATE ? 'Broadcast completed: result=0' : undefined
	});
	assert.deepEqual(gone.problems['34-gestures-side'], ['The screen side never came']);
	assert.equal(gone.read('34-gestures-side-red.png'), 'picture');
	assert.match(gone.problems['34-remade'][0], /^The keyboard once turned, at turn 1 of 5 never/);
	assert.equal(gone.read('34-remade-red.png'), 'picture');
	assert.ok(gone.told.out.some((line) => line.startsWith('RED  34-gestures-side  The screen')));
});

test('a keyboard over the Home screen is a problem of its own', (t) => {
	let home = 0;
	const { problems } = typed(t, {
		fault: (line, phone) => {
			if (phone.page !== 'Remade') return undefined;
			if (line.endsWith('KEYCODE_HOME')) home = 1;
			// Gone when Android is first asked, back a moment later.
			if (home && line === STATE && ++home === 3) {
				home = 0;
				return said(JSON.stringify({ ...phone.state(), shown: true }));
			}
			return undefined;
		}
	});
	assert.equal(problems['34-remade'].length, 5);
	assert.match(problems['34-remade'][0], /came back over the Home screen, at turn 1 of 5$/);
	assert.deepEqual(problems['34-gestures-side'], []);
});

test('the crash of the keyboard is red whatever was typed', (t) => {
	const { told, red, read, problems } = typed(t, {
		fault: (line, phone) => {
			const app = phone.keyboards.at(-1).split('/')[0];
			return line.startsWith('logcat') ? `E ANR in ${app}\n` : undefined;
		}
	});
	assert.ok(Object.values(problems).every((list) => list.length === 0));
	assert.equal(red, true);
	assert.match(told.out.at(-1), /^RED {2}1 crash\(es\): E ANR in /);
	assert.match(read('logcat.txt'), /^E ANR in /);
});

test('a phone without another keyboard, or whose keyboard does not float, is told', (t) => {
	const alone = typed(t, {
		fault: (line, phone) => (line.includes('ime list') ? phone.keyboards[1] : undefined)
	});
	assert.match(alone.problems['34-gestures-upright'][0], /^no other keyboard among /);
	const fixed = typed(t, {
		fault: changed((state) => {
			state.tree.inside = state.tree.inside.filter(({ says }) => says !== 'Déplacer le clavier');
		})
	});
	assert.deepEqual(fixed.problems['34-buttons-upright'], [
		'the floating keyboard has no bar to move it'
	]);
});

test('a keyboard that comes late is waited for wherever it is opened', (t) => {
	let asks = 0;
	const { red, phone } = typed(t, {
		// One answer in seven says that it is not there.
		fault: (line) =>
			line === STATE && ++asks % 7 === 0 ? 'Broadcast completed: result=0' : undefined
	});
	assert.equal(red, false);
	assert.ok(phone.asked.filter((line) => line.endsWith('--es what show')).length > 30);
});

const CARRIED = { env: { PHONE_DATA: 'complete' } };

test('with its words, the keyboard must correct a mistake of French', (t) => {
	const good = typed(t, CARRIED);
	assert.deepEqual(good.problems['34-corrected'], []);
	assert.equal(good.rows.at(-2).text, "j'ai mangé.");
	assert.ok(good.phone.wants.includes('write-french'));
	assert.ok(good.phone.slept.includes(15000), 'the words of a language are read first');
	const left = typed(t, {
		...CARRIED,
		fault: (line, phone) => {
			if (line.endsWith('what text')) phone.text = phone.text.replace('mangé', 'manger');
		}
	});
	assert.deepEqual(left.problems['34-corrected'], [`« j'ai manger. » gives « j'ai manger. »`]);
	assert.equal(left.red, true);
	const frozen = typed(t, {
		...CARRIED,
		fault: (line) => (line.endsWith('write-french') ? { stderr: 'timeout' } : undefined)
	});
	assert.match(frozen.problems['34-corrected'][0], /^adb .* failed \(1\): timeout$/);
	assert.match(frozen.read('stacks.txt'), /\$ top -H/, 'what it was doing is kept');
});

test('a wallpaper behind the keys, or given to the keyboard, is told, and the keyboard starts anew after', (t) => {
	const wallpaper = (api, read) =>
		typed(t, {
			api,
			fault: (line, phone) => {
				if (line.endsWith('what see-through')) return said(read);
				return line === 'exec-out screencap' ? phone.raw('ff00ff') : undefined;
			}
		});
	const given = wallpaper(34, 'a picture');
	assert.deepEqual(given.problems['34-wallpaper'], ['behind the keys: ff00ff', 'given: a picture']);
	assert.equal(given.red, true);
	assert.ok(given.phone.asked.some((line) => line.startsWith('shell am force-stop ')));
	// Before Android 14 another application could still be given the wallpaper.
	const older = wallpaper(33, 'nothing');
	assert.deepEqual(older.problems['33-wallpaper'], ['behind the keys: ff00ff']);
	const mute = typed(t, {
		fault: (line) => (line === 'exec-out screencap' ? { stderr: 'timeout' } : undefined)
	});
	assert.match(mute.problems['34-wallpaper'][0], /^adb .* failed \(1\): timeout$/);
	assert.equal(mute.read('34-wallpaper-red.png'), 'picture');
});

test('a keyboard that never comes at all keeps what tells why, and stops', (t) => {
	const world = scriptedPhone(t, {
		fault: changed((state) => (state.keys = []))
	});
	assert.throws(() => world.run(TOOL), { message: 'The keyboard never came' });
	assert.equal(fs.readFileSync(world.out('systems', 'red.png'), 'utf8'), 'picture');
	assert.ok(fs.existsSync(world.out('systems', 'red-input_method.txt')));
});

test('the probe answers a text, nothing, or an error that is not taken for either', (t) => {
	let answer;
	const { ask, look, type } = opened(t, {
		fault: (line) => (line.includes('what x') ? answer : undefined)
	});
	answer = 'Broadcast completed: result=1';
	assert.equal(ask('FIELD', 'x'), '');
	answer = 'Broadcast completed: result=0';
	assert.equal(ask('FIELD', 'x'), null);
	answer = 'Broadcast completed: result=-1, data="no field"';
	assert.throws(() => ask('FIELD', 'x'), { message: 'FIELD x: no field' });
	answer = 'Error: not started';
	assert.throws(() => ask('FIELD', 'x'), { message: 'am broadcast said: Error: not started' });
	assert.equal(type(look(), ['a', 'c', 'a']), 'aca');
	assert.throws(() => type(look(), ['€']), /^Error: no key « € » among a,/);
});

test('a field that is gone holds nothing', (t) => {
	const { type, look } = opened(t, {
		fault: (line) => (line.endsWith('what text') ? 'Broadcast completed: result=0' : undefined)
	});
	assert.equal(type(look(), ['a']), '');
});
