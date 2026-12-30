// tools/test/mutation/tools/build/phone_measures.test.js

/**
 * ==============================================================================
 * MODULE: Measures On A Running Android Tests
 * DESCRIPTION:
 * Runs measure-frames.cjs and measure-opening.cjs ({ergoptia.android}/tools) on a phone
 * whose questions, waits and keys are noted in one order: a figure is only that of the
 * keyboard when nothing else stands between two questions.
 *
 * ROOT CAUSE ENCODED:
 * A figure never looks wrong. Without the reset of the counters, or without the wait
 * before a hidden keyboard is watched, a slow keyboard measures well.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';
import { pathToFileURL } from 'node:url';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { fakeProcess, load } from '../lib/load-source.js';
import { sandbox, toolOf } from './lib/phone-tools.js';

const { default: Frames } = await import(
	pathToFileURL(repoPaths.abs('ergoptia.android', 'tools', 'measure-frames.cjs')).href
);
const ROW = (flag, synced) => `${flag},1000000,${synced}000000,`;
const HEAD = 'Flags,HandleInputStart,SyncQueued,';
const FRAMES = ['---PROFILEDATA---', HEAD, ROW(0, 3), ROW(0, 5), '---PROFILEDATA---'].join('\n');

/** A phone that notes what it is asked; its answers are found by the start of the command. */
function phone(box, answers) {
	const done = [];
	const answer = (line) => {
		done.push(line);
		const key = Object.keys(answers).find((start) => line.startsWith(start));
		const said = typeof answers[key] === 'function' ? answers[key]() : (answers[key] ?? '');
		if (said instanceof Error) throw said;
		return said;
	};
	return {
		done,
		...{ APP: 'the.app', OUT: box.at('new', 'out'), WAIT_MS: 1000 },
		shell: (...args) => answer(args.join(' ')),
		install: (file) => done.push(`install ${file}`),
		sleep: (ms) => done.push(`wait ${ms}`),
		until: (what, ask) => {
			for (let i = 0; i < 3; i++) {
				const said = ask();
				if (said) return said;
			}
			throw new Error(`${what} never came`);
		}
	};
}

/** Runs measure-frames.cjs; `ticks` are those of the processor before and after the while it is hidden. */
function frames(t, { ticks = [100, 110], stale = false, trim = '', main = true } = {}) {
	const box = sandbox(t);
	if (stale) box.plant('new/out/frames/frames-9.txt', 'from the last run');
	const Phone = phone(box, {
		'dumpsys gfxinfo the.app framestats': FRAMES,
		'dumpsys meminfo': '  TOTAL PSS:   2048  TOTAL RSS: 9\n',
		pidof: '42\n',
		'cat /proc/42/stat': () => `42 (the keyboard) S ${'0 '.repeat(10)}${ticks.shift()} 5 0`,
		'am send-trim-memory': trim,
		'getprop ro.build.version.sdk': '34\n'
	});
	const run = () =>
		load(toolOf('android', 'measure-frames.cjs'), {
			main,
			fakes: {
				...{ fs, './phone.cjs': Phone },
				'./type-on-systems.cjs': {
					start: (prepare) => prepare() && 'state',
					type: (_, letters) => Phone.done.push(`type ${letters.join('')}`)
				}
			}
		}).console;
	return { run, box, done: Phone.done };
}

test('each round counts its own frames, and the hidden keyboard is watched once it is put away', (t) => {
	const { run, done, box } = frames(t, { stale: true });
	const said = run();
	const processor = ['pidof the.app', 'cat /proc/42/stat'];
	const round = ['dumpsys gfxinfo the.app reset', 'type bonjour la '];
	assert.deepEqual(done, [
		...['install test.apk', 'type bonjour la '],
		...Array(5)
			.fill([...round, 'dumpsys gfxinfo the.app framestats'])
			.flat(),
		...['dumpsys meminfo the.app', 'input keyevent KEYCODE_HOME', 'wait 5000', ...processor],
		...['wait 20000', ...processor, 'dumpsys meminfo the.app'],
		...['am send-trim-memory the.app RUNNING_CRITICAL', 'wait 1000', 'dumpsys meminfo the.app'],
		'getprop ro.build.version.sdk'
	]);
	const folder = box.at('new', 'out', 'frames');
	const rounds = [0, 1, 2, 3, 4].map((i) => `frames-${i}.txt`);
	assert.deepEqual(fs.readdirSync(folder).sort(), [...rounds, 'result.json']);
	assert.equal(box.read('new/out/frames/frames-4.txt'), FRAMES, 'what Android said is kept');
	const text = box.read('new/out/frames/result.json');
	const result = JSON.parse(text);
	assert.equal(text, `${JSON.stringify(result, null, '\t')}\n`);
	assert.deepEqual(said.out, [JSON.stringify(result, null, 2)]);
	assert.deepEqual([result.api, result.framesPerKey], [34, 10 / 55]);
});

