// tools/lib/ios-memory.cjs

/**
 * ==============================================================================
 * MODULE: Memory Of The iOS Keyboard
 * DESCRIPTION:
 * Says what the keyboard of a simulator holds in memory, as iOS counts it before it
 * ends a keyboard that holds too much. A simulator's programs are programs of the
 * Mac, whose own tools measure them.
 *
 * ROOT CAUSES:
 * 1. A keyboard that iOS makes and never shows stays in memory: one in run
 *    52869361115, six in run 52869358985, one for each opening that was lost. The
 *    count alone does not say who holds it, and the Mac is gone when it is read.
 * ==============================================================================
 */

'use strict';

/** The objects whose number tells how many keyboards are alive. */
const OURS = /KeyboardViewController|KeyboardView|WordService/;
const ENGINES = /^\s*(\d+)\s.*\sWordService\s/m;
const CONTROLLER = 'KeyboardViewController';
const ADDRESS = /^(0x[0-9a-f]+): /gm;

/** What holds each controller that is alive, from the objects that hold it up to the roots of the program. */
function holdersOf(pid, run) {
	const found = run('sudo', 'heap', '-addresses', CONTROLLER, pid);
	return [...found.matchAll(ADDRESS)].map(([, address]) => {
		try {
			return run('sudo', 'leaks', `--traceTree=${address}`, pid);
		} catch (error) {
			// It ends with an error once it found any leak, after it said everything.
			return error.stdout || `not known: ${error.message}`;
		}
	});
}

/**
 * Measures the keyboard that is running.
 * @param {string} moment What had just happened.
 * @param {{run: (...args: string[]) => string, keep: (name: string, text: string) => void, say: (text: string) => void}} by
 *   Runs a program and gives what it wrote, keeps a text under a name, and writes in the log of the job.
 * @returns {number} How many word services are alive: one for the keyboard open now, or none.
 */
function memoryOf(moment, { run, keep, say }) {
	const pid = run('pgrep', '-n', '-f', 'Keyboard.appex/Keyboard').trim();
	const report = run('sudo', 'footprint', '-p', pid);
	keep(`memory-${moment}`, report);
	const lines = report.split('\n').filter((line) => line.includes('phys_footprint'));
	say(`memory ${moment}: ${lines.map((line) => line.trim()).join(', ')}`);
	// Which objects are alive: a keyboard closed long ago should not be.
	const heap = run('sudo', 'heap', '-s', pid);
	keep(`heap-${moment}`, heap);
	say(
		heap
			.split('\n')
			.filter((line) => OURS.test(line))
			.join('\n')
	);
	const engines = Number(ENGINES.exec(heap)?.[1] ?? 0);
	if (engines > 1) keep(`holders-${moment}`, holdersOf(pid, run).join('\n'));
	return engines;
}

module.exports = Object.freeze({ memoryOf });
