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
 *    that fails under strace, Node's own reads (lib/read-watch.cjs) beside what the
 *    entry before held, so another OS can record a check it edits.
 *
 * USAGE:
 *     npm run record:check-scans                 the new and edited checks, those that may read
 *                                                a folder added since, and those whose
 *                                                entry names a file that is gone
 *     npm run record:check-scans -- <id> [<id>]  these too, what the guard asks for
 *     npm run record:check-scans -- --all
 *     npm run record:check-scans -- --moved-since=<commit>
 *                                                after a move: a folder that holds only
 *                                                files renamed since is not a new one
 *     npm run record:check-scans -- --current=<file>
 *                                                write there the checks whose entry is up to
 *                                                date, and record nothing
 *     npm run record:check-scans -- --carried=<file>
 *                                                after a replayed move: keep those entries,
 *                                                their paths moved, instead of observing 900
 *                                                checks again for the paths they spell
 * ==============================================================================
 */

'use strict';

const { spawn } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const readline = require('node:readline');
const repoPaths = require('#paths');
const { cliOption } = require('../lib/host/cli-option.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const Scans = require('./lib/check-scans.cjs');
const Guard = require('./lib/read-guard.cjs');
const { loadInventory } = require('./lib/change-features.cjs');
const { checkSources } = require('./lib/check-sources.cjs');
const Modules = require('./lib/module-reads.cjs');
const { carryEntries, fromPlace, namesGoneFile } = require('./lib/carried-scans.cjs');

const { foldersAbove } = Scans;
const ROOT = repoPaths.REPO_ROOT;
const RECORD_FILE = path.relative(ROOT, Scans.RECORD).split(path.sep).join('/');
// Programs that open files without looking at them for the check.
const COPIES = new Set(['cp', 'tar', 'rsync', 'install', 'git']);
// Measured over 863 checks: at 0.9 the record is twice as large for the same
// selection, at 0.5 a push runs a sixth more seconds of checks.
const MIN_SHARE = 0.75;
// Fewer files of one name than this may share it by chance.
const MIN_SAME_NAME = 3;
// A check that reads half the places of a kind, or half of all places, looks at the
// tree and not at files it knows: it reads the next place as well. Over the history of
// dev, this and the judgment by the sources found 25 of the 26 entries that gained a
// place; the check of the last one had changed itself.
const LOOKS_AT_ALL = 0.5;
// A check that runs longer is judged by its source beside what it read.
// The installer sandboxes need ten minutes under strace.
const TIMEOUT_MS = 20 * 60 * 1000;

/** How many files of each extension each folder holds, itself and below. */
function census(files) {
	const counts = new Map();
	for (const file of files) {
		const extension = path.posix.extname(file);
		if (!extension) continue;
		for (const folder of foldersAbove(file)) {
			const key = `${folder}/*${extension}`;
			counts.set(key, (counts.get(key) ?? 0) + 1);
		}
	}
	return counts;
}

/**
 * What a check read, as briefly as it can be said: the highest folders it read
 * most of, then the files outside them.
 * @param {string[]} read Files a check read.
 * @param {Map<string, number>} all Census of the tracked files.
 * @returns {string[]} Patterns folder/*.extension and paths.
 */
function readEntries(read, all) {
	const whole = new Set();
	for (const [pattern, count] of census(read))
		if (count >= MIN_SHARE * all.get(pattern)) whole.add(pattern);
	const isCovered = (folder, name) =>
		foldersAbove(folder).some((above) => whole.has(`${above}/${name}`));
	const folders = [...whole].filter(
		(pattern) => !isCovered(path.posix.dirname(pattern), path.posix.basename(pattern))
	);
	const files = read.filter((file) => !isCovered(file, `*${path.posix.extname(file)}`));
	return [...folders, ...files].map(fromPlace).sort();
}

/**
 * The same entries, with the files of one name said once when the check reads nearly
 * all there are. Each module.json was listed by its path: a new module left the entry
 * incomplete, and a push of 45 minutes was refused for it (2026-12-24).
 * @param {string[]} scans Entries of a check.
 * @param {Map<string, string[]>} named Tracked files by name.
 * @returns {string[]}
 */
function withNames(scans, named) {
	const held = new Scans.Coverage();
	for (const scan of scans) held.add(scan);
	const listed = new Map();
	for (const scan of scans.filter((entry) => !Scans.isPattern(entry) && !Scans.isName(entry))) {
		const name = path.posix.basename(scan);
		listed.set(name, (listed.get(name) ?? 0) + 1);
	}
	const isWhole = (name) => {
		const files = named.get(name) ?? [];
		return files.filter((file) => held.ownersOf(file)).length >= MIN_SHARE * files.length;
	};
	const names = [...listed]
		.filter(([name, count]) => count >= MIN_SAME_NAME && isWhole(name))
		.map(([name]) => name);
	const isSaid = (scan) => !Scans.isPattern(scan) && names.includes(path.posix.basename(scan));
	return [...scans.filter((scan) => !isSaid(scan)), ...names.map(Scans.everywhere)].sort();
}

/**
 * An entry with what its run did not show: the names said once, then what this branch
 * added. A name covers files the check never opened, and those bring neighbors of
 * their own: looked for before the names, one was left to the guard for good.
 * @param {string[]} scans Entries of a check.
 * @param {Map<string, string[]>} named Tracked files by name.
 * @param {(scans: string[]) => string[]} missingOf The files such an entry leaves out.
 * @returns {string[]}
 */
function completed(scans, named, missingOf) {
	for (let held = withNames(scans, named); ; ) {
		const missing = missingOf(held);
		if (missing.length === 0) return held;
		held = withNames([...held, ...missing.map(fromPlace)], named);
	}
}

/** The files of each name. */
function byName(files) {
	const named = new Map();
	for (const file of files) {
		const name = path.posix.basename(file);
		named.set(name, [...(named.get(name) ?? []), file]);
	}
	return named;
}

/**
 * The folders that hold tracked files, by extension.
 * @param {string[]} tracked Every tracked file.
 * @returns {string[]} Patterns; a file at the root has `./*.extension`.
 */
const knownPlaces = (tracked) =>
	[...new Set(tracked.filter((file) => path.posix.extname(file)).map(Scans.placeOf))]
		.map(fromPlace)
		.sort();

/**
 * The places the last record did not know, without those a move made. split-folder.cjs
 * rewrites the paths of the record, and a folder of an entry covers what is below
 * it, so a check still reads the same files there: a split of one folder of
 * baselines had asked for 1,064 checks under strace.
 * @param {string[]} tracked Every tracked file.
 * @param {string[]} before Places of the last record.
 * @param {Set<string>} moved Files renamed since, by their present path.
 * @returns {string[]}
 */
function addedPlaces(tracked, before, moved) {
	const fresh = new Set(knownPlaces(tracked.filter((file) => !moved.has(file))));
	return [...fresh].filter((place) => !before.includes(place));
}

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

/**
 * Whether a check that reads files of half of all kinds meets a kind for the first time: it
 * sorts files by what they hold. The checks of the tree read 0.57 of the kinds or more, the
 * others 0.44 or less (1440 checks, 2026-12-31).
 * @param {string[]} scans What it was seen reading.
 * @param {string[]} open Added places its entry leaves out.
 * @param {string[]} seen Places known before.
 * @returns {boolean}
 */
function meetsNewKind(scans, open, seen) {
	const kindsOf = (places) => new Set(places.map((place) => path.posix.extname(place)));
	const kinds = kindsOf(seen);
	const read = [...kindsOf(scans)].filter((kind) => kinds.has(kind));
	return (
		read.length >= LOOKS_AT_ALL * kinds.size &&
		open.some((place) => !kinds.has(path.posix.extname(place)))
	);
}

/**
 * Whether a check reads places its entry says nothing of: its source names their kind, or
 * it reads all the tree, whose places a new kind joins without its source naming it.
 * @param {{scans: string[]}} entry What it was seen reading.
 * @param {{source: string}[]} sources Its sources.
 * @param {string[]} unseen Places added since.
 * @param {string[]} known Every place.
 * @returns {boolean}
 */
function mayReadUnseen({ scans }, sources, unseen, known) {
	const held = new Scans.Coverage();
	for (const scan of scans) held.add(scan);
	const isHeld = (place) => held.ownersOf(repoPaths.expand(place)) !== null;
	const open = unseen.filter((place) => !isHeld(place));
	if (open.length === 0) return false;
	const added = new Set(unseen);
	const seen = known.filter((place) => !added.has(place));
	const looksAtAll = (places) =>
		places.length > 0 && places.filter(isHeld).length >= LOOKS_AT_ALL * places.length;
	return (
		mayReadAdded(sources, open, scans) ||
		looksAtAll(seen) ||
		meetsNewKind(scans, open, seen) ||
		open.some((place) => {
			const kind = path.posix.extname(place);
			return looksAtAll(seen.filter((one) => path.posix.extname(one) === kind));
		})
	);
}

/** A path as strace prints it: each byte of an accented letter is an octal escape. */
const unescaped = (text) =>
	Buffer.from(
		text.replace(/\\([0-7]{1,3})/g, (_, octal) => String.fromCharCode(parseInt(octal, 8))),
		'latin1'
	).toString('utf8');

/**
 * The repository files a trace read. strace names the file behind each descriptor,
 * so a path relative to any folder is already complete. A program that only copies
 * or lists files says nothing of what the check looks at.
 * @param {Iterable<string>|AsyncIterable<string>} trace Lines of strace -f -y; one of
 *   them all can pass the longest string Node holds.
 * @param {string[]} [roots] Folders that hold the repository's files.
 * @returns {Promise<string[]>} Repository-relative paths.
 */
async function filesRead(trace, roots = Guard.checkouts()) {
	const programs = new Map();
	const unfinished = new Map();
	const files = new Set();
	for await (const line of trace) {
		const [, pid, text] = /^(\d+) +(.*)$/.exec(line) ?? [];
		if (!text) continue;
		// A call another process interrupts is printed in two lines.
		const cut = text.indexOf(' <unfinished ...>');
		if (cut !== -1) {
			unfinished.set(pid, text.slice(0, cut));
			continue;
		}
		const call = text.replace(/^<\.\.\. \w+ resumed>/, () => unfinished.get(pid) ?? '');
		const started = /^execve\("([^"]+)", \[(.*?)\]/.exec(call);
		if (started) {
			const program = path.basename(started[1]);
			programs.set(pid, program === 'git' && started[2].includes('"grep"') ? 'git grep' : program);
			continue;
		}
		const opened = /O_RDONLY.*= \d+<([^>]+)>$/.exec(call);
		if (!opened || call.includes('O_DIRECTORY') || COPIES.has(programs.get(pid))) continue;
		const root = roots.find((folder) => opened[1].startsWith(`${folder}/`));
		if (root) files.add(unescaped(opened[1].slice(root.length + 1)));
	}
	return [...files];
}

