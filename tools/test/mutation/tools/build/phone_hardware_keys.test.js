// tools/test/mutation/tools/build/phone_hardware_keys.test.js

/**
 * ==============================================================================
 * MODULE: Android Keyboard With Real Keys Tests
 * DESCRIPTION:
 * Runs type-with-keyboard.cjs ({ergoptia.android}/tools) on a phone that reads the keys
 * themselves (phone_typist.js): each line must write what it says it writes, with the
 * settings the run chose before it.
 *
 * ROOT CAUSE ENCODED:
 * The phone of the older tests gave each line the text it wanted. A line whose keys
 * write something else would have been red on every real phone, and nowhere here.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';
import { pathToFileURL } from 'node:url';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { said } from './lib/phone_in_time.js';
import { written } from './lib/phone_typist.js';
import { OTHER, scriptedPhone } from './lib/scripted-phone.js';

const TOOL = 'type-with-keyboard.cjs';
const REGISTRY = JSON.parse(
	fs.readFileSync(
		repoPaths.abs('ergoptia.shared', 'layouts/data/keycodes/physical_keys.json'),
		'utf8'
	)
).keys;
const PLACES = new Map(Object.entries(REGISTRY).map(([place, { evdev }]) => [evdev, place]));
const { default: Layouts } = await import(
	pathToFileURL(repoPaths.abs('ergoptia.android', 'tools', 'make-system-layouts.cjs')).href
);
const LAYOUT = Layouts.library().layouts.find(({ id }) => id === 'ergopti');

/** The settings a phone holds after the requests of the run. */
function settings(wants) {
	const on = new Set();
	for (const [verb, name, value] of wants.map((want) => want.split(':'))) {
		if (verb === 'turn-on') on.add(name);
		if (verb === 'turn-off') on.delete(name);
		if (verb !== 'choose') continue;
		for (const one of on) if (one.startsWith(`${name}:`)) on.delete(one);
		on.add(`${name}:${value}`);
	}
	return on;
}

/** The strokes the commands of « uinput » give; the first key is lost to a keyboard just plugged. */
function plugged(input) {
	const [, ...commands] = input.split('\n').map((line) => JSON.parse(line));
	let wait = 0;
	const strokes = [];
	for (const { command, duration, events } of commands) {
		if (command === 'delay') wait += duration;
		else {
			strokes.push({ key: PLACES.get(events[1]), down: events[2] === 1, wait });
			wait = 0;
		}
	}
	const [first] = strokes;
	assert.ok(!LAYOUT.rows[first.key], 'Android repeats the first key, which must write nothing');
	return strokes;
}

/** The run on one phone. */
function typed(t, { api = 34, env, fault = () => undefined, stale = true } = {}) {
	let strokes = [];
	let slept = 0;
	const names = [];
	const type = (phone) => {
		phone.text = written(strokes, {
			...{ rows: LAYOUT.rows, dead: LAYOUT.dead, settings: settings(phone.wants) },
			android: api >= 35 ? { KeyQ: 'a' } : { KeyA: 'a' }
		});
	};
	const world = scriptedPhone(t, {
		...{ api, env },
		fault: (line, phone, input) => {
			const own = fault(line, phone);
			if (own !== undefined) return own;
			if (line === 'shell uinput -') {
				names.push(input.split('\n')[0]);
				strokes = plugged(input);
				type(phone);
			}
			if (line.endsWith('FIELD --es what clear')) strokes = [];
			const [, code, down] = /^emu event send 1:(\d+):([01]) 0:0:0$/.exec(line) ?? [];
			if (code) {
				const now = phone.slept.reduce((sum, ms) => sum + ms, 0);
				strokes.push({ key: PLACES.get(Number(code)), down: down === '1', wait: now - slept });
				slept = now;
				phone.unread = true;
			}
			if (line.endsWith('FIELD --es what text') && phone.unread) {
				phone.unread = false;
				type(phone);
			}
			if (line.startsWith('exec-out') && line !== 'exec-out screencap -p') return 'nothing';
			if (line.includes('ro.build.version.sdk') && !line.startsWith('shell getprop')) return '';
			// The bar alone is on the screen once a key was struck.
			if (line.endsWith('what state') && phone.wants.length > 2)
				return said(
					JSON.stringify({ ...phone.state(), keys: [{ says: 'Réglages', place: [0, 0, 9, 9] }] })
				);
			return undefined;
		}
	});
	fs.mkdirSync(world.out('keyboard'));
	fs.writeFileSync(world.out('keyboard', 'old.png'), '');
	if (!stale) fs.rmSync(world.out(), { recursive: true });
	const fakes = {
		'#paths': repoPaths,
		'./type-on-systems.cjs': world.run('type-on-systems.cjs', { main: false }).exports
	};
	const tool = world.run(TOOL, { main: false, fakes }).exports;
	const { console: told, process } = world.run(TOOL, { fakes });
	const files = fs.readdirSync(world.out('keyboard'));
	return { ...world, told: told.out, red: process.exitCode === 1, registered: names, files, tool };
}

