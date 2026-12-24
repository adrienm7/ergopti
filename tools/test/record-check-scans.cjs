// tools/test/record-check-scans.cjs

/**
 * ==============================================================================
 * MODULE: Recorder Of The Folders The JS Checks Scan
 * DESCRIPTION:
 * Runs under strace (Linux) the JS checks whose entry in check-scans.json is missing or stale and
 * writes which folders each one reads whole. A stale entry breaks nothing, since
 * the selection then judges the check by its source; it only picks more checks.
 *
 * A folder counts when the check read at least nine in ten of its files of one
 * extension, and five of them: the checks measured on 2026-12-23 read either
 * nearly all of a tree or a handful of files they name. The highest such folder
 * is kept.
 *
 * USAGE:
 *     npm run record:check-scans [-- --all]
 * ==============================================================================
 */

'use strict';

const { execFileSync, spawn } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('#paths');
const Scans = require('./lib/check-scans.cjs');
const { loadInventory } = require('./lib/change-features.cjs');
const { checkSources } = require('./lib/check-sources.cjs');

const ROOT = repoPaths.REPO_ROOT;
// Programs that open files without looking at them for the check.
const COPIES = new Set(['cp', 'tar', 'rsync', 'install', 'git']);
const MIN_FILES = 5;
const MIN_SHARE = 0.9;
// A check that runs longer keeps no entry and stays judged by its source.
const TIMEOUT_MS = 180000;

/** Every folder above a file, the nearest first. */
function foldersAbove(file) {
	const folders = [];
	for (let at = path.posix.dirname(file); at !== '.'; at = path.posix.dirname(at)) folders.push(at);
	return folders;
}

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
 * The folders read whole, the highest ones only.
 * @param {string[]} read Files a check read.
 * @param {Map<string, number>} all Census of the tracked files.
 * @returns {string[]} Patterns folder/*.extension.
 */
function scannedFolders(read, all) {
	const whole = new Set();
	for (const [pattern, count] of census(read))
		if (count >= MIN_FILES && count >= MIN_SHARE * all.get(pattern)) whole.add(pattern);
	return [...whole]
		.filter((pattern) => {
			const name = path.posix.basename(pattern);
			return !foldersAbove(path.posix.dirname(pattern)).some((up) => whole.has(`${up}/${name}`));
		})
		.map(fromPlace)
		.sort();
}

/**
 * The folders no check scans, the highest ones without a scanned file below.
 * @param {string[]} tracked Every tracked file.
 * @param {string[]} scans Every recorded pattern.
 * @returns {string[]} Patterns; `*.extension` stands for the root alone.
 */
function unscannedFolders(tracked, scans) {
	const free = [];
	const taken = new Set();
	const scanned = [...new Set(scans)].map(Scans.covering);
	for (const file of tracked) {
		const extension = path.posix.extname(file);
		if (!extension) continue;
		if (!scanned.some((covers) => covers(file))) free.push([file, extension]);
		else for (const folder of foldersAbove(file)) taken.add(`${folder}/*${extension}`);
	}
	const patterns = free.map(([file, extension]) => {
		const highest = foldersAbove(file)
			.filter((folder) => !taken.has(`${folder}/*${extension}`))
			.at(-1);
		return highest ? `${highest}/*${extension}` : `${path.posix.dirname(file)}/*${extension}`;
	});
	return [...new Set(patterns)]
		.map((pattern) => (pattern.startsWith('./') ? pattern.slice(2) : fromPlace(pattern)))
		.sort();
}

/**
 * The repository files a trace read. strace names the file behind each descriptor,
 * so a path relative to any folder is already complete. A program that only copies
 * or lists files says nothing of what the check looks at.
 * @param {string} trace Output of strace -f -y.
 * @returns {string[]} Repository-relative paths.
 */
function filesRead(trace) {
	const programs = new Map();
	const files = new Set();
	for (const line of trace.split('\n')) {
		const [, pid, call] = /^(\d+) +(.*)$/.exec(line) ?? [];
		if (!call) continue;
		const started = /^execve\("([^"]+)", \[(.*?)\]/.exec(call);
		if (started) {
			const program = path.basename(started[1]);
			programs.set(pid, program === 'git' && started[2].includes('"grep"') ? 'git grep' : program);
			continue;
		}
		const opened = /O_RDONLY.*= \d+<([^>]+)>$/.exec(call);
		if (!opened || call.includes('O_DIRECTORY') || COPIES.has(programs.get(pid))) continue;
		if (opened[1].startsWith(`${ROOT}/`)) files.add(opened[1].slice(ROOT.length + 1));
	}
	return [...files];
}

/** Runs one check under strace; null when it did not pass. */
function observe(check) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'check-scans-'));
	const trace = path.join(folder, 'trace');
	return new Promise((resolve) => {
		const child = spawn(
			'strace',
			['-f', '-qq', '-y', '-e', 'trace=execve,open,openat', '-o', trace, process.execPath].concat(
				check.args
			),
			{ cwd: ROOT, stdio: 'ignore', timeout: TIMEOUT_MS }
		);
		child.on('error', (error) => {
			throw new Error('strace is needed to observe the checks (Linux).', { cause: error });
		});
		child.on('exit', (code) => {
			const files = code === 0 ? filesRead(fs.readFileSync(trace, 'utf8')) : null;
			fs.rmSync(folder, { recursive: true, force: true });
			resolve(files);
		});
	});
}

async function main() {
	const tracked = execFileSync('git', ['ls-files', '-z'], {
		cwd: ROOT,
		encoding: 'utf8',
		maxBuffer: 1 << 28
	})
		.split('\0')
		.filter(Boolean);
	const known = new Set(tracked);
	const all = census(tracked);
	const old = Scans.readRecord().checks;
	const entries = new Map();
	const waiting = [];
	for (const check of loadInventory(ROOT).checks) {
		if (check.always === true || !/node/i.test(check.cmd)) continue;
		const source = Scans.sourceHash(checkSources(check));
		const entry = old[check.id];
		if (entry?.source === source && !process.argv.includes('--all')) entries.set(check.id, entry);
		else waiting.push({ check, source });
	}
	console.log(`${waiting.length} check(s) to observe, ${entries.size} up to date.`);
	const worker = async () => {
		for (let next = waiting.shift(); next; next = waiting.shift()) {
			const seen = await observe(next.check);
			if (seen === null) {
				console.log(`  not recorded, it did not pass: ${next.check.id}`);
				continue;
			}
			const scans = scannedFolders(
				seen.filter((file) => known.has(file)),
				all
			);
			entries.set(next.check.id, {
				source: next.source,
				scans
			});
		}
	};
	await Promise.all(Array.from({ length: os.availableParallelism() }, worker));
	const checks = Object.fromEntries([...entries].sort(([one], [other]) => (one < other ? -1 : 1)));
	const description =
		'Written by record-check-scans.cjs: the folders each JS check reads whole, observed by running it. Do not edit by hand.';
	const unscanned = unscannedFolders(
		tracked,
		[...entries.values()].flatMap(({ scans }) => scans)
	);
	fs.writeFileSync(
		Scans.RECORD,
		`${JSON.stringify({ description, unscanned, checks }, null, '\t')}\n`
	);
	console.log(`${entries.size} check(s) recorded.`);
}

module.exports = { census, filesRead, scannedFolders, unscannedFolders };

if (require.main === module)
	main().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
