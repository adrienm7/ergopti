// tools/test/test-shortcut-sequences-recorder.cjs

/**
 * ==============================================================================
 * MODULE: Shortcut Sequence Recorder
 * DESCRIPTION:
 * Drives the page recorder (the shortcut_sequences_recorder page script) with
 * the key events a person makes while recording a trigger, on each platform,
 * and checks the trigger it writes (ADR 013).
 *
 * FEATURES & RATIONALE:
 * 1. Pressed the way it is used: Ctrl+C twice quickly is a double tap, Shift
 *    alone twice is a double Shift, Ctrl+K then S is a sequence, the leader is
 *    written as its token.
 * 2. The command modifier is a role (Cmd on macOS), AltGr is never a chord,
 *    an auto-repeat is ignored and Escape cancels.
 * ==============================================================================
 */

'use strict';

const assert = require('assert');
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const { shared } = require('../lib/paths.cjs');

/** Loads the page scripts in a sandbox, in the order a page loads them. */
function load() {
	const sandbox = {};
	sandbox.window = sandbox;
	vm.createContext(sandbox);
	for (const file of [
		shared('ui', '_generated', 'shortcut_sequences_data.js'),
		shared('ui', 'shortcut_sequences.js'),
		shared('ui', 'shortcut_sequences_recorder.js')
	])
		vm.runInContext(fs.readFileSync(file, 'utf8'), sandbox, { filename: path.basename(file) });
	return sandbox.ShortcutSequenceRecorder;
}
const { Recorder } = load();
const plain = (value) => JSON.parse(JSON.stringify(value));

let failures = 0;
let passes = 0;
/** Runs one named check and records its outcome. */
function check(name, fn) {
	try {
		fn();
		passes += 1;
	} catch (error) {
		failures += 1;
		console.error(`FAIL ${name}\n  ${error.message}`);
	}
}

const MODIFIER_FLAG = { Control: 'ctrlKey', Shift: 'shiftKey', Alt: 'altKey', Meta: 'metaKey' };

/**
 * Plays a script of key actions: "+Control" down, "-Control" up, "k" a key
 * tap under the modifiers held, "@500" moves the clock.
 */
function play(platform, script, opts = {}) {
	const recorder = new Recorder({ platform, doubleWindowMs: 300, leader: opts.leader });
	const held = new Set();
	let now = 0;
	const event = (key, code, extra = {}) => ({
		key,
		code,
		ctrlKey: held.has('Control'),
		shiftKey: held.has('Shift'),
		altKey: held.has('Alt'),
		metaKey: held.has('Meta'),
		repeat: false,
		getModifierState: (name) => name === 'AltGraph' && held.has('AltGraph'),
		...extra
	});
	for (const token of script) {
		if (token.startsWith('@')) now = Number(token.slice(1));
		else if (token.startsWith('+')) {
			const key = token.slice(1);
			held.add(key);
			if (key !== 'AltGraph') recorder.keyDown(event(key, key + 'Left'), now);
		} else if (token.startsWith('-')) {
			const key = token.slice(1);
			held.delete(key);
			if (key !== 'AltGraph') recorder.keyUp(event(key, key + 'Left'), now);
		} else {
			const [key, code, repeat] = token.split('|');
			recorder.keyDown(
				event(key, code || 'Key' + key.toUpperCase(), { repeat: repeat === 'repeat' }),
				now
			);
			recorder.keyUp(event(key, code || 'Key' + key.toUpperCase()), now);
		}
	}
	return plain(recorder.result());
}

