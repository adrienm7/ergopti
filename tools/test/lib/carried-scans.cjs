// tools/test/lib/carried-scans.cjs

/**
 * ==============================================================================
 * MODULE: Read Record Across A Move
 * DESCRIPTION:
 * Keeps the record of what the JS checks read true when files move, for
 * record-check-scans.cjs. A replay of the restructuring moves rewrote the paths in
 * 900 checks, and observing them all again took 50 minutes; yet each reads the same
 * files as before, at their new places. An entry that names a file gone without a
 * known move is stale, whatever its check's source says.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const repoPaths = require('#paths');
const Scans = require('./check-scans.cjs');
const { loadInventory } = require('./change-features.cjs');
const { checkSources } = require('./check-sources.cjs');
const { mountFiles } = require('../../build/build-module-mounts.cjs');

/** From this share of the mounted copies on, a check reads whatever a generator writes. */
const MOST_COPIES = 0.75;

/** A path from the manifest's most precise place, so that a moved tree keeps its entries. */
function fromPlace(pattern) {
	const place = Object.keys(repoPaths.ids)
		.map((id) => [id, repoPaths.rel(id)])
		.filter(([, folder]) => pattern.startsWith(`${folder}/`))
		.sort((one, other) => other[1].length - one[1].length || (one[0] < other[0] ? -1 : 1))[0];
	return place ? `{${place[0]}}${pattern.slice(place[1].length)}` : pattern;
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
 * @param {string[]} [copies] Every file a mount writes: a check that read most of them
 *   reads the new ones too, though it never named the file that stood there.
 * @returns {string[]}
 */
function carriedScans(scans, moved, known, copies = []) {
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
	const older = copies.filter((copy) => !moved.has(copy));
	const seen = older.filter((copy) => held.covers(copy)).length;
	if (older.length && seen >= MOST_COPIES * older.length)
		added.push(...copies.filter((copy) => !held.covers(copy) && moved.has(copy)).map(fromPlace));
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

/**
 * Rewrites the entries that were up to date before a replayed move.
 * @param {Object<string, {source: string|null, scans: string[]}>} entries By check id, changed here.
 * @param {{ids: string[], moves: [string, string][]}} replayed The checks whose entry
 *   was up to date, and the moves in the order they were made.
 * @param {Set<string>} known Every file of the repository.
 */
function carryEntries(entries, { ids, moves }, known) {
	const moved = standing(moves, known);
	const copies = mountFiles().map(({ mount }) => mount);
	const checks = loadInventory(repoPaths.REPO_ROOT).checks.filter(({ id }) => ids.includes(id));
	for (const check of checks)
		entries[check.id] = {
			source: Scans.sourceHash(checkSources(check)),
			scans: carriedScans(entries[check.id].scans, moved, known, copies)
		};
}

module.exports = { carriedScans, carryEntries, fromPlace, namesGoneFile, standing };
