// tools/lib/quiet-mac.cjs

/**
 * ==============================================================================
 * MODULE: Quiet Mac
 * DESCRIPTION:
 * Waits for a Mac to have a core to spare, and tells how that went.
 *
 * ROOT CAUSES:
 * 1. A simulator goes on for minutes after it says it has started. In run
 *    52839650263 the wait ended at its limit with 283 programs waiting for a core,
 *    and said « calm »: the figures of that Mac were read as those of a quiet one.
 * ==============================================================================
 */

'use strict';

/**
 * Waits until fewer programs want a core than there are, or until the longest wait is over.
 * @param {object} mac What is waited for.
 * @param {number} mac.longest The longest wait, in milliseconds.
 * @param {number} mac.every How often the load is asked, in milliseconds.
 * @param {number} mac.cores How many cores there are.
 * @param {() => number} mac.load How many programs want a core.
 * @param {(milliseconds: number) => Promise<void>} mac.wait Lets this time pass.
 * @returns {Promise<number[]>} The load each time it was asked, the last one last.
 */
async function quiet({ longest, every, cores, load, wait }) {
	const loads = [load()];
	while (loads.at(-1) > cores && loads.length * every <= longest) {
		await wait(every);
		loads.push(load());
	}
	return loads;
}

/**
 * Tells how a wait went.
 * @param {number[]} loads What quiet() gave.
 * @param {number} every How often the load was asked, in milliseconds.
 * @param {number} cores How many cores there are.
 * @returns {string} One line: whether the Mac became calm, and its load minute after minute.
 */
function quietOf(loads, every, cores) {
	const minute = Math.round(60_000 / every);
	const course = loads.filter((_, i) => i % minute === 0 || i === loads.length - 1);
	const seconds = Math.round(((loads.length - 1) * every) / 1000);
	const isCalm = loads.at(-1) <= cores;
	const loaded = course.map((load) => load.toFixed(1)).join(', ');
	return `${isCalm ? 'calm' : 'the Mac is still busy'} after ${seconds} s, load ${loaded} for ${cores} cores`;
}

/** The services of a simulator that no test needs: the one that looks at its photos took more than a core of an Intel Mac. */
const IDLE = /\S*\.mediaanalysisd\b\S*$/;

/** Those of them a simulator runs, from « launchctl list ». */
const idleOf = (list) => list.split('\n').flatMap((line) => IDLE.exec(line)?.[0] ?? []);

/** Where the programs of a simulator are, on the Mac that runs it. */
const SIMULATED = '/CoreSimulator/';

/**
 * Names the busiest programs, and which of them are those of the simulator.
 * @param {string} list What « ps -Aro pcpu,rss,comm » wrote, the busiest first.
 * @param {number} most How many lines are given, with the one that names the columns.
 */
const busiestOf = (list, most) =>
	list
		.split('\n')
		.slice(0, most)
		.map((line) => {
			const [, figures, path] = /^(\s*\S+\s+\S+\s+)(\/.*)$/.exec(line) ?? [];
			if (!path) return line;
			return `${figures}${path.split('/').at(-1)}${path.includes(SIMULATED) ? ', of the simulator' : ''}`;
		})
		.join('\n');

module.exports = Object.freeze({ busiestOf, idleOf, quiet, quietOf });
