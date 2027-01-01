// tools/test/mutation/tools/bench-ahk/ahk-reload-desktop.test.js

/**
 * ==============================================================================
 * MODULE: Desktop Of An Unfinished Reload Tests
 * DESCRIPTION:
 * dev/ahk/ahk-reload-desktop.cjs with a fake debugger: what is asked, whose threads
 * are kept, and what is said when the debugger cannot answer.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import loader from '../lib/load.cjs';

const thread = (id, program) =>
	`Backtracing for thread ${id} in process 0${id} (${program}):\r\nBacktrace:\r\n=>0 wait ${id}\r\n\r\n`;
const WINE = 'C:\\windows\\system32\\services.exe';
const DRIVER = 'Z:\\home\\sessions\\AutoHotkey64.exe';

/** Describes a desktop whose debugger gives these answers, in order. */
function describe(...answers) {
	const asked = [];
	const { describeDesktop } = loader.load('dev/ahk/ahk-reload-desktop.cjs', {
		stubs: {
			'node:child_process': {
				spawnSync: (command, args, options) => {
					asked.push([command, args, options.timeout]);
					return answers.shift();
				}
			}
		}
	}).exports;
	return { text: describeDesktop(), asked };
}

test('the windows and the threads of our programs are kept', () => {
	const { text, asked } = describe(
		{ status: 0, stdout: 'Window handle\r\n 0001 #32770 Stuck\r\n' },
		{
			status: 0,
			stdout: 'head\r\n' + thread(1, WINE) + thread(2, DRIVER) + thread(3, WINE) + thread(4, DRIVER)
		}
	);
	const kept = (id) =>
		`Backtracing for thread ${id} in process 0${id} (${DRIVER}):\nBacktrace:\n=>0 wait ${id}`;
	assert.equal(
		text,
		'The windows of the desktop:\nWindow handle\n 0001 #32770 Stuck\n' +
			`What each thread of our programs is in:\n${kept(2)}\n\n${kept(4)}`
	);
	assert.deepEqual(asked, [
		['winedbg', ['--command', 'info wnd'], 60_000],
		['winedbg', ['--command', 'bt all'], 60_000]
	]);
});

test('a driver that is gone is said to be gone', () => {
	const { text } = describe({ status: 0, stdout: 'w' }, { status: 0, stdout: thread(1, WINE) });
	assert.match(text, /\nNo program of ours is running\.$/);
});

test('a debugger that fails says so and hides nothing', () => {
	const { text } = describe({ error: new Error('no winedbg') }, { status: 3, stdout: 'half' });
	assert.equal(
		text,
		'The windows of the desktop:\nwinedbg could not answer « info wnd »: no winedbg\n' +
			'What each thread of our programs is in:\nwinedbg ended with 3 on « bt all ».'
	);
});
