// tools/maintainer/renames/carry-check-record.cjs

/**
 * ==============================================================================
 * MODULE: Record Of What The Checks Read, Carried Over A Rename
 * DESCRIPTION:
 * An entry of check-scans.json is the hash of a check's script and the files it
 * read. A rename changes the script and leaves the files the same, yet the recorder
 * would observe half of the checks again: an hour on 2026-12-30. This command gives
 * each entry the new hash and the new paths instead.
 *
 * FEATURES & RATIONALE:
 * 1. Only an entry that was true at the commit before is carried. Any other keeps
 *    its old hash, so record:check-scans observes that check as before.
 * 2. For a tree where a rename is the only change since that commit: an edit that
 *    makes a check read other files must be recorded.
 * 3. The guard of the JS suite still refuses a check whose Node processes open a file
 *    its entry leaves out.
 *
 * USAGE: node carry-check-record.cjs [--since=HEAD] [--moves=<file>]
 *        The renames are staged and not committed yet. --moves gives them as
 *        `old path<TAB>new path` rows when Git would not recognize them all: a script
 *        whose first line is its own path is never moved unchanged.
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('#paths');
const { cliOption } = require('../../lib/host/cli-option.cjs');
const { formerName } = require('../../lib/text/former-name.cjs');
const { gitPaths } = require('../../lib/host/git-paths.cjs');
const { loadInventory } = require('../../test/lib/change-features.cjs');
const { checkSources } = require('../../test/lib/check-sources.cjs');
const Scans = require('../../test/lib/check-scans.cjs');
const { fromPlace, recordText } = require('../../test/record-check-scans.cjs');

const ROOT = repoPaths.REPO_ROOT;
/** How the record opens a file name that a check reads in every folder. */
const ANYWHERE = '**/';

/** A file as a commit holds it; empty when it does not, as checkSources() reads one. */
function textAt(commit, file) {
	const shown = spawnSync('git', ['cat-file', 'blob', `${commit}:${file}`], {
		cwd: ROOT,
		encoding: 'utf8',
		maxBuffer: Number.POSITIVE_INFINITY
	});
	if (shown.error) throw shown.error;
	return shown.status === 0 ? shown.stdout : '';
}

/**
 * The files renamed since a commit.
 * @param {string} commit
 * @returns {Map<string, string>} The present path of each former one.
 */
function movedFiles(commit) {
	const args = ['diff', '-M', '--diff-filter=R', '--name-status', '-z', commit];
	const fields = gitPaths(ROOT, args);
	const moves = new Map();
	for (let at = 0; at < fields.length; at += 3) moves.set(fields[at + 1], fields[at + 2]);
	return moves;
}

/** The moves of a list this program was given. */
const listedMoves = (file) => new Map(JSON.parse(fs.readFileSync(file, 'utf8')));

/**
 * The folders whose files moved together, each with its new path: the paths of a file
 * before and after, without the end they share, and each level above when both paths
 * have as many.
 * @param {Map<string, string>} moves What movedFiles() answers.
 * @returns {Map<string, string>}
 */
function movedFolders(moves) {
	const folders = new Map();
	for (const [from, to] of moves) {
		let [old, now] = [from, to];
		while (path.posix.basename(old) === path.posix.basename(now) && old !== now)
			[old, now] = [path.posix.dirname(old), path.posix.dirname(now)];
		if (old !== from) folders.set(old, now);
		if (from.split('/').length !== to.split('/').length) continue;
		for (
			[old, now] = [path.posix.dirname(from), path.posix.dirname(to)];
			old !== now;
			[old, now] = [path.posix.dirname(old), path.posix.dirname(now)]
		)
			folders.set(old, now);
	}
	return folders;
}

/** The new name of each file name whose every holder took the same one. */
function movedNames(moves, tracked) {
	const names = new Map();
	for (const file of tracked) {
		const old = path.posix.basename(file);
		const now = path.posix.basename(moves.get(file) ?? file);
		names.set(old, names.has(old) && names.get(old) !== now ? old : now);
	}
	return names;
}

