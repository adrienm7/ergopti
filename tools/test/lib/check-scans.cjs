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

const { createHash } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('#paths');

const RECORD = repoPaths.abs('tools', 'data', 'check-scans.json');
// Calls that list a folder rather than open a known file.
const LISTS = /readdirSync|readdir\(|ls-files|'grep'|globSync|opendirSync|os\.walk|rglob|\.glob\(/;

/**
 * The hash an entry is recorded under: the check's own scripts. An edited helper keeps
 * the entries of the checks that load it, up to 24 for one file: they are picked by
 * name for that very push, where the guard refuses any read their entry leaves out.
 * @param {{source: string, depth: number}[]} sources Sources of a check.
 */
function sourceHash(sources) {
	const hash = createHash('sha256');
	for (const { source, depth } of sources) if (depth === 0) hash.update(source);
	return hash.digest('hex').slice(0, 16);
}

/** Whether a source lists folders and names files of an extension. */
function mayScan(text, extension) {
	return LISTS.test(text) && new RegExp(`['"\`.|(\\\\]${extension.slice(1)}\\b`).test(text);
}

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

/** Whether an entry of the record is a folder and an extension, not one file. */
const isPattern = (entry) => path.posix.basename(entry).startsWith('*.');
/** The entry of a check that reads the files of one name in every folder. */
const everywhere = (name) => `**/${name}`;
/** Whether an entry of the record is a file name, in any folder. */
const isName = (entry) => entry.startsWith('**/');

/**
 * What a list of files and folder patterns covers, with the owners of each entry.
 * `*.md` stands for the root alone; any other folder counts with all below it.
 */
class Coverage {
	#owners = new Map();
	#places = new Map();

	/**
	 * Adds one entry of the record.
	 * @param {string} entry A path or folder/*.extension, from a manifest place.
	 * @param {string} [owner] The check that reads it.
	 */
	add(entry, owner) {
		const key = repoPaths.expand(entry);
		if (!this.#owners.has(key)) this.#owners.set(key, new Set());
		this.#owners.get(key).add(owner);
		this.#places.clear();
	}

	/**
	 * The owners of every entry that covers a file, or null when none does.
	 * @param {string} file Repo-relative path.
	 * @returns {Set<string>|null}
	 */
	ownersOf(file) {
		const keys = [file, everywhere(path.posix.basename(file)), ...patternsOver(file)];
		const found = keys.filter((key) => this.#owners.has(key));
		if (found.length === 0) return null;
		return new Set(found.flatMap((key) => [...this.#owners.get(key)]));
	}

	/**
	 * Whether some entry covers a file: ownersOf without the owners, the folders above
	 * the files of one place looked up once.
	 * @param {string} file Repo-relative path.
	 * @returns {boolean}
	 */
	covers(file) {
		if (this.#owners.has(file) || this.#owners.has(everywhere(path.posix.basename(file))))
			return true;
		const place = placeOf(file);
		if (!this.#places.has(place))
			this.#places.set(
				place,
				patternsOver(file).some((key) => this.#owners.has(key))
			);
		return this.#places.get(place);
	}
}

/**
 * The folder patterns that cover a file, the nearest first.
 * @param {string} file Repo-relative path.
 * @returns {string[]}
 */
function patternsOver(file) {
	const extension = path.posix.extname(file);
	if (!extension) return [];
	if (!file.includes('/')) return [`*${extension}`];
	return foldersAbove(file).map((folder) => `${folder}/*${extension}`);
}

/**
 * Every folder above a file, the nearest first, the root left out.
 * @param {string} file Repo-relative path.
 * @returns {string[]}
 */
function foldersAbove(file) {
	const folders = [];
	for (let at = path.posix.dirname(file); at !== '.'; at = path.posix.dirname(at)) folders.push(at);
	return folders;
}

/** Whether an entry still says what its check reads. */
function isValid(entry, sources) {
	return (
		entry !== undefined &&
		entry.source === sourceHash(sources) &&
		entry.scans
			.filter(isPattern)
			.every((scan) =>
				fs.existsSync(path.join(repoPaths.REPO_ROOT, repoPaths.expand(path.posix.dirname(scan))))
			)
	);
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
	isValid(record.checks[check.id], sourcesOf(check));

/** A file's own folder and extension, as the record lists the folders it knew. */
const placeOf = (file) => `${path.posix.dirname(file)}/*${path.posix.extname(file)}`;

/** Every check of a record under the files and folders it reads. */
function readersOf(record) {
	const readers = new Coverage();
	for (const [id, { scans }] of Object.entries(record.checks))
		for (const scan of scans) readers.add(scan, id);
	return readers;
}

let recordedReaders = null;
/**
 * Whether the record says a check reads a file.
 * @param {string} id Check id.
 * @param {string} file Repo-relative path.
 * @returns {boolean}
 */
function isRecordedRead(id, file) {
	recordedReaders ??= readersOf(readRecord());
	return recordedReaders.ownersOf(file)?.has(id) === true;
}

let recorded = null;
/**
 * A selection over one record. The planner asks about one file at a time, thousands
 * of times in its own test, so each check's sources are read and judged once.
 * @param {ReturnType<typeof readRecord>} record
 * @returns {(checks: object[], files: string[], sourcesOf: Function) => string[]}
 */
function createSelection(record) {
	const readers = readersOf(record);
	const known = new Set(record.known.map((place) => repoPaths.expand(place)));

	const judged = new Map();
	const judge = (check, sourcesOf) => {
		if (!judged.has(check.id)) {
			const sources = sourcesOf(check);
			const text = sources.map(({ source }) => source).join('\n');
			const byExtension = new Map();
			judged.set(check.id, {
				valid: isValid(record.checks[check.id], sources),
				mayScan: (extension) => {
					if (!byExtension.has(extension)) byExtension.set(extension, mayScan(text, extension));
					return byExtension.get(extension);
				}
			});
		}
		return judged.get(check.id);
	};

	return (checks, files, sourcesOf) => {
		const reading = new Set();
		const extensions = new Set();
		const unseen = new Set();
		for (const file of files) {
			for (const id of readers.ownersOf(file) ?? []) reading.add(id);
			const extension = path.posix.extname(file);
			if (!extension) continue;
			extensions.add(extension);
			if (!known.has(placeOf(file))) unseen.add(extension);
		}
		return checks
			.filter((check) => {
				if (reading.has(check.id)) return true;
				const { valid, mayScan: may } = judge(check, sourcesOf);
				return [...(valid ? unseen : extensions)].some(may);
			})
			.map((check) => check.id);
	};
}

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
