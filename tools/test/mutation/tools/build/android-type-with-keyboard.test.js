// tools/test/mutation/tools/build/android-type-with-keyboard.test.js

/**
 * ==============================================================================
 * MODULE: Android Keyboard With A Real Keyboard Tests
 * DESCRIPTION:
 * Runs type-with-keyboard.cjs ({ergoptia.android}/tools) on a scripted phone that
 * knows what each line of strokes writes: how the keys enter each version of
 * Android, what is tried again, and what makes the run red.
 *
 * ROOT CAUSE ENCODED:
 * A slow phone loses keys, so a line has several tries and a text is read until it
 * stands still. Neither may turn a text that is wrong each time into a green run.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { OTHER, scriptedPhone } from './lib/scripted-phone.js';

const TOOL = 'type-with-keyboard.cjs';
const REGISTRY = JSON.parse(
	fs.readFileSync(
		repoPaths.abs('ergoptia.shared', 'layouts/data/keycodes/physical_keys.json'),
		'utf8'
	)
).keys;
const said = (data) => `Broadcast completed: result=1, data="${data}"`;
const state = (phone, keys) => said(JSON.stringify({ ...phone.state(), keys }));

/**
 * The run on a phone where a line of strokes writes what it must, unless `wrong` says
 * otherwise of the line and of the try.
 */
function typed(t, { api = 34, env, fault = () => undefined, wrong = () => undefined } = {}) {
	/** Two groups may hold the same strokes: the line is the first whose picture was not yet taken. */
	const lines = [];
	const done = new Set();
	let line;
	const tries = {};
	let events = [];
	/** The line these strokes are, and what the field holds once they are struck. */
	const strike = (phone, strokes) => {
		line = lines.find(({ ways, name }) => ways.includes(strokes) && !done.has(name));
		if (!line) return;
		tries[line.name] = (tries[line.name] ?? 0) + 1;
		phone.text = wrong(line.name, tries[line.name]) ?? line.wanted;
	};
	const world = scriptedPhone(t, {
		...{ api, env },
		fault: (command, phone, input) => {
			const own = fault(command, phone);
			if (own !== undefined) return own;
			if (command === 'shell uinput -') strike(phone, input);
			if (command.endsWith('FIELD --es what clear')) events = [];
			const event = /^emu event send (\S+) 0:0:0$/.exec(command)?.[1];
			if (event) strike(phone, String(events.push(event) && events));
			if (command.startsWith('exec-out') && line) done.add(line.name);
			// The keys of the screen have given their place to the bar.
			if (command.endsWith('what state') && Object.keys(tries).length > 0)
				return state(phone, [{ says: 'Réglages', place: [0, 0, 9, 9] }]);
			return undefined;
		}
	});
	const fakes = {
		'#paths': repoPaths,
		'./type-on-systems.cjs': world.run('type-on-systems.cjs', { main: false }).exports
	};
	const { groups, uinput } = world.run(TOOL, { main: false, fakes }).exports;
	for (const { name, wanted, strokes } of groups(api).flatMap((group) => group.lines)) {
		const plugged = uinput(strokes).map((one) => JSON.stringify(one));
		const sent = strokes
			.filter(({ key }) => key)
			.map(({ key, down }) => `1:${REGISTRY[key].evdev}:${down ? 1 : 0}`);
		lines.push({ name, wanted, ways: [plugged.join('\n'), String(sent)] });
	}
	const { console: told, process } = world.run(TOOL, { fakes });
	const names = groups(api).flatMap((group) => group.lines.map(({ name }) => name));
	return { ...world, told, tries, names, red: process.exitCode === 1 };
}

test('every line is typed once by a plugged keyboard, after the settings it needs', (t) => {
	const { told, tries, names, red, phone, out, Phone } = typed(t);
	assert.equal(red, false, told.out.join('\n'));
	const tried = names.filter((name) => name !== 'correction');
	assert.deepEqual(tries, Object.fromEntries(tried.map((name) => [name, 1])));
	const lines = told.out.filter((line) => line.startsWith('ok '));
	assert.deepEqual(
		lines.map((line) => line.slice(3).trim()),
		[...tried, 'the bar alone', 'the keyboard remembered']
	);
	assert.equal(phone.wants[0], 'write-french');
	assert.equal(phone.wants[1], 'turn-off:caps');
	assert.ok(phone.wants.indexOf('turn-on:home') < phone.wants.indexOf('turn-on:roles'));
	assert.deepEqual(phone.wants.slice(-7), phone.wants.slice(2, 9), 'the next tool finds letters');
	assert.equal(fs.readFileSync(out('keyboard', '34-dead-key.png'), 'utf8'), 'picture');
	const chosen = phone.asked.filter((line) => line.startsWith('shell ime set'));
	assert.deepEqual(
		chosen,
		[OTHER, Phone.OTHER, Phone.SERVICE].map((id) => `shell ime set ${id}`)
	);
	const first = phone.asked.find((line) => line.startsWith('shell uinput')).split('\n');
	assert.equal(JSON.parse(first[1]).command, 'register');
});