/** The program of a check: npm for one of its scripts, this Node for the others. */
const programOf = (check) => (check.cmd === 'npm' ? 'npm' : process.execPath);

/**
 * Runs a program on a check; whether it ended well. strace holds a signal back until
 * its program ends, so the bound kills the whole group, which Windows does not have.
 */
function runs(program, args, env = process.env) {
	return new Promise((resolve, reject) => {
		const detached = process.platform !== 'win32';
		const child = spawn(program, args, {
			cwd: ROOT,
			stdio: 'ignore',
			env,
			detached,
			shell: !detached && program === 'npm'
		});
		const bound = setTimeout(
			() => (detached ? process.kill(-child.pid, 'SIGKILL') : child.kill()),
			TIMEOUT_MS
		);
		child.on('error', (error) => {
			clearTimeout(bound);
			reject(error);
		});
		child.on('exit', (code) => {
			clearTimeout(bound);
			resolve(code === 0);
		});
	});
}

/** Runs a body with a folder of its own. */
async function inFolder(body) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'check-scans-'));
	try {
		return await body(folder);
	} finally {
		fs.rmSync(folder, { recursive: true });
	}
}

/** What a check reads under strace; null when it did not pass. */
const observe = (check) =>
	inFolder(async (folder) => {
		const trace = path.join(folder, 'trace');
		const options = ['-f', '-qq', '-y', '-e', 'trace=execve,open,openat', '-o', trace];
		const passed = await runs('strace', [...options, programOf(check), ...check.args]).catch(
			(error) => {
				throw new Error('strace is needed to observe the checks on Linux.', { cause: error });
			}
		);
		return passed
			? filesRead(readline.createInterface({ input: fs.createReadStream(trace) }))
			: null;
	});

