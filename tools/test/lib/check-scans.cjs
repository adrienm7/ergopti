// tools/test/lib/check-scans.cjs

/**
 * ==============================================================================
 * MODULE: Folders The JS Checks Scan
 * DESCRIPTION:
 * Says which JS checks read a file because they read its whole folder. Such a
 * check names no file, so the selection by name never picked it: on 2026-12-23 a
 * new .ahk file with a typed delay passed two pre-push hooks and turned dev red.
 *
 * FEATURES & RATIONALE:
 * 1. Observed, not listed by hand: record-check-scans.cjs runs each check under
 *    strace and keeps the folders whose files it read, by extension, whatever
 *    program read them. A new file of such a folder is one more it will read.
 * 2. Never trusted once stale: an entry counts for the very source it was recorded
 *    from and while its folders exist. A check without a valid entry is judged by
 *    its source (it lists folders and names the extension), which picks too many
 *    checks rather than too few.
 * 3. A file of a place or a kind that did not exist then is judged by the sources
 *    as well: the record also lists the folders no check scans.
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
 * The hash an entry is recorded under: the check's own scripts and those of its
 * modules that list folders. A change to another helper moves no scan.
 * @param {{source: string, depth: number}[]} sources Sources of a check.
 */
function sourceHash(sources) {
	const hash = createHash('sha256');
	for (const { source, depth } of sources)
		if (depth === 0 || LISTS.test(source)) hash.update(source);
	return hash.digest('hex').slice(0, 16);
}

/** Whether a source lists folders and names files of an extension. */
function mayScan(text, extension) {
	return LISTS.test(text) && new RegExp(`['"\`.|(\\\\]${extension.slice(1)}\\b`).test(text);
}

/**
 * What was recorded: the entries by check id, and the folders no check scans.
 * Empty when nothing was recorded, as in a scratch copy of the planner.
 * @returns {{checks: object, unscanned: string[]}}
 */
function readRecord() {
	return fs.existsSync(RECORD)
		? JSON.parse(fs.readFileSync(RECORD, 'utf8'))
		: { checks: {}, unscanned: [] };
}

/**
 * A pattern folder/*.extension as a test on files; `*.md` stands for the root alone.
 * @param {string} pattern
 * @returns {(file: string) => boolean}
 */
function covering(pattern) {
	const extension = path.posix.basename(pattern).slice(1);
	const folder = path.posix.dirname(pattern);
	const prefix = folder === '.' ? null : `${repoPaths.expand(folder)}/`;
	return (file) =>
		path.posix.extname(file) === extension &&
		(prefix === null ? !file.includes('/') : file.startsWith(prefix));
}

/** Whether an entry still says what its check reads. */
function isValid(entry, sources) {
	return (
		entry !== undefined &&
		entry.source === sourceHash(sources) &&
		entry.scans.every((scan) =>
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

let recorded = null;
/**
 * A selection over one record. The planner asks about one file at a time, thousands
 * of times in its own test, so each check's sources are read and judged once.
 * @param {ReturnType<typeof readRecord>} record
 * @returns {(checks: object[], files: string[], sourcesOf: Function) => string[]}
 */
function createSelection(record) {
	// Folders by extension, each with the checks that scan it.
	const folders = new Map();
	const add = (pattern, id) => {
		const extension = path.posix.basename(pattern).slice(1);
		if (!folders.has(extension)) folders.set(extension, []);
		folders.get(extension).push({ covers: covering(pattern), id });
	};
	for (const [id, { scans }] of Object.entries(record.checks))
		for (const scan of scans) add(scan, id);
	for (const pattern of record.unscanned) add(pattern, null);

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
		const scanning = new Set();
		const extensions = new Set();
		const unseen = new Set();
		for (const file of files) {
			const extension = path.posix.extname(file);
			if (!extension) continue;
			extensions.add(extension);
			const hits = (folders.get(extension) ?? []).filter(({ covers }) => covers(file));
			for (const { id } of hits) scanning.add(id);
			if (hits.length === 0) unseen.add(extension);
		}
		return checks
			.filter((check) => {
				const { valid, mayScan: may } = judge(check, sourcesOf);
				return (valid && scanning.has(check.id)) || [...(valid ? unseen : extensions)].some(may);
			})
			.map((check) => check.id);
	};
}

/**
 * The checks that read some of the files by scanning their folder.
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
	RECORD,
	checksScanning,
	covering,
	createSelection,
	isRecorded,
	readRecord,
	sourceHash
};
