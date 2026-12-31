// tools/test/mutation/tools/build/phone_adb.test.js

/**
 * ==============================================================================
 * MODULE: Talking To A Running Android Tests
 * DESCRIPTION:
 * Runs phone.cjs ({ergoptia.android}/tools) with an adb that notes the settings it is
 * started with, and with the real wait: what a frozen phone costs, and what is kept of it.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

import { load } from '../lib/load-source.js';
import { sandbox, toolOf } from './lib/phone-tools.js';

/** phone.cjs over a phone that says the command it was given; `refused` is answered by an error. */
function phone(t, { refused = () => false, slept } = {}) {
	const box = sandbox(t);
	const [asked, settings] = [[], []];
	const spawnSync = (program, args, options) => {
		const line = args.join(' ');
		asked.push(line);
		settings.push(options);
		if (refused(line)) return { status: 1, stdout: '', stderr: 'no' };
		const said = line === 'shell pidof org.example.clavier' ? '42\n' : `said ${line}`;
		return { status: 0, stdout: Buffer.from(said), stderr: '' };
	};
	const wait = (cells, ...rest) => slept.push([cells.length, ...rest]);
	const { exports } = load(toolOf('android', 'phone.cjs'), {
		fakes: {
			...{ fs, child_process: { spawnSync }, '#paths': box.paths },
			'#products': { manifest: { reverse_dns: { current: 'org.example' } } }
		},
		globals: slept ? { Atomics: { wait } } : {}
	});
	return { ...exports, box, asked, settings };
}

test('a phone that no longer answers is given up after two minutes, whatever it ignores', (t) => {
	const { adb, settings } = phone(t);
	adb(['devices']);
	adb(['shell', 'x'], { input: 'typed', timeout: 5 });
	const limits = { maxBuffer: 64 * 1024 * 1024, timeout: 120_000, killSignal: 'SIGKILL' };
	assert.deepEqual(settings, [limits, { ...limits, input: 'typed', timeout: 5 }]);
});

test('the tool waits for the time it says', (t) => {
	const { sleep, WAIT_MS } = phone(t);
	assert.equal(WAIT_MS, 1000, 'a phone is asked once a second');
	const began = performance.now();
	sleep(40);
	assert.ok(performance.now() - began >= 39);
});

test('a keyboard Android never lists is named', (t) => {
	const { choose, SERVICE } = phone(t, { slept: [] });
	assert.throws(choose, { message: `The keyboard ${SERVICE} never came` });
	assert.equal(SERVICE, 'org.example.clavier/keyboard.Clavier');
});

test('the log is read from the moment the phone says it is', (t) => {
	const { listen, asked } = phone(t);
	const since = 'said shell date "+%m-%d %H:%M:%S.000"';
	assert.equal(listen()(), `said logcat -d -T ${since}`);
	assert.deepEqual(asked, ['shell date "+%m-%d %H:%M:%S.000"', `logcat -d -T ${since}`]);
});

test('a keyboard that did not come leaves the screen, the log and three reports', (t) => {
	const { keepWhy, box } = phone(t);
	keepWhy(box.at(), () => 'the log');
	assert.deepEqual(Object.fromEntries(fs.readdirSync(box.at()).map((f) => [f, box.read(f)])), {
		'logcat.txt': 'the log',
		'red-activity.txt': 'said shell dumpsys activity',
		'red-input_method.txt': 'said shell dumpsys input_method',
		'red-window.txt': 'said shell dumpsys window',
		'red.png': 'said exec-out screencap -p'
	});
});

test('a frozen keyboard is asked for its stacks as the owner of the phone, one way after the other', (t) => {
	const { keepStacks, box, install, OUT, asked } = phone(t, {
		refused: (line) => line === 'shell debuggerd -j 42'
	});
	keepStacks(box.at());
	const about = [
		...['debuggerd -b 42', 'kill -3 42', 'sleep 3', 'cat /data/anr/traces.txt'],
		...['top -H -b -n 1 -m 20', 'dumpsys activity broadcasts'],
		'dumpsys activity services org.example.clavier'
	];
	assert.deepEqual(box.read('stacks.txt').split('\n\n'), [
		'$ root\nsaid rootsaid wait-for-device',
		'$ debuggerd -j 42\nadb shell debuggerd -j 42 failed: no',
		...about.map((line) => `$ ${line}\nsaid shell ${line}`)
	]);
	install('test.apk');
	assert.equal(OUT, box.at('ergoptia.android', 'out'));
	assert.equal(asked.at(-1), `install -r ${box.at('ergoptia.android', 'out', 'test.apk')}`);
});

test('the process of the keyboard in the log is no crash by itself', (t) => {
	const { crashes, APP } = phone(t);
	assert.deepEqual(crashes(`I Started\nI Process: ${APP}, PID: 3`), []);
	assert.equal(crashes(`E FATAL EXCEPTION: main\nI Process: ${APP}, PID: 3`).length, 1);
});
