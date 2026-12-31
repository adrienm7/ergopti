// src/recorder.cjs

/**
 * ==============================================================================
 * MODULE: Recorder
 * DESCRIPTION:
 * Runs the checks whose entry is missing or old and writes what each one read.
 *
 * FEATURES & RATIONALE:
 * 1. A check that does not pass has no source in its entry: nothing is kept for it,
 *    and the next record tries it again.
 * 2. An entry made without a trace of every program is `partial`: it selects its check,
 *    and no result is carried from one commit to the next on its word.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnPlan } = require('./command.cjs');
const { isRead, linkedCheckouts } = require('./guard.cjs');
const { NAME } = require('./identity.cjs');
const { hostJobs, runPool } = require('./job_slots.cjs');
const { observe } = require('./observer.cjs');
const Entries = require('./record_entries.cjs');
const { isValid, mayScan, sourceHash } = require('./selection.cjs');

const TIMEOUT_MS = 20 * 60 * 1000;
const DESCRIPTION = `Written by ${NAME} record: the files and folders each check reads, observed by running it. Do not edit by hand.`;

/** Whether an entry still holds in a tree where these places are new. */
function isCurrent(entry, sources, { root, added }) {
	const scans = (place) => sources.some(({ source }) => mayScan(source, path.posix.extname(place)));
	return isValid(entry, sources, { root, expand: (scan) => scan }) && !added.some(scans);
}

/**
 * Records the checks that need it.
 * @param {object} session openSession's.
 * @param {{ids?: string[], all?: boolean, say: (line: string) => void}} options `ids` are
 *   recorded again whatever their entry says.
 * @returns {Promise<string[]>} The checks that did not pass.
 */
async function recordChecks(session, { ids = [], all = false, say }) {
	const { root, configuration, tracked, record, recordFile, sourcesOf } = session;
	const counts = Entries.census(tracked);
	const present = new Set(tracked);
	const named = Entries.byName(tracked);
	const added = Entries.addedPlaces(tracked, record.known, new Set());
	const recorded = configuration.checks.filter((check) => !check.always);
	const isWaiting = (check) =>
		all ||
		ids.includes(check.id) ||
		!isCurrent(record.checks[check.id], sourcesOf(check), { root, added });
	const waiting = recorded.filter(isWaiting);
	say(`${waiting.length} check(s) to observe, ${recorded.length - waiting.length} up to date.`);
	const roots = linkedCheckouts(root);
	const red = [];
	const checks = Object.fromEntries(
		recorded.filter((check) => !waiting.includes(check)).map(({ id }) => [id, record.checks[id]])
	);
	const run = async (check) => {
		const { passed, isWhole, files } = await observe(spawnPlan(check, process.execPath), {
			root,
			roots,
			timeoutMs: TIMEOUT_MS
		});
		if (!passed) red.push(check.id);
		const read = files.filter((file) => present.has(file) && isRead(file));
		const before = isWhole ? [] : (record.checks[check.id]?.scans ?? []);
		const scans = [...new Set([...Entries.readEntries(read, counts), ...before])];
		checks[check.id] = {
			source: passed ? sourceHash(sourcesOf(check)) : null,
			...(isWhole ? {} : { partial: true }),
			scans: Entries.withNames(scans, named)
		};
	};
	await runPool(
		waiting.map((check) => ({ seconds: check.seconds, run: () => run(check) })),
		hostJobs()
	);
	const sorted = Object.fromEntries(Object.entries(checks).sort());
	fs.mkdirSync(path.dirname(recordFile), { recursive: true });
	fs.writeFileSync(
		recordFile,
		Entries.recordText({
			description: DESCRIPTION,
			known: Entries.knownPlaces(tracked),
			checks: sorted
		})
	);
	return red.sort();
}

module.exports = { recordChecks };
