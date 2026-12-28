// apps/ergoptia/src/android/tools/measure-frames.cjs

/**
 * ==============================================================================
 * MODULE: Android Keyboard Frames And Memory
 * DESCRIPTION:
 * On a running Android, types a sentence several times and reads what the system
 * itself counted: the frames the keyboard drew and what its main thread took for
 * each, its memory while shown, hidden and once Android asked for some, and the
 * processor it uses while nobody looks.
 *
 * FEATURES & RATIONALE:
 * 1. bench.cjs counts bytes on a computer; only a real Android draws real frames.
 * 2. An emulated phone draws without a graphics processor: the time given is that of
 *    the main thread, before the drawing itself, and it still only compares versions.
 * 3. No time is judged. What fails is a keyboard that works while it is hidden.
 *
 * USAGE:  node {ergoptia.android}/tools/measure-frames.cjs   (after build-probe.cjs)
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const Phone = require('./phone.cjs');
const { start, type } = require('./type-on-systems.cjs');
const { APP, OUT, shell, sleep } = Phone;

const RESULT = path.join(OUT, 'frames');
const ROUNDS = 5;
const NANOSECONDS = 1e6;
const PERCENT = 100;
/** How long the hidden keyboard is watched, after the time it takes to put its things away. */
const PUT_AWAY_MS = 5000;
const WATCHED_MS = 20000;
/** The processor time a hidden keyboard may take in that while: a tick or two of the system's own questions. */
const HIDDEN_MOST_MS = 200;
/** The unit of /proc: Android counts a hundred ticks a second. */
const TICK_MS = 10;

/**
 * What the main thread took for each frame, from the table of « dumpsys gfxinfo … framestats ».
 * @param {string} text What the command printed.
 * @returns {number[]} Milliseconds, one for each whole frame.
 */
function frameTimes(text) {
	const times = [];
	let head = null;
	for (const line of text.split('\n').map((l) => l.trim())) {
		if (line.startsWith('Flags,')) head = line.split(',');
		else if (head && /^\d+(?:,-?\d+)+,?$/.test(line)) {
			const row = Object.fromEntries(line.split(',').map((v, i) => [head[i], Number(v)]));
			// A frame with a flag is the first of a window or was left out: Android says not to count it.
			if (row.Flags !== 0) continue;
			times.push((row.SyncQueued - row.HandleInputStart) / NANOSECONDS);
		} else if (line === '') continue;
		else if (line !== '---PROFILEDATA---') head = null;
	}
	return times;
}

/** The median, the 95th percentile and the worst of some values. */
function spread(values) {
	const sorted = [...values].sort((a, b) => a - b);
	const at = (share) => sorted[Math.floor(((sorted.length - 1) * share) / PERCENT)];
	return { median: at(50), high: at(95), most: at(PERCENT) };
}

/**
 * The memory of a process, from « dumpsys meminfo ».
 * @param {string} text What the command printed.
 * @returns {number} Kibibytes, shared pages counted for their part.
 */
function memoryOf(text) {
	const found = /TOTAL PSS:\s*(\d+)/.exec(text) ?? /^\s*TOTAL\s+(\d+)/m.exec(text);
	if (!found) throw new Error(`dumpsys meminfo said: ${text.slice(0, 500)}`);
	return Number(found[1]);
}

/** The processor time of a process so far, from its line in /proc. */
function processorOf(stat) {
	// The name of the process may hold spaces: the fields are counted after it.
	const fields = stat.slice(stat.lastIndexOf(')') + 2).split(' ');
	return (Number(fields[11]) + Number(fields[12])) * TICK_MS;
}

const memory = () => memoryOf(shell('dumpsys', 'meminfo', APP));
const processor = () =>
	processorOf(shell('cat', `/proc/${shell('pidof', APP).trim().split(/\s+/)[0]}/stat`));

function main() {
	fs.rmSync(RESULT, { recursive: true, force: true });
	fs.mkdirSync(RESULT, { recursive: true });
	const state = start(() => Phone.install('test.apk'), RESULT);
	// The first sentence loads what the next ones reuse.
	const letters = [...'bonjour la '];
	type(state, letters);
	const times = [];
	for (let i = 0; i < ROUNDS; i++) {
		shell('dumpsys', 'gfxinfo', APP, 'reset');
		type(state, letters);
		const text = shell('dumpsys', 'gfxinfo', APP, 'framestats');
		fs.writeFileSync(path.join(RESULT, `frames-${i}.txt`), text);
		times.push(...frameTimes(text));
	}
	if (times.length === 0) throw new Error('Android counted no frame of the keyboard');
	const shown = memory();
	shell('input', 'keyevent', 'KEYCODE_HOME');
	sleep(PUT_AWAY_MS);
	const before = processor();
	sleep(WATCHED_MS);
	const hidden = { processorMs: processor() - before, memory: memory() };
	let given = 'refused by this Android';
	try {
		// Android counts the keyboard in use among what is in front, even hidden: it refuses the levels of the background.
		shell('am', 'send-trim-memory', APP, 'RUNNING_CRITICAL');
		sleep(Phone.WAIT_MS);
		given = memory();
	} catch (error) {
		console.log(error.message);
	}
	const result = {
		api: Number(shell('getprop', 'ro.build.version.sdk')),
		framesPerKey: times.length / (ROUNDS * letters.length),
		mainThreadMs: spread(times),
		memoryKiB: { shown, hidden: hidden.memory, afterTrim: given },
		processorWhileHiddenMs: hidden.processorMs
	};
	fs.writeFileSync(path.join(RESULT, 'result.json'), `${JSON.stringify(result, null, '\t')}\n`);
	console.log(JSON.stringify(result, null, 2));
	if (hidden.processorMs > HIDDEN_MOST_MS)
		throw new Error(`hidden for ${WATCHED_MS} ms, it worked for ${hidden.processorMs} ms`);
}

if (require.main === module) main();

module.exports = Object.freeze({ frameTimes, memoryOf, processorOf, spread });