/** What the Node processes of a check read, and whether it passed. */
const observeNode = (check) =>
	inFolder(async (folder) => {
		const passed = await runs(programOf(check), check.args, Guard.watchedEnvironment(folder));
		return { passed, files: Guard.watchedReads(folder) };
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
	const seen = process.platform === 'linux' ? await observe(check) : null;
	if (seen !== null) return { source, scans: entriesOf(seen) };
	const { passed, files } = await observeNode(check);
	const scans = [...new Set([...entriesOf(files), ...before])].sort();
	return { source: passed ? source : null, scans };
}

/** The record with one line for each check, so that two branches meet on a check alone. */
function recordText({ description, known, checks }) {
	const lines = (rows, open, close) =>
		`${open}\n${rows.map((row) => `\t\t${row}`).join(',\n')}\n\t${close}`;
	const text = (value) => JSON.stringify(value);
	return [
		'{',
		`\t"description": ${text(description)},`,
		`\t"known": ${lines(known.map(text), '[', ']')},`,
		`\t"checks": ${lines(
			Object.entries(checks).map(([id, entry]) => `${text(id)}: ${text(entry)}`),
			'{',
			'}'
		)}`,
		'}',
		''
	].join('\n');
}

/** Runs a task on every item, as many at once as the machine has processors. */
async function inParallel(items, task) {
	const queue = [...items];
	const worker = async () => {
		for (let next = queue.shift(); next; next = queue.shift()) await task(next);
	};
	await Promise.all(Array.from({ length: os.availableParallelism() }, worker));
}

/** Writes the record, each entry completed. */
function writeRecord(places, entries, complete) {
	const checks = Object.fromEntries(
		[...entries.keys()].sort().map((id) => [id, complete(id, entries.get(id))])
	);
	const description =
		'Written by record-check-scans.cjs: the files and folders each JS check reads, observed by running it. Do not edit by hand.';
	fs.writeFileSync(Scans.RECORD, recordText({ description, known: places, checks }));
}

/**
 * Observes the checks and writes the record. A check of the CI plan judges the record
 * itself, which is the old one until then: one that failed is observed once more.
 */
async function observeAll(waiting, observeNext, failed, write) {
	await inParallel(waiting, observeNext);
	write();
	const judges = failed().filter(({ check }) => Scans.isRecordedRead(check.id, RECORD_FILE));
	if (!judges.length) return;
	await inParallel(judges, observeNext);
	write();
}

async function main() {
	// A file just written counts before it is staged: left out, the record made then
	// missed the very module it was made for.
	const known = Guard.trackedFiles(['--cached', '--others', '--exclude-standard']);
	const tracked = [...known];
	const named = byName(tracked);
	const all = census(tracked);
	const { checks: old, known: before } = Scans.readRecord();
	const carriedFile = cliOption('carried');
	const replayed = carriedFile && JSON.parse(fs.readFileSync(carriedFile, 'utf8'));
	if (replayed) carryEntries(old, replayed, known);
	const places = knownPlaces(tracked);
	const entries = new Map();
	const waiting = [];
	const again = new Set(process.argv.slice(2));
	const since = cliOption('moved-since');
	const moved = since ? movedSince(since) : new Set();
	// To Git, a file a mount still serves at its old place is new at the other.
	for (const [, to] of replayed?.moves ?? []) moved.add(to);
	const added = addedPlaces(tracked, before, moved);
	const branch = { addedModules: Modules.createAddedModules(), beside: Modules.addedBeside() };
	for (const check of loadInventory(ROOT).checks) {
		if (check.always === true) continue;
		const sources = checkSources(check);
		const source = Scans.sourceHash(sources);
		const entry = old[check.id];
		const isCurrent =
			entry?.source === source &&
			!namesGoneFile(entry.scans, known) &&
			!mayReadUnseen(entry, sources, added, places);
		if (isCurrent && !again.has('--all') && !again.has(check.id)) entries.set(check.id, entry);
		else waiting.push({ check, source });
	}
	const currentFile = cliOption('current');
	if (currentFile) {
		fs.writeFileSync(currentFile, JSON.stringify([...entries.keys()]));
		return;
	}
	console.log(`${waiting.length} check(s) to observe, ${entries.size} up to date.`);
	const entriesOf = (files) =>
		readEntries(
			files.filter((file) => known.has(file) && Guard.isRead(file)),
			all
		);
	const sourcesOf = Object.fromEntries(
		loadInventory(ROOT).checks.map((check) => [check.id, checkSources(check)])
	);
	const complete = (id, { source, scans }) => {
		const missingOf = (held) => Modules.unrecorded({ scans: held }, sourcesOf[id], branch);
		return { source, scans: completed(scans, named, missingOf) };
	};
	const write = () => writeRecord(places, entries, complete);
	const observeNext = async ({ check, source }) =>
		entries.set(check.id, await entryOf(check, source, old[check.id]?.scans ?? [], entriesOf));
	const failed = () => waiting.filter(({ check }) => entries.get(check.id).source === null);
	await observeAll(waiting, observeNext, failed, write);
	for (const { check } of failed()) console.log(`  it did not pass here: ${check.id}`);
	console.log(`${entries.size} check(s) recorded.`);
}

module.exports = {
	addedPlaces,
	byName,
	census,
	completed,
	filesRead,
	fromPlace,
	knownPlaces,
	mayReadAdded,
	observeAll,
	mayReadUnseen,
	readEntries,
	recordText,
	withNames
};

if (require.main === module)
	main().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
