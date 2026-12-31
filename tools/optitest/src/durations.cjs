// src/durations.cjs

/**
 * ==============================================================================
 * MODULE: Durations And Lots
 * DESCRIPTION:
 * Keeps how long each check takes, and shares checks between several machines so that
 * all end at about the same time.
 *
 * FEATURES & RATIONALE:
 * 1. The file of durations is written on demand and committed: every machine of one CI
 *    run must cut the same lots, and a clock differs from one to the next.
 * 2. The longest goes first to the emptiest lot. Equal ones go by their name, so the
 *    order of the configuration changes no lot.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

const JOURNAL = 'timings.ndjson';
const MS = 1000;

/** Seconds, to the tenth, and never zero: a lot of nothing would take every check. */
const rounded = (ms) => Math.max(0.1, Math.round(ms / 100) / 10);

/**
 * The longest time each check took to pass, among the journals below some folders.
 * @param {string[]} folders
 * @returns {Record<string, number>} Seconds by check.
 */
function durationsIn(folders) {
	const longest = new Map();
	for (const folder of folders)
		for (const entry of fs.readdirSync(folder, { recursive: true, withFileTypes: true })) {
			if (entry.name !== JOURNAL) continue;
			const lines = fs.readFileSync(path.join(entry.parentPath, entry.name), 'utf8').split('\n');
			for (const row of lines.filter(Boolean).map((line) => JSON.parse(line)))
				if (row.type === 'result' && row.status === 'PASS')
					longest.set(
						row.check_id,
						Math.max(longest.get(row.check_id) ?? row.duration_ms, row.duration_ms)
					);
		}
	return Object.fromEntries([...longest].map(([id, ms]) => [id, rounded(ms)]));
}

/** The text of the file: one check a line, by name. */
const durationsText = (seconds) =>
	`${JSON.stringify(Object.fromEntries(Object.entries(seconds).sort()), null, '\t')}\n`;

/**
 * Shares checks between lots.
 * @param {{id: string, seconds: number}[]} checks
 * @param {number} count How many lots.
 * @returns {{seconds: number, ids: string[]}[]}
 */
function lotsOf(checks, count) {
	const lots = Array.from({ length: count }, () => ({ seconds: 0, ids: [] }));
	// By name first: sorting by time keeps the order of equal ones.
	const byName = checks.map(({ id, seconds }) => [id, seconds]).sort();
	for (const [id, seconds] of byName.sort(([, a], [, b]) => b - a)) {
		const emptiest = lots.reduce((best, lot) => (lot.seconds < best.seconds ? lot : best));
		emptiest.ids.push(id);
		emptiest.seconds = Math.round((emptiest.seconds + seconds) * MS) / MS;
	}
	return lots;
}

module.exports = { durationsIn, durationsText, lotsOf };
