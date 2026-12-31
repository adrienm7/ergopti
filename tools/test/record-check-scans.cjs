// tools/test/record-check-scans.cjs

/**
 * ==============================================================================
 * MODULE: Recorder Of The Files The JS Checks Read
 * DESCRIPTION:
 * Runs the JS checks whose entry in check-scans.json is missing or stale and writes
 * every repository file each one reads. lib/read-guard.cjs refuses a check that
 * opens a file its entry and its source leave out, and names this command.
 *
 * FEATURES & RATIONALE:
 * 1. A folder stands for its files of one extension once the check read three in
 *    four of them, the highest such folder; every other file keeps its own path. A
 *    minimum of five files, until 2026-12-24, left whole small folders out.
 * 2. Under strace on Linux, which sees every program. Elsewhere, and for a check
 *    that fails under strace, Node's own reads (optitest's read_watch.cjs) beside what the
 *    entry before held, so another OS can record a check it edits.
 *
 * USAGE:
 *     npm run record:check-scans                 the new and edited checks, and those that
 *                                                may read a folder added since
 *     npm run record:check-scans -- <id> [<id>]  these too, what the guard asks for
 *     npm run record:check-scans -- --all
 *     npm run record:check-scans -- --moved-since=<commit>
 *                                                after a move: a folder that holds only
 *                                                files renamed since is not a new one
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('#paths');
const { cliOption } = require('../lib/host/cli-option.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const Scans = require('./lib/check-scans.cjs');
const Guard = require('./lib/read-guard.cjs');
const { loadInventory } = require('./lib/change-features.cjs');
const { checkSources } = require('./lib/check-sources.cjs');
const Modules = require('./lib/module-reads.cjs');
const { observe } = require('../optitest/src/observer.cjs');
const Entries = require('../optitest/src/record_entries.cjs');
const Trace = require('../optitest/src/strace_reads.cjs');

const { byName, census, recordText } = Entries;
const ROOT = repoPaths.REPO_ROOT;
// A check that runs longer is judged by its source beside what it read.
// The installer sandboxes need ten minutes under strace.
const TIMEOUT_MS = 20 * 60 * 1000;

/** A path from the manifest's most precise place, so that a moved tree keeps its entries. */
function fromPlace(pattern) {
	const place = Object.keys(repoPaths.ids)
		.map((id) => [id, repoPaths.rel(id)])
		.filter(([, folder]) => pattern.startsWith(`${folder}/`))
		.sort((one, other) => other[1].length - one[1].length)[0];
	return place ? `{${place[0]}}${pattern.slice(place[1].length)}` : pattern;
}

/** The same functions, with the places of the manifest instead of whole paths. */
const readEntries = (read, all) => Entries.readEntries(read, all, fromPlace);
const withNames = (scans, named) => Entries.withNames(scans, named, repoPaths.expand);
const knownPlaces = (tracked) => Entries.knownPlaces(tracked, fromPlace);
const addedPlaces = (tracked, before, moved) =>
	Entries.addedPlaces(tracked, before, moved, fromPlace);
const filesRead = (trace, roots = Guard.checkouts()) => Trace.filesRead(trace, roots);

/** The files renamed since a commit, by their present path. */
function movedSince(commit) {
	const args = ['diff', '-M', '--diff-filter=R', '--name-only', '-z', commit];
	return new Set(gitPaths(ROOT, args));
}

/**
 * Whether a check may read a folder added since the last record: its entry, true
 * when it was made, says nothing of it, unless it holds a folder above.
 * @param {{source: string}[]} sources Sources of the check.
 * @param {string[]} added Places the last record did not know.
 * @param {string[]} [scans] What the entry holds.
 * @returns {boolean}
 */
function mayReadAdded(sources, added, scans = []) {
	const held = new Scans.Coverage();
	for (const scan of scans) held.add(scan);
	return added.some(
		(place) =>
			held.ownersOf(repoPaths.expand(place)) === null &&
			sources.some(({ source }) => Scans.mayScan(source, path.posix.extname(place)))
	);
}

