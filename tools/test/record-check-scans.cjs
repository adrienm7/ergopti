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

const { foldersAbove } = Scans;
const ROOT = repoPaths.REPO_ROOT;
// Programs that open files without looking at them for the check.
const COPIES = new Set(['cp', 'tar', 'rsync', 'install', 'git']);
// Measured over 863 checks: at 0.9 the record is twice as large for the same
// selection, at 0.5 a push runs a sixth more seconds of checks.
const MIN_SHARE = 0.75;
// Fewer files of one name than this may share it by chance.
const MIN_SAME_NAME = 3;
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

/** A path from the manifest's most precise place, so that a moved tree keeps its entries. */
function fromPlace(pattern) {
	const place = Object.keys(repoPaths.ids)
		.map((id) => [id, repoPaths.rel(id)])
		.filter(([, folder]) => pattern.startsWith(`${folder}/`))
		.sort((one, other) => other[1].length - one[1].length || (one[0] < other[0] ? -1 : 1))[0];
	return place ? `{${place[0]}}${pattern.slice(place[1].length)}` : pattern;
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

/**
 * Whether an entry names a file that is there no more: a move left the entry on the
 * old path, and the guard refused 26 checks of one push for it (2026-12-31).
 * @param {string[]} scans What the entry holds.
 * @param {Set<string>} known Every file of the repository.
 * @returns {boolean}
 */
function namesGoneFile(scans, known) {
	return scans.some(
		(scan) => !Scans.isPattern(scan) && !Scans.isName(scan) && !known.has(repoPaths.expand(scan))
	);
}

/**
 * What an entry holds once files moved: the check reads the same files where they
 * stand now. A file a mount still serves at its old place is read at both.
 * @param {string[]} scans What the entry held.
 * @param {Map<string, string[]>} moved Each former path to where it stands now.
 * @param {Set<string>} known Every file of the repository.
 * @returns {string[]}
 */
function carriedScans(scans, moved, known) {
	const isFile = (scan) => !Scans.isPattern(scan) && !Scans.isName(scan);
	const files = new Set(scans.filter(isFile).map((scan) => repoPaths.expand(scan)));
	const kept = scans.filter((scan) => {
		const file = isFile(scan) && repoPaths.expand(scan);
		return !file || known.has(file) || !moved.has(file);
	});
	const held = new Scans.Coverage();
	for (const scan of scans) held.add(scan);
	const added = [];
	for (const [from, places] of moved) {
		if (!held.covers(from)) continue;
		for (const to of places.filter((place) => !held.covers(place))) {
			const isWhole = !files.has(from) && path.posix.extname(to);
			const scan = fromPlace(isWhole ? Scans.placeOf(to) : to);
			held.add(scan);
			added.push(scan);
		}
	}
	return [...new Set([...kept, ...added])].sort();
}

/**
 * Where each moved file stands after every group: a later group may move it again.
 * @param {[string, string][]} moves Former and new path, in the order they were made.
 * @param {Set<string>} known Every file of the repository.
 * @returns {Map<string, string[]>} Each former path to the places that exist now.
 */
function standing(moves, known) {
	const next = new Map();
	for (const [from, to] of moves) next.set(from, [...(next.get(from) ?? []), to]);
	const reach = (file, seen) => {
		if (seen.has(file)) return seen;
		seen.add(file);
		for (const to of next.get(file) ?? []) reach(to, seen);
		return seen;
	};
	return new Map(
		[...next.keys()].map((from) => [
			from,
			[...reach(from, new Set())].filter((file) => known.has(file))
		])
	);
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
		if (cut >= 0) {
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
		fs.rmSync(folder, { recursive: true, force: true });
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
	if (!passed) console.log(`  it did not pass here: ${check.id}`);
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

async function main() {
	// A file just written counts before it is staged: left out, the record made then
	// missed the very module it was made for.
	const known = Guard.trackedFiles(['--cached', '--others', '--exclude-standard']);
	const tracked = [...known];
	const named = byName(tracked);
	const all = census(tracked);
	const { checks: old, known: before } = Scans.readRecord();
	const carriedFile = cliOption('carried');
	if (carriedFile) {
		const { ids, moves } = JSON.parse(fs.readFileSync(carriedFile, 'utf8'));
		const moved = standing(moves, known);
		const sourceOf = new Map(
			loadInventory(ROOT).checks.map((check) => [check.id, Scans.sourceHash(checkSources(check))])
		);
		for (const id of ids.filter((name) => sourceOf.has(name)))
			old[id] = {
				source: sourceOf.get(id),
				scans: carriedScans(old[id].scans, moved, known)
			};
	}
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
		const isCurrent =
			entry?.source === source &&
			!namesGoneFile(entry.scans, known) &&
			!mayReadAdded(sources, added, entry.scans);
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
		[...entries]
			.map(([id, entry]) => [id, complete(id, entry)])
			.sort(([one], [other]) => (one < other ? -1 : 1))
	);
	const description =
		'Written by record-check-scans.cjs: the files and folders each JS check reads, observed by running it. Do not edit by hand.';
	fs.writeFileSync(Scans.RECORD, recordText({ description, known: places, checks }));
	console.log(`${entries.size} check(s) recorded.`);
}

module.exports = {
	addedPlaces,
	byName,
	carriedScans,
	census,
	filesRead,
	fromPlace,
	knownPlaces,
	mayReadAdded,
	namesGoneFile,
	readEntries,
	recordText,
	standing,
	withNames
};

if (require.main === module)
	main().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