const LINES = [
	...['letters', 'levels', 'dead key', 'hotstring', 'shortcut', 'shortcut of the layout'],
	...['home row typed', 'home row Shift', 'home row Ctrl', 'Caps Lock tapped, then held'],
	...['Caps Lock is Enter', 'one capital', 'layer', 'thumb Backspace', 'two taps cut'],
	...['held after a tap', 'layer of the user', 'one-shot modifier of the layer'],
	...['the bar alone', 'the keyboard remembered']
];

test('the keys of each line write its text at the first try, on every way in', (t) => {
	for (const api of [30, 31, 34, 35]) {
		const { told, red } = typed(t, { api });
		assert.deepEqual(
			told.slice(-LINES.length),
			LINES.map((name) => `ok   ${name}  `)
		);
		assert.equal(red, false);
	}
	const { asked } = typed(t, { api: 31 }).phone;
	assert.ok(
		asked.some((line) => line.startsWith('shell uinput')),
		'Android 12 plugs a keyboard'
	);
});

/** What a line writes once its settings are on, but for those named, and `more` ones. */
function line(tool, name, { without = '', more = [], cut = 0 } = {}) {
	const asked = [];
	for (const { settings: chosen, lines } of tool.groups(34)) {
		asked.push(...chosen);
		const found = lines.find((one) => one.name === name);
		if (!found) continue;
		const on = settings(asked);
		on.delete(without);
		return written(found.strokes.slice(0, found.strokes.length - cut), {
			...{ rows: LAYOUT.rows, dead: LAYOUT.dead, android: { KeyA: 'a' } },
			settings: new Set([...on, ...more])
		});
	}
	return assert.fail(`no line is called ${name}`);
}

test('what a line replaces was there before, or nothing would tell it was selected', (t) => {
	const { tool } = typed(t);
	const before = (name, cut) => line(tool, name, { cut });
	for (const [name, cut, text] of [
		...[
			['shortcut', 2, 'le chat'],
			['shortcut of the layout', 2, 'le chat']
		],
		...[
			['Caps Lock tapped, then held', 2, 'le\nla'],
			['layer of the user', 4, 'ab']
		],
		...[
			['one-shot modifier of the layer', 2, 'ab'],
			['home row Ctrl', 2, 'le chat']
		]
	])
		assert.equal(before(name, cut), text, name);
});

test('a line is wrong on a keyboard that lacks what it tries', (t) => {
	const { tool } = typed(t);
	assert.equal(line(tool, 'layer of the user'), 'n');
	assert.notEqual(line(tool, 'layer of the user', { without: 'nav_KeyK:letter' }), 'n');
	assert.notEqual(line(tool, 'layer of the user', { without: 'nav_KeyE:all' }), 'n');
	assert.equal(line(tool, 'two taps cut'), 'cab');
	assert.notEqual(line(tool, 'two taps cut', { more: ['copies-only'] }), 'cab');
});

test('a build that carries its words is asked for a correction', (t) => {
	const { told } = typed(t, { env: { ANDROID_CARRY_WORDS: '1' } });
	assert.ok(told.includes('ok   correction  '), told.join('\n'));
});

test('the text is the one of the line, not one that would do', (t) => {
	const { tool } = typed(t);
	const wanted = tool.groups(34).flatMap(({ lines }) => lines.map((line) => line.wanted));
	assert.deepEqual(wanted, [
		...['le chat et la souris', 'Ab{}(1)', 'â', 'bonjour ', 'il était ', 'b', 'b'],
		...['le chat et la souris', 'le Ta', 'b', 'b', 'le\n', 'Le', 'acb', 'a'],
		...['cab', 'aB', 'n', 'c']
	]);
});