/** What starts a check: npm for one of its scripts, this Node for the others. */
const programOf = ({ cmd, args }) => ({
	command: cmd === 'npm' ? 'npm' : process.execPath,
	args,
	shell: cmd === 'npm' && process.platform === 'win32'
});

/**
 * Observes one check. One that cannot pass on this host has no source in its entry:
 * its source judges it beside what it read, and the next record tries it again.
 * @param {object} check Inventory check.
 * @param {string} source Hash of its sources.
 * @param {string[]} before What its last entry holds.
 * @param {(files: string[]) => string[]} entriesOf What says the tracked ones briefly.
 * @returns {Promise<{source: string|null, scans: string[]}>}
 */
async function entryOf(check, source, before, entriesOf) {
	const { passed, isWhole, files } = await observe(programOf(check), {
		root: ROOT,
		roots: Guard.checkouts(),
		timeoutMs: TIMEOUT_MS
	});
	if (isWhole) return { source, scans: entriesOf(files) };
	if (!passed) console.log(`  it did not pass here: ${check.id}`);
	const scans = [...new Set([...entriesOf(files), ...before])].sort();
	return { source: passed ? source : null, scans };
}

async function main() {
	// A file just written counts before it is staged: left out, the record made then
	// missed the very module it was made for.
	const known = Guard.trackedFiles(['--cached', '--others', '--exclude-standard']);
	const tracked = [...known];
	const named = byName(tracked);
	const all = census(tracked);
	const { checks: old, known: before } = Scans.readRecord();
	const places = knownPlaces(tracked);
	const entries = new Map();
	const waiting = [];
	const again = new Set(process.argv.slice(2));
	const since = cliOption('moved-since');
	const added = addedPlaces(tracked, before, since ? movedSince(since) : new Set());
	const branch = { addedModules: Modules.createAddedModules(), beside: Modules.addedBeside() };
	for (const check of loadInventory(ROOT).checks) {
		if (check.always === true) continue;
		const sources = checkSources(check);
		const source = Scans.sourceHash(sources);
		const entry = old[check.id];
		const isCurrent = entry?.source === source && !mayReadAdded(sources, added, entry.scans);
		if (isCurrent && !again.has('--all') && !again.has(check.id)) entries.set(check.id, entry);
		else waiting.push({ check, source });
	}
	console.log(`${waiting.length} check(s) to observe, ${entries.size} up to date.`);
	const entriesOf = (files) =>
		readEntries(
			files.filter((file) => known.has(file) && Guard.isRead(file)),
			all
		);
	const worker = async () => {
		for (let next = waiting.shift(); next; next = waiting.shift()) {
			const { id } = next.check;
			const heldBefore = old[id]?.scans ?? [];
			entries.set(id, await entryOf(next.check, next.source, heldBefore, entriesOf));
		}
	};
	await Promise.all(Array.from({ length: os.availableParallelism() }, worker));
	const sourcesOf = Object.fromEntries(
		loadInventory(ROOT).checks.map((check) => [check.id, checkSources(check)])
	);
	const complete = (id, { source, scans }) => {
		const missing = Modules.unrecorded({ scans }, sourcesOf[id], branch).map(fromPlace);
		return { source, scans: withNames([...scans, ...missing], named) };
	};
	const checks = Object.fromEntries(
		[...entries.keys()].sort().map((id) => [id, complete(id, entries.get(id))])
	);
	const description =
		'Written by record-check-scans.cjs: the files and folders each JS check reads, observed by running it. Do not edit by hand.';
	fs.writeFileSync(Scans.RECORD, recordText({ description, known: places, checks }));
	console.log(`${entries.size} check(s) recorded.`);
}

module.exports = {
	addedPlaces,
	byName,
	census,
	filesRead,
	fromPlace,
	knownPlaces,
	mayReadAdded,
	readEntries,
	recordText,
	withNames
};

if (require.main === module)
	main().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