test('a hidden keyboard may take two tenths of a second in its while, not more', (t) => {
	assert.doesNotThrow(frames(t, { ticks: [100, 120] }).run);
	assert.throws(frames(t, { ticks: [100, 121] }).run, {
		message: 'hidden for 20000 ms, it worked for 210 ms'
	});
	const refused = frames(t, { trim: new Error('unknown level') }).run();
	assert.equal(refused.out[0], 'unknown level', 'the refusal of an Android is told');
	const { run, done } = frames(t, { main: false });
	run();
	assert.deepEqual(done, [], 'read by another tool, it measures nothing');
});

test('only the lines of the table are frames', () => {
	const times = (...lines) => Frames.frameTimes([HEAD, ...lines].join('\n'));
	assert.deepEqual(times(ROW(0, 3), '', ROW(0, 5)), [2, 4], 'an empty line ends nothing');
	assert.deepEqual(times('---PROFILEDATA---', ROW(0, 5)), [4], 'nor does the mark by itself');
	assert.deepEqual(times(ROW(0, 3), 'View hierarchy:', ROW(0, 5)), [2]);
	assert.deepEqual(Frames.frameTimes(ROW(0, 3)), []);
});

test('the middle, the high end and the worst are those of the sorted values', () => {
	const values = Array.from({ length: 101 }, (_, i) => 100 - i);
	assert.deepEqual(Frames.spread(values), { median: 50, high: 95, most: 100 });
	const long = `No process ${'x'.repeat(600)}`;
	assert.throws(() => Frames.memoryOf(long), {
		message: `dumpsys meminfo said: ${long.slice(0, 500)}`
	});
});

const STEPS = 'created 0 1040;view 1000 3000;shown 3000 4000;drawn 4000 8000;';
const BESIDE = 'hotstrings 0 500;learned 0 600;';

/** Runs measure-opening.cjs, whose keyboard tells these steps in turn. */
function openings(t, told) {
	const box = sandbox(t);
	box.plant('new/out/opening/old.json', '{}');
	const Phone = phone(box, {});
	const tables = [];
	const console = {
		out: [],
		log: (line) => console.out.push(line),
		table: (rows) => tables.push(rows)
	};
	const run = () =>
		load(toolOf('android', 'measure-opening.cjs'), {
			...{ main: true, process: fakeProcess(), console },
			fakes: {
				...{ fs, './phone.cjs': Phone, './measure-frames.cjs': Frames },
				'./type-on-systems.cjs': {
					start: (prepare, folder) => {
						Phone.done.push(`start in ${folder.split('/').at(-1)}`);
						prepare();
					},
					ask: (...what) => (Phone.done.push(what.join(' ')), told())
				}
			}
		});
	return { run, box, tables, console, done: Phone.done };
}

test('the first opening follows an installation, and six others a new start', (t) => {
	const { run, done, box, tables, console } = openings(t, () => STEPS + BESIDE);
	run();
	const again = ['start in opening', 'KEYBOARD opening'];
	assert.deepEqual(done, [
		...['start in opening', 'install test.apk', 'pm clear the.app', 'KEYBOARD opening'],
		...Array(6).fill(again).flat()
	]);
	assert.deepEqual(fs.readdirSync(box.at('new/out/opening')), ['result.json']);
	const text = box.read('new/out/opening/result.json');
	const { afterInstall, afterRestart } = JSON.parse(text);
	assert.equal(text, `${JSON.stringify({ afterInstall, afterRestart }, null, '\t')}\n`);
	assert.deepEqual(afterInstall.created, { median: 1, worst: 1 }, 'to a tenth: 1.04 ms');
	assert.deepEqual(console.out, ['\nafterInstall (ms)', '\nafterRestart (ms)']);
	assert.deepEqual(tables, [afterInstall, afterRestart]);
});

test('a phone without a folder of results gets one, and silence is no step', (t) => {
	const { run, box } = openings(t, () => null);
	fs.rmSync(box.at('new'), { recursive: true });
	assert.throws(run, { message: 'The end of every step of the opening never came' });
	assert.ok(fs.existsSync(box.at('new/out/opening')));
});