const cases = [
	[
		'left Ctrl and left Shift let go together are a release, whichever goes first',
		'windows',
		['+Shift', '@40', '+Control', '@90', '-Shift', '@120', '-Control'],
		{ trigger: 'release-left_ctrl-left_shift', kind: 'release', steps: ['left_ctrl', 'left_shift'] }
	],
	[
		'the same release on a Mac, whose Ctrl is no command key',
		'macos',
		['+Control', '+Shift', '-Shift', '-Control'],
		{ trigger: 'release-left_ctrl-left_shift', kind: 'release', steps: ['left_ctrl', 'left_shift'] }
	],
	[
		'Ctrl+Shift+T then a letter stays a sequence',
		'linux',
		['+Control', '+Shift', 'T|KeyT', '-Shift', '-Control', 'x'],
		{ trigger: 'seq-primary_shift_t-x', kind: 'sequence', steps: ['primary_shift_t', 'x'] }
	],
	[
		'Ctrl and Alt let go together are no release: Alt alone opens a menu',
		'windows',
		['+Control', '+Alt', '-Alt', '-Control'],
		{ refusal: 'empty' }
	],
	[
		'Ctrl+C twice quickly is a double tap',
		'windows',
		['+Control', 'c', '@200', 'c', '-Control'],
		{ trigger: 'double-primary_c', kind: 'taps', count: 2, steps: ['primary_c'] }
	],
	[
		'Cmd+C twice quickly is the same double tap on macOS',
		'macos',
		['+Meta', 'c', '@150', 'c', '-Meta'],
		{ trigger: 'double-primary_c', kind: 'taps', count: 2, steps: ['primary_c'] }
	],
	[
		'Ctrl+C twice slowly is a sequence of two chords',
		'linux',
		['+Control', 'c', '@400', 'c', '-Control'],
		{ trigger: 'seq-primary_c-primary_c', kind: 'sequence', steps: ['primary_c', 'primary_c'] }
	],
	[
		'Shift tapped alone twice is a double Shift',
		'windows',
		['+Shift', '-Shift', '@200', '+Shift', '-Shift'],
		{ trigger: 'double-shift', kind: 'taps', count: 2, steps: ['shift'] }
	],
	[
		'Shift tapped alone three times is a triple Shift',
		'linux',
		['+Shift', '-Shift', '@200', '+Shift', '-Shift', '@400', '+Shift', '-Shift'],
		{ trigger: 'tap3-shift', kind: 'taps', count: 3, steps: ['shift'] }
	],
	[
		'five taps are recorded, a sixth is not',
		'windows',
		['+Control', ...Array.from({ length: 6 }, () => ['c', '@100']).flat(), '-Control'],
		{ trigger: 'tap5-primary_c', kind: 'taps', count: 5, steps: ['primary_c'] }
	],
	[
		'three taps with a slow one are no run of taps',
		'linux',
		['+Control', 'c', '@100', 'c', '@500', 'c', '-Control'],
		{
			trigger: 'seq-primary_c-primary_c-primary_c',
			kind: 'sequence',
			steps: ['primary_c', 'primary_c', 'primary_c']
		}
	],
	[
		'a capital under Shift is no Shift tap',
		'windows',
		['+Shift', 'A|KeyA', '-Shift', '@100', '+Shift', 'B|KeyB', '-Shift'],
		{ trigger: 'seq-shift_a-shift_b', kind: 'sequence', steps: ['shift_a', 'shift_b'] }
	],
	[
		'Ctrl+K then S is a sequence',
		'windows',
		['+Control', 'k', '-Control', '@500', 's'],
		{ trigger: 'seq-primary_k-s', kind: 'sequence', steps: ['primary_k', 's'] }
	],
	[
		'Ctrl+K then Ctrl+C is a sequence of chords',
		'linux',
		['+Control', 'k', 'c', '-Control'],
		{ trigger: 'seq-primary_k-primary_c', kind: 'sequence', steps: ['primary_k', 'primary_c'] }
	],
	[
		'the Mac Ctrl is the secondary role',
		'macos',
		['+Control', 'k', '-Control', 's'],
		{ trigger: 'seq-secondary_k-s', kind: 'sequence', steps: ['secondary_k', 's'] }
	],
	[
		'Option+K is read by its key, not the ˚ it types',
		'macos',
		['+Alt', '˚|KeyK', '-Alt', 'w'],
		{ trigger: 'seq-alt_k-w', kind: 'sequence', steps: ['alt_k', 'w'] }
	],
	[
		'the layout letter names the key: Ctrl+Z on AZERTY',
		'windows',
		['+Control', 'z|KeyW', '-Control', 'u'],
		{ trigger: 'seq-primary_z-u', kind: 'sequence', steps: ['primary_z', 'u'] }
	],
	[
		'the leader is written as its token',
		'linux',
		['+Alt', ' |Space', '-Alt', 'w', 'v'],
		{ trigger: 'seq-leader-w-v', kind: 'sequence', steps: ['leader', 'w', 'v'] },
		{ leader: 'alt_space' }
	],
	[
		'AltGr is no chord: a bare first key is refused',
		'windows',
		['+AltGraph', '+Control', '+Alt', '€|KeyE', '-Alt', '-Control', '-AltGraph', 'x'],
		{ refusal: 'invalid' }
	],
	[
		'an auto-repeat is ignored',
		'windows',
		['+Control', 'k', 'k|KeyK|repeat', '-Control', 's'],
		{ trigger: 'seq-primary_k-s', kind: 'sequence', steps: ['primary_k', 's'] }
	],
	[
		'Escape cancels the recording',
		'windows',
		['+Control', 'k', '-Control', 'Escape|Escape'],
		{ refusal: 'cancelled' }
	],
	[
		'one chord alone is no trigger',
		'windows',
		['+Control', 'k', '-Control'],
		{ refusal: 'one_step' }
	],
	['nothing pressed is no trigger', 'windows', [], { refusal: 'empty' }],
	[
		'a fifth step is not recorded',
		'linux',
		['+Control', 'k', '-Control', 'a', 'b', 'c', 'd'],
		{ trigger: 'seq-primary_k-a-b-c', kind: 'sequence', steps: ['primary_k', 'a', 'b', 'c'] }
	]
];
for (const [name, platform, script, expected, opts] of cases)
	check(name, () => assert.deepStrictEqual(play(platform, script, opts), expected));

check('an unknown platform and a missing window fail fast', () => {
	assert.throws(() => new Recorder({ platform: 'beos', doubleWindowMs: 300 }));
	assert.throws(() => new Recorder({ platform: 'linux', doubleWindowMs: 0 }));
});

console.log(`shortcut sequence recorder: ${passes} passed, ${failures} failed`);
if (failures > 0) process.exit(1);