test('before Android 12 the keys enter by the emulated phone, each at its time', (t) => {
	const { told, tries, names, red, phone } = typed(t, { api: 30 });
	assert.equal(red, false, told.out.join('\n'));
	assert.equal(Object.keys(tries).length, names.length - 1);
	assert.ok(!phone.asked.some((line) => line.startsWith('shell uinput')));
	assert.ok(phone.asked.includes(`emu event send 1:${REGISTRY.CapsLock.evdev}:1 0:0:0`));
	for (const pause of [60, 80, 350, 500]) assert.ok(phone.slept.includes(pause), `${pause} ms`);
	assert.ok(!phone.wants.includes('keyboards'), 'the phone has no keyboard with a name');
});

test('a correction is typed when the build carries its words', (t) => {
	const { tries, red } = typed(t, { env: { ANDROID_CARRY_WORDS: '1' } });
	assert.equal(tries.correction, 1);
	assert.equal(red, false);
});

test('« select all » is the place of Q since Android gives our keyboard an AZERTY one', (t) => {
	for (const [api, key] of [
		[34, 'KeyA'],
		[35, 'KeyQ']
	]) {
		const { phone, red } = typed(t, { api });
		assert.equal(red, false);
		const sent = phone.asked
			.filter((line) => line.startsWith('shell uinput'))
			.map((line) => [...line.matchAll(/"events":\[1,(\d+),1,/g)].map(([, code]) => Number(code)));
		const pair = [REGISTRY.ControlLeft.evdev, REGISTRY[key].evdev];
		// Of the lines of the first group, only the shortcut holds Ctrl.
		assert.ok(
			sent.slice(0, 5).some((codes) => codes.join().includes(pair.join())),
			`${api}`
		);
	}
});

test('a line that a slow phone lost is typed again, and the table says so', (t) => {
	const { told, tries, red } = typed(t, {
		wrong: (name, attempt) => (name === 'letters' && attempt < 3 ? 'le cat' : undefined)
	});
	assert.equal(tries.letters, 3);
	assert.equal(red, false);
	assert.ok(
		told.out.includes(
			'ok   letters  at last: « le cat », then « le cat », not « le chat et la souris »'
		)
	);
});

test('a text that comes late is the one read, not the one before', (t) => {
	let reads = 0;
	const { tries, red } = typed(t, {
		fault: (line, phone) => {
			if (!line.endsWith('what text') || phone.text !== 'Ab{}(1)') return undefined;
			return ['Broadcast completed: result=0', said('A'), said('A'), said('Ab'), said('Ab')][
				reads++
			];
		}
	});
	assert.equal(tries.levels, 1, 'one try is enough');
	assert.ok(reads > 5);
	assert.equal(red, false);
});

test('a line that is wrong each time, letters that stay or a keyboard forgotten are red', (t) => {
	const { told, tries, red } = typed(t, {
		wrong: (name) => (name === 'layer' ? 'abc' : undefined),
		fault: (line, phone) => {
			if (line.endsWith('what keyboards')) return said('Virtual');
			if (line.endsWith('what state') && phone.wants.length > 2)
				return state(phone, phone.state().keys);
			return undefined;
		}
	});
	assert.equal(red, true);
	assert.equal(tries.layer, 3);
	const reds = told.out.filter((line) => line.startsWith('RED'));
	assert.deepEqual(reds, [
		'RED  layer  « abc », then « abc », then « abc », not « acb »',
		'RED  the bar alone  26 letters on the screen',
		'RED  the keyboard remembered  not among Virtual'
	]);
});

test('a crash is red, and a phone without another keyboard is typed on all the same', (t) => {
	const { told, red, phone, out } = typed(t, {
		fault: (line, { keyboards }) => {
			if (line.startsWith('logcat')) return `x >>> ${keyboards[1].split('/')[0]} <<<\n`;
			// The probe brings one that shows nothing; the phone has none of its own.
			return line.includes('ime list') ? keyboards.slice(1).join('\n') : undefined;
		}
	});
	assert.equal(red, true);
	assert.match(told.out.at(-1), /^RED {2}1 crash\(es\): x >>> /);
	assert.match(fs.readFileSync(out('keyboard', 'logcat.txt'), 'utf8'), /^x >>> /);
	assert.ok(!phone.asked.includes(`shell ime set ${OTHER}`));
});

test('a sign that no key of the layout writes is an error, not a line left out', (t) => {
	const world = scriptedPhone(t);
	const bare = { id: 'ergopti', rows: { KeyA: ['a', 'A'] } };
	const { typed: lines } = world.run(TOOL, {
		main: false,
		fakes: {
			'#paths': repoPaths,
			'./type-on-systems.cjs': {},
			'./make-system-layouts.cjs': { library: () => ({ layouts: [bare] }) }
		}
	}).exports;
	assert.throws(() => lines(34), { message: 'no key writes « l » on ergopti' });
});
