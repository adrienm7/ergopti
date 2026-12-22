// tools/test/update-unit-durations.cjs

/**
 * ==============================================================================
 * MODULE: Unit Durations Updater
 * DESCRIPTION:
 * Rewrites unit-durations.json from measured runs: the timing journals of the
 * JS suite (timings.ndjson) and the logs of the Lua suites (their
 * "# lua_timing" lines).
 *
 * USAGE:
 *     node <this file> <file or folder>...
 *
 * A suite absent from the given runs keeps its current entries. The runs of a
 * suite must cover it whole, or its other slow units would be forgotten.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { DURATIONS_FILE } = require('./lib/unit-durations.cjs');

// Below this a unit's place in the queue changes nothing measurable.
const SLOW_SECONDS = 3;
const LUA_TIMING = '# lua_timing ';

/** Lists the files below the given paths. */
function filesBelow(target) {
	if (!fs.statSync(target).isDirectory()) return [target];
	return fs
		.readdirSync(target, { recursive: true, withFileTypes: true })
		.filter((entry) => entry.isFile())
		.map((entry) => path.join(entry.parentPath, entry.name));
}

/**
 * Reads the unit durations a set of runs measured.
 * @param {string[]} targets Files and folders.
 * @returns {Record<string, Map<string, number>>} Seconds per unit and suite.
 */
function measuredDurations(targets) {
	const suites = { js: new Map(), macos: new Map(), linux: new Map() };
	for (const file of targets.flatMap(filesBelow))
		for (const line of fs.readFileSync(file, 'utf8').split('\n')) {
			const lua = line.startsWith(LUA_TIMING);
			if (!lua && !(file.endsWith('.ndjson') && line.trim())) continue;
			const row = JSON.parse(lua ? line.slice(LUA_TIMING.length) : line);
			if (lua && row.kind === 'module') suites[row.driver].set(row.name, row.elapsed_ms / 1000);
			if (!lua && row.type === 'result') suites.js.set(row.check_id, row.duration_ms / 1000);
		}
	return suites;
}

/**
 * Reduces measured durations to one table entry.
 * @param {Map<string, number>} durations Seconds per unit.
 * @returns {{typical: number, slow: Record<string, number>}}
 */
function tableEntry(durations) {
	const slow = [...durations].filter(([, seconds]) => seconds >= SLOW_SECONDS);
	const rest = [...durations.values()].filter((seconds) => seconds < SLOW_SECONDS);
	const mean = rest.reduce((total, seconds) => total + seconds, 0) / Math.max(1, rest.length);
	return {
		typical: Math.round(mean * 1000) / 1000,
		slow: Object.fromEntries(
			slow
				.sort((a, b) => b[1] - a[1] || (a[0] < b[0] ? -1 : 1))
				.map(([unit, seconds]) => [unit, Math.round(seconds)])
		)
	};
}

function main(targets) {
	if (targets.length === 0)
		throw new Error('Usage: node update-unit-durations.cjs <file or folder>...');
	const table = JSON.parse(fs.readFileSync(DURATIONS_FILE, 'utf8'));
	for (const [suite, durations] of Object.entries(measuredDurations(targets))) {
		if (durations.size === 0) continue;
		table[suite] = tableEntry(durations);
		console.log(
			`${suite}: ${durations.size} units measured, ${Object.keys(table[suite].slow).length} slow`
		);
	}
	const temporary = `${DURATIONS_FILE}.${process.pid}.tmp`;
	fs.writeFileSync(temporary, `${JSON.stringify(table, null, '\t')}\n`, 'utf8');
	fs.renameSync(temporary, DURATIONS_FILE);
}

main(process.argv.slice(2));
