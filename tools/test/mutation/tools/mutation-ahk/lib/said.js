// tools/test/mutation/tools/mutation-ahk/lib/said.js

/**
 * ==============================================================================
 * MODULE: What The Lane Prints
 * DESCRIPTION:
 * Runs some work and keeps the lines it logs, which are the lane's report.
 * ==============================================================================
 */

/**
 * @param {() => Promise<T>|T} work
 * @returns {Promise<{lines: string[], value: T}>} Its lines, and what it returned.
 * @template T
 */
export async function saying(work) {
	const lines = [];
	const { log } = console;
	console.log = (line) => lines.push(line);
	try {
		const value = await work();
		return { lines, value };
	} finally {
		console.log = log;
	}
}