/**
 * One path or pattern of the record after the moves.
 * @param {string} scan As the record writes it.
 * @param {Map<string, string>} moves Files, by their former path.
 * @param {Map<string, string>} folders Folders, by their former path.
 * @param {Map<string, string>} names What movedNames() answers, for a name in any folder.
 * @returns {string}
 */
function followed(scan, moves, folders, names) {
	if (scan.startsWith(ANYWHERE)) {
		const name = scan.slice(ANYWHERE.length);
		return ANYWHERE + (names.get(name) ?? name);
	}
	const full = repoPaths.expand(scan);
	if (moves.has(full)) return fromPlace(moves.get(full));
	const moved = [full, ...Scans.foldersAbove(full)].find((folder) => folders.has(folder));
	return moved ? fromPlace(folders.get(moved) + full.slice(moved.length)) : scan;
}

/**
 * The record of the renamed tree.
 * @param {ReturnType<typeof Scans.readRecord>} record The record before.
 * @param {Map<string, {before: string, after: string}>} hashes Hash of each check's script.
 * @param {Map<string, string>} moves What movedFiles() answers.
 * @param {string[]} [tracked] Every file before the moves.
 * @returns {{record: object, carried: string[]}} The checks whose hash changed as well.
 */
function carry(record, hashes, moves, tracked = []) {
	const folders = movedFolders(moves);
	const names = movedNames(moves, tracked);
	const follow = (scans) =>
		[...new Set(scans.map((scan) => followed(scan, moves, folders, names)))].sort();
	const carried = [];
	const checks = {};
	const present = new Map([...hashes.keys()].map((id) => [formerName(id, record.checks), id]));
	for (const [former, entry] of Object.entries(record.checks)) {
		const id = present.get(former) ?? former;
		const { before, after } = hashes.get(id) ?? {};
		const isCarried = before !== undefined && entry.source === before && before !== after;
		if (isCarried) carried.push(id);
		checks[id] = { source: isCarried ? after : entry.source, scans: follow(entry.scans) };
	}
	return { record: { ...record, known: follow(record.known), checks }, carried };
}

/**
 * The hash of each check's script at a commit and now.
 * @param {string} commit
 * @param {Map<string, string>} moves What movedFiles() answers.
 */
function scriptHashes(commit, moves) {
	const formerPath = new Map([...moves].map(([from, to]) => [to, from]));
	const texts = new Map();
	const formerText = (file) => {
		if (!texts.has(file)) texts.set(file, textAt(commit, formerPath.get(file) ?? file));
		return texts.get(file);
	};
	const changed = new Set(gitPaths(ROOT, ['diff', '--name-only', '-z', commit]));
	const hashes = new Map();
	for (const check of loadInventory(ROOT).checks) {
		const sources = checkSources(check);
		const former = sources.map(({ file, source, depth }) => ({
			depth,
			source: depth === 0 && changed.has(file) ? formerText(file) : source
		}));
		hashes.set(check.id, { before: Scans.sourceHash(former), after: Scans.sourceHash(sources) });
	}
	return hashes;
}

function main() {
	const since = cliOption('since', 'HEAD');
	const list = cliOption('moves', '');
	const moves = list ? listedMoves(list) : movedFiles(since);
	const hashes = scriptHashes(since, moves);
	const tracked = gitPaths(ROOT, ['ls-tree', '-r', '--name-only', '-z', since]);
	const { record, carried } = carry(Scans.readRecord(), hashes, moves, tracked);
	fs.writeFileSync(Scans.RECORD, recordText(record));
	const stale = Object.entries(record.checks).filter(
		([id, { source }]) => source !== hashes.get(id)?.after
	);
	console.log(`${carried.length} entries carried, ${stale.length} left to record:check-scans.`);
}

module.exports = { carry };

if (require.main === module) main();