test('the keyboard that is plugged has its name, every key and no button of a mouse', (t) => {
	const { registered, tool, phone } = typed(t);
	const { configuration, ...about } = JSON.parse(registered[0]);
	assert.deepEqual(about, {
		...{ id: 1, command: 'register', name: 'Test keyboard' },
		...{ vid: 0x1209, pid: 0x0001, bus: 'bluetooth' }
	});
	const keys = Object.values(REGISTRY).filter(({ kind, evdev }) => kind === 'key' && evdev);
	assert.deepEqual(configuration, [
		{ type: 100, data: [1] },
		{ type: 101, data: keys.map(({ evdev }) => evdev) }
	]);
	assert.ok(configuration[1].data.every(Number.isInteger));
	const f12 = REGISTRY.F12.evdev;
	const delay = (duration) => ({ id: 1, command: 'delay', duration });
	const inject = (down) => ({ id: 1, command: 'inject', events: [1, f12, down, 0, 0, 0] });
	assert.deepEqual(tool.uinput([]).slice(1), [
		...[delay(2000), delay(60), inject(1), delay(80), inject(0), delay(2000), delay(2000)]
	]);
	assert.ok(phone.installed[0].endsWith('test.apk'));
});

test('a text is taken once it is right, or once it is the same five times', (t) => {
	const reads = {};
	const { told, red, phone } = typed(t, {
		fault: (line, one) => {
			if (!line.endsWith('FIELD --es what text')) return undefined;
			const name = one.asked.filter((asked) => asked.startsWith('shell uinput')).length;
			reads[name] = (reads[name] ?? 0) + 1;
			// The second line stays wrong, whatever it is tried.
			return name >= 2 && name <= 4 ? said('Ab') : undefined;
		}
	});
	assert.equal(red, true);
	assert.deepEqual([reads[1], reads[2], reads[3], reads[4], reads[5]], [1, 6, 6, 6, 1]);
	assert.ok(told.includes('RED  levels  « Ab », then « Ab », then « Ab », not « Ab{}(1) »'));
	assert.ok(phone.slept.filter((ms) => ms === 1000).length >= 18 + LINES.length - 4);
});

test('a field that is gone holds nothing, and is told so', (t) => {
	const { told } = typed(t, {
		fault: (line) =>
			line.endsWith('FIELD --es what text') ? 'Broadcast completed: result=0' : undefined
	});
	assert.ok(told.includes('RED  one capital  «  », then «  », then «  », not « Le »'));
});

test('a new folder holds a picture for each line, and nothing of the last run', (t) => {
	for (const stale of [true, false]) {
		const { files, out } = typed(t, { stale });
		assert.equal(files.length, LINES.length - 2 + 1, 'the lines and the log');
		assert.ok(files.includes('34-Caps-Lock-tapped-then-held.png'));
		assert.equal(fs.readFileSync(out('keyboard', '34-layer.png'), 'utf8'), 'picture');
	}
});

test('a keyboard forgotten is told by those the phone knows, since it has names', (t) => {
	const forgets = (line) =>
		line.endsWith('KEYBOARD --es what keyboards') ? said('Other') : undefined;
	const { told } = typed(t, { api: 31, fault: forgets });
	assert.ok(told.includes('RED  the keyboard remembered  not among Other'));
	assert.equal(typed(t, { api: 30, fault: forgets }).red, false);
});

test('the only keyboard of a phone is not left for another, and one that never comes is named', (t) => {
	const alone = typed(t, {
		fault: (line, { keyboards }) => (line.includes('ime list') ? keyboards[1] : undefined)
	});
	const sets = alone.phone.asked.filter((line) => line.startsWith('shell ime set'));
	assert.deepEqual(sets, [`shell ime set ${alone.Phone.SERVICE}`]);
	assert.ok(typed(t).phone.asked.includes(`shell ime set ${OTHER}`));
	const gone = (line, phone) =>
		line.endsWith('what state') && phone.wants.length > 2
			? 'Broadcast completed: result=0'
			: undefined;
	assert.throws(() => typed(t, { fault: gone }), { message: 'The bar alone never came' });
});
