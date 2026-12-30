// tools/test/lib/check-scans.cjs

/**
 * ==============================================================================
 * MODULE: Files The JS Checks Read
 * DESCRIPTION:
 * Says which JS checks read a file although their source does not name it: they
 * read its whole folder, or load it through a module. The selection by name never
 * picked them: on 2026-12-23 a new .ahk file with a typed delay passed two
 * pre-push hooks and turned dev red, and so did a page of a small folder the next day.
 *
 * FEATURES & RATIONALE:
 * 1. Observed, not listed by hand: record-check-scans.cjs runs each check under
 *    strace and keeps every file it read, whatever program read it, as a folder
 *    and an extension when it read most of it, by its own path otherwise.
 * 2. Never trusted alone once stale: an entry is complete for the very source it
 *    was recorded from and while its folders exist. A check without a valid entry
 *    is judged by its source as well (it lists folders and names the extension),
 *    which picks too many checks rather than too few.
 * 3. A file of a folder or a kind that did not exist then is judged by the sources
 *    as well: the record also lists the folders it knew, by extension.
 * 4. A check that reads nearly every file of one name (each module.json, wherever it
 *    is) holds the name alone: the next module's file is one it will read as well.
 * 5. An omission is refused: lib/read-guard.cjs fails a check that opens a file
 *    no selection would run it for.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const repoPaths = require('#paths');
const Entries = require('../../optitest/src/coverage.cjs');
const Selection = require('../../optitest/src/selection.cjs');

const { everywhere, foldersAbove, isName, isPattern, placeOf } = Entries;
const { mayScan, sourceHash } = Selection;
const REPOSITORY = { root: repoPaths.REPO_ROOT, expand: repoPaths.expand };

const RECORD = repoPaths.abs('tools', 'data', 'check-scans.json');
/**
 * What was recorded: the entries by check id, and the folders that existed.
 * Empty when nothing was recorded, as in a scratch copy of the planner.
 * @returns {{checks: object, known: string[]}}
 */
function readRecord() {
	return fs.existsSync(RECORD)
		? JSON.parse(fs.readFileSync(RECORD, 'utf8'))
		: { checks: {}, known: [] };
}

/** The files and folders of a record, whose entries start at a place of the manifest. */
class Coverage extends Entries.Coverage {
	constructor() {
		super(repoPaths.expand);
	}
}

/**
 * Whether the record still says what a check reads. A stale check is picked by its
 * source, for more files than it scans.
 * @param {object} check Inventory check.
 * @param {(check: object) => {source: string, depth: number}[]} sourcesOf Sources of a check.
 * @param {ReturnType<typeof readRecord>} [record]
 * @returns {boolean}
 */
const isRecorded = (check, sourcesOf, record = readRecord()) =>
	Selection.isValid(record.checks[check.id], sourcesOf(check), REPOSITORY);

let recordedReaders = null;
/**
 * Whether the record says a check reads a file.
 * @param {string} id Check id.
 * @param {string} file Repo-relative path.
 * @returns {boolean}
 */
function isRecordedRead(id, file) {
	recordedReaders ??= Selection.readersOf(readRecord(), repoPaths.expand);
	return recordedReaders.ownersOf(file)?.has(id) === true;
}

let recorded = null;
/** A selection over one record, with the places of the manifest (selection.cjs). */
const createSelection = (record) => Selection.createSelection(record, REPOSITORY);

/**
 * The checks that read some of the files without naming them.
 * @param {object[]} checks Inventory checks.
 * @param {string[]} files Repo-relative paths, new ones included.
 * @param {(check: object) => {source: string, depth: number}[]} sourcesOf Sources of a check.
 * @returns {string[]} Check ids, in the order given.
 */
function checksScanning(checks, files, sourcesOf) {
	recorded ??= createSelection(readRecord());
	return recorded(checks, files, sourcesOf);
}

module.exports = {
	Coverage,
	RECORD,
	checksScanning,
	createSelection,
	everywhere,
	foldersAbove,
	isName,
	isPattern,
	isRecorded,
	isRecordedRead,
	mayScan,
	placeOf,
	readRecord,
	sourceHash
};
