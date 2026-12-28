// tools/test/lib/static-gates.cjs

/**
 * ==============================================================================
 * MODULE: Static Gates First
 * DESCRIPTION:
 * Runs the part of a change's gates that only reads the tree before the others,
 * and stops on its red: a file in the wrong folder once showed after 50 minutes,
 * behind every other gate (2026-12-24).
 * ==============================================================================
 */

'use strict';

// The gates that only read text and end within seconds.
const WHOLE_GATES = ['format', 'ahk-encoding'];
// The Lua suites, and their tests that read the sources and start nothing.
const LUA_GATES = ['hs', 'linux'];
const isStaticTest = (file) => file.includes('/tests/meta/');

/**
 * What of the selected gates only reads the tree.
 * @param {Map<string, object>} gates Selected gates.
 * @param {string[]} always The JS checks every change runs.
 * @returns {Map<string, object>}
 */
function staticPart(gates, always) {
	const part = new Map();
	for (const gate of WHOLE_GATES) if (gates.has(gate)) part.set(gate, gates.get(gate));
	const js = ['js', 'cross-cutting'].find((gate) => gates.has(gate));
	if (js && (js === 'cross-cutting' || Array.isArray(gates.get(js).checks)))
		part.set(js, { ...gates.get(js), checks: always });
	for (const gate of LUA_GATES) {
		const files = gates.get(gate)?.files?.filter(isStaticTest) ?? [];
		if (files.length > 0) part.set(gate, { ...gates.get(gate), files });
	}
	return part;
}

/**
 * Releases what a run holds once it is over, whether it answers at once, later, or fails.
 * @template T
 * @param {() => T} run
 * @param {() => void} release
 * @returns {T}
 */
function thenRelease(run, release) {
	let outcome;
	try {
		outcome = run();
		return outcome instanceof Promise ? outcome.finally(release) : outcome;
	} finally {
		if (!(outcome instanceof Promise)) release();
	}
}

/**
 * Runs the static part, then everything. What the first run proves is evidence of the
 * commit, so the second does not repeat it.
 * @param {Map<string, object>} gates Selected gates.
 * @param {object} options
 * @param {boolean} options.isKept Whether evidence is kept; without it, both runs would do
 *   the same work.
 * @param {string[]} options.always The JS checks every change runs.
 * @param {(gates: Map<string, object>) => number|Promise<number>} options.run
 * @returns {number|Promise<number>} Exit status.
 */
function runStaticFirst(gates, { isKept, always, run }) {
	const first = isKept ? staticPart(gates, always) : new Map();
	if (first.size === 0) return run(gates);
	console.log('verify-change: what only reads the tree runs first, and stops the push alone.');
	const then = (code) => (code === 0 ? run(gates) : code);
	const outcome = run(first);
	return outcome instanceof Promise ? outcome.then(then) : then(outcome);
}

module.exports = { runStaticFirst, staticPart, thenRelease };
