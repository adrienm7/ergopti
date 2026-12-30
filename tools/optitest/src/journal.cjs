// src/journal.cjs

/**
 * ==============================================================================
 * MODULE: Journal Of A Run
 * DESCRIPTION:
 * Writes what each check of a run did, as it happens, and keeps the whole output of
 * the red ones.
 *
 * FEATURES & RATIONALE:
 * 1. A row is on the disk before the run goes on: a run killed in the middle still
 *    says what it did, and which check it was at.
 * 2. The output of a red is kept beside the journal, never in it: the rows can be sent
 *    anywhere, and the console shows only both ends of a long output.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

const SCHEMA_VERSION = 1;
const JOURNAL = 'timings.ndjson';
const STREAMS = ['stdout', 'stderr'];
const OWNER_ONLY = { mode: 0o600 };

/** How the process of a check ended, as every record tells it. */
const endOf = ({ status, signal, errorCode }) => ({
	exit_code: status,
	signal,
	error_code: errorCode
});

/** What names a check in a record. */
const nameOf = ({ check, ordinal }) => ({
	ordinal,
	check_id: check.id,
	global_ordinal: check.ordinal,
	name: check.name
});

/**
 * Opens the journal of a run.
 * @param {string} folder Folder of this run alone.
 * @param {object} header What the first row tells of the run.
 * @returns {{file: string, started: (check: object, ordinal: number) => void, ended: (result: object) => void, completed: (results: object[], durationMs: number, childMs: number) => void, keep: (result: object, captureBytes: number) => string}}
 */
function openJournal(folder, header) {
	const file = path.join(folder, JOURNAL);
	const write = (row) => fs.appendFileSync(file, `${JSON.stringify(row)}\n`, OWNER_ONLY);
	write({ type: 'suite', schema_version: SCHEMA_VERSION, ...header });
	return {
		file,
		started: (check, ordinal) => write({ type: 'start', ...nameOf({ check, ordinal }) }),
		ended: (result) =>
			write({
				type: 'result',
				...nameOf(result),
				reproduce: result.check.repro,
				status: result.isGreen ? 'PASS' : 'FAIL',
				...endOf(result),
				duration_ms: result.durationMs
			}),
		completed(results, durationMs, childMs) {
			const failed = results.filter((result) => !result.isGreen).length;
			write({
				type: 'complete',
				executed_count: results.length,
				passed: results.length - failed,
				failed,
				child_duration_ms: childMs,
				duration_ms: durationMs
			});
		},
		keep: (result, captureBytes) => keepOutput(folder, result, captureBytes)
	};
}

/**
 * Keeps the whole output of a red check, its receipt last: a write that failed leaves
 * no receipt, so nobody takes half an output for the whole.
 * @param {string} folder Folder of the run.
 * @param {object} result The red check and what it wrote.
 * @param {number} captureBytes Most bytes the runner holds of one stream.
 * @returns {string} The folder that holds them.
 */
function keepOutput(folder, result, captureBytes) {
	const own = path.join(folder, 'failures', result.check.id);
	fs.mkdirSync(own, { recursive: true, mode: 0o700 });
	const once = { ...OWNER_ONLY, flag: 'wx' };
	const streams = {};
	for (const stream of STREAMS) {
		const file = `${stream}.txt`;
		fs.writeFileSync(path.join(own, file), result[stream], once);
		streams[stream] = { file, captured_utf8_bytes: Buffer.byteLength(result[stream]) };
	}
	const receipt = {
		schema_version: SCHEMA_VERSION,
		...nameOf(result),
		reproduce: result.check.repro,
		status: 'FAIL',
		...endOf(result),
		capture: {
			encoding: 'utf8',
			max_buffer_bytes: captureBytes,
			spawn_error: result.errorCode !== null || result.isRefusedStart,
			spawn_threw: result.isRefusedStart,
			child_output_completeness: 'unknown',
			...streams
		}
	};
	fs.writeFileSync(path.join(own, 'receipt.json'), `${JSON.stringify(receipt)}\n`, once);
	return own;
}

module.exports = { openJournal };
