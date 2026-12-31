// tools/dev/coordinator/merge-check-scans.cjs

/**
 * ==============================================================================
 * MODULE: Merge Of The Record Of What The Checks Read
 * DESCRIPTION:
 * Merges two versions of check-scans.json check by check. Every branch that adds a
 * check or a folder rewrites that record, so nearly every merge of dev met there, and
 * taking one side made the recorder run hundreds of checks again: 30 to 50 minutes
 * for each session on 2026-12-27.
 *
 * FEATURES & RATIONALE:
 * 1. The side that differs from the common version wins, check by check. What both
 *    sides changed differently is observed again, alone.
 * 2. A side recorded its checks without the files the other side added. Merged as
 *    text those entries look true and are not: ten of them were found by their guards
 *    only. Each entry one side alone changed waits, with the places it never saw,
 *    until the closing step has judged it on the merged tree.
 * 3. An entry that waits has no source: whoever forgets the closing step gets checks
 *    run for too many files, never for too few, and a gate refuses the record.
 * 4. The closing step alone reads the tree. Git calls the driver before it writes the
 *    merged files, once for each commit of a rebase.
 * 5. Two branches that each merged the other have two common versions. Git merges those
 *    first, and without the driver what they changed differently stays between conflict
 *    marks: the tool stopped on such a file. Both sides have seen the two versions, so
 *    their places are known, and a check they differ on has no common entry.
 *
 * USAGE:
 *     npm run merge:check-scans               in a conflict: merges the record from the
 *                                             index; otherwise: the closing step
 *     npm run merge:check-scans -- --install  once in a clone: Git calls the tool itself
 *     npm run merge:check-scans -- --since=<commit>
 *                                             the closing step, when the commit the two
 *                                             sides left cannot be found
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('#paths');
const { cliOption } = require('../../lib/host/cli-option.cjs');
const { loadInventory } = require('../../test/lib/change-features.cjs');
const { checkSources } = require('../../test/lib/check-sources.cjs');
const Scans = require('../../test/lib/check-scans.cjs');
const Modules = require('../../test/lib/module-reads.cjs');
const Recorder = require('../../test/record-check-scans.cjs');

const ROOT = repoPaths.REPO_ROOT;
const RECORD = path.relative(ROOT, Scans.RECORD).replaceAll(path.sep, '/');
const DRIVER = 'check-scans';
const CLOSING = 'npm run merge:check-scans';
// A check that reads half the places of a kind, or half of all places, looks at the
// tree and not at files it knows: it reads the next place as well. Over the history of
// dev, this and the judgment by the sources found 25 of the 26 entries that gained a
// place; the check of the last one had changed itself.
const LOOKS_AT_ALL = 0.5;

/** Runs Git and returns what it prints; a refusal is an error. */
function git(args) {
	const result = spawnSync('git', args, {
		cwd: ROOT,
		encoding: 'utf8',
		maxBuffer: Number.POSITIVE_INFINITY
	});
	if (result.error) throw result.error;
	if (result.status !== 0) throw new Error(`git ${args.join(' ')}: ${result.stderr.trim()}`);
	return result.stdout;
}

const union = (one, other) => [...new Set([...one, ...other])].sort();
const without = (one, other) => {
	const left = new Set(other);
	return one.filter((item) => !left.has(item));
};
const coverageOf = (scans) => {
	const held = new Scans.Coverage();
	for (const scan of scans) held.add(scan);
	return held;
};

const MARKED = /^<{7,} /m;
const MARK = /^(?:<{7,} |\|{7,} |={7,}$|>{7,} )/;
// The recorder writes a place, or a check with its entry, alone on its line.
const ROW = /^\t\t("(?:[^"\\]|\\.)*")(?:: (\{.*\}))?,?$/;

/** The rows of a torn record, each with whether it stands between two marks. */
function tornRows(text) {
	const rows = [];
	// One item for each open conflict: whether the lines are those of a still older version.
	const open = [];
	for (const line of text.split('\n')) {
		const [mark] = MARK.exec(line) ?? [];
		if (mark?.startsWith('<')) open.push(false);
		else if (mark?.startsWith('>')) open.pop();
		else if (mark) open[open.length - 1] = mark.startsWith('|');
		const row = mark || open.includes(true) ? null : ROW.exec(line);
		if (row) rows.push({ name: JSON.parse(row[1]), entry: row[2], torn: open.length > 0 });
	}
	return rows;
}

/**
 * Reads the common version of a merge, conflict marks and all.
 * @param {string} text A record, or what Git made of two common versions.
 * @returns {object} Its places and entries, less the entries the two versions differ on.
 */
function readCommon(text) {
	if (!MARKED.test(text)) return JSON.parse(text);
	const rows = tornRows(text);
	const known = rows.filter(({ entry }) => !entry).map(({ name }) => name);
	const versions = Map.groupBy(
		rows.filter(({ entry }) => entry),
		({ name }) => name
	);
	// Git takes the lines around a change into its conflict: some are the same on both sides.
	const agreed = [...versions].filter(
		([, [one, other]]) => !one.torn || one.entry === other?.entry
	);
	const checks = agreed.map(([name, [{ entry }]]) => [name, JSON.parse(entry)]);
	return { known, checks: Object.fromEntries(checks) };
}

/** What an entry says, whether it waits for the closing step or not. */
const meaningOf = (entry) =>
	entry && JSON.stringify([entry.was ?? entry.source, [...entry.scans].sort()]);

/** An entry one side recorded without the places the other side added. */
const waiting = (entry, places) => ({
	source: null,
	scans: entry.scans,
	was: entry.was ?? entry.source,
	unseen: union(entry.unseen ?? [], places)
});

/**
 * Merges the entry of one check.
 * @param {object|undefined} base Entry of the common version.
 * @param {object|undefined} ours Entry of one side.
 * @param {object|undefined} theirs Entry of the other side.
 * @param {{ours: string[], theirs: string[]}} added Places each side added.
 * @returns {object|undefined} The merged entry; undefined for a check that is gone.
 */
function mergeEntry(base, ours, theirs, added) {
	const [before, one, other] = [base, ours, theirs].map(meaningOf);
	if (one === other) return ours;
	if (before === other) return ours && waiting(ours, added.theirs);
	if (before === one) return theirs && waiting(theirs, added.ours);
	// Changed here and gone there: the inventory of the merged tree decides.
	return { source: null, scans: union(ours?.scans ?? [], theirs?.scans ?? []) };
}

/**
 * Merges two versions of the record.
 * @param {object} base The common version.
 * @param {object} ours One side, which may hold entries that wait already.
 * @param {object} theirs The other side.
 * @param {string} [baseBlob] Git's name of the common version.
 * @returns {object} The merged record; `left` names the version the sides left.
 */
function mergeRecords(base, ours, theirs, baseBlob) {
	const added = {
		ours: without(ours.known, base.known),
		theirs: without(theirs.known, base.known)
	};
	const kept = base.known.filter(
		(place) => ours.known.includes(place) && theirs.known.includes(place)
	);
	const checks = {};
	for (const id of union(Object.keys(ours.checks), Object.keys(theirs.checks))) {
		const entry = mergeEntry(base.checks[id], ours.checks[id], theirs.checks[id], added);
		if (entry) checks[id] = entry;
	}
	return {
		description: ours.description,
		known: union(kept, [...added.ours, ...added.theirs]),
		checks,
		// The next commits of a rebase left a version of their own branch, and a common
		// version Git merged itself was never committed: it names the older one.
		left: ours.left ?? base.left ?? baseBlob
	};
}

/**
 * Whether a check that reads these files reads the places it never saw as well.
 * @param {{scans: string[]}} entry What it was seen reading.
 * @param {{source: string}[]} sources Its sources.
 * @param {string[]} unseen Places added on the other side.
 * @param {string[]} known Every place of the record.
 * @returns {boolean}
 */
function mayReadUnseen({ scans }, sources, unseen, known) {
	const held = coverageOf(scans);
	const isHeld = (place) => held.ownersOf(repoPaths.expand(place)) !== null;
	const open = unseen.filter((place) => !isHeld(place));
	if (open.length === 0) return false;
	const seen = without(known, unseen);
	const looksAtAll = (places) =>
		places.length > 0 && places.filter(isHeld).length >= LOOKS_AT_ALL * places.length;
	return (
		Recorder.mayReadAdded(sources, open, scans) ||
		looksAtAll(seen) ||
		open.some((place) => {
			const kind = path.posix.extname(place);
			return looksAtAll(seen.filter((one) => path.posix.extname(one) === kind));
		})
	);
}

/**
 * Judges the entries that wait: one that says what its check reads in the merged tree
 * gets its source back, the others keep none and are observed again.
 * @param {object} record A merged record.
 * @param {object[]} checks Inventory checks.
 * @param {object} branch From Modules.createAddedModules and Modules.addedBeside, since
 *   the commit the two sides left.
 * @param {(check: object) => {source: string, depth: number}[]} [sourcesOf]
 * @returns {object} The record without what only the merge wrote in it.
 */
function settle(record, checks, branch, sourcesOf = checkSources) {
	const { description, known } = record;
	const byId = new Map(checks.map((check) => [check.id, check]));
	const settled = Object.entries(record.checks).map(([id, entry]) => {
		if (entry.was === undefined) return [id, entry];
		const scans = entry.scans;
		const redo = [id, { source: null, scans }];
		const check = byId.get(id);
		if (!check) return redo;
		const kept = { source: entry.was, scans };
		if (!Scans.isRecorded(check, sourcesOf, { checks: { [id]: kept } })) return redo;
		const sources = sourcesOf(check);
		if (mayReadUnseen(kept, sources, entry.unseen, known)) return redo;
		// A file added to a folder it reads file by file is one it reads.
		const missing = Modules.unrecorded(kept, sources, branch).map(Recorder.fromPlace);
		return [id, { source: entry.was, scans: union(scans, missing) }];
	});
	return { description, known, checks: Object.fromEntries(settled) };
}

/** Whether a record still waits for the closing step. */
const isWaiting = (record) =>
	record.left !== undefined || Object.values(record.checks).some(({ was }) => was !== undefined);

/** The merged record as text: what the recorder writes, and the version the sides left. */
function mergedText({ left, ...record }) {
	return Recorder.recordText(record).replace('{\n', `{\n\t"left": ${JSON.stringify(left)},\n`);
}

/** The commit that wrote the version of the record the two sides left. */
function commitOf(blob) {
	const commits = blob
		? git(['log', '--format=%H', `--find-object=${blob}`, 'HEAD', '--', RECORD])
		: '';
	const oldest = commits.trim().split('\n').pop();
	if (!oldest)
		throw new Error(`the commit the two sides left is unknown: ${CLOSING} -- --since=<commit>`);
	return oldest;
}

/** Writes a merge and says what is left to do. */
function writeMerge(file, merged) {
	fs.writeFileSync(file, mergedText(merged));
	const entries = Object.values(merged.checks);
	const judged = entries.filter(({ was }) => was !== undefined).length;
	console.log(
		`${RECORD}: ${entries.length} checks merged, ${judged} to judge. ` +
			`Once the whole merge or rebase is over: ${CLOSING}`
	);
}

/** Git's own call: it reads the result from the file of our side. */
function drive([base, ours, theirs]) {
	const texts = [base, ours, theirs].map((file) => fs.readFileSync(file, 'utf8'));
	if (MARKED.test(texts[0]))
		throw new Error(
			`the common version of ${RECORD} holds conflict marks. Once Git has stopped: ${CLOSING}`
		);
	const blob = git(['hash-object', '--no-filters', path.resolve(base)]).trim();
	const [common, mine, other] = texts.map((text) => JSON.parse(text));
	writeMerge(ours, mergeRecords(common, mine, other, blob));
}

/** The three versions of a record in conflict, by stage; empty without a conflict. */
function stagesOf() {
	const lines = git(['ls-files', '-u', '--', RECORD]).trim().split('\n').filter(Boolean);
	return new Map(
		lines.map((line) => {
			const [, blob, stage] = /^\d+ (\w+) (\d)\t/.exec(line);
			return [Number(stage), blob];
		})
	);
}

/** Git's name of the record every side of the merge under way comes from. */
function sharedBlob() {
	const versions = git(['merge-base', '--all', 'HEAD', 'MERGE_HEAD']).trim().split('\n');
	const shared = git(['merge-base', '--octopus', ...versions]).trim();
	return git(['rev-parse', `${shared}:${RECORD}`]).trim();
}

/** Merges the record of a conflict Git left in the index. */
function mergeFromIndex(stages) {
	const versions = [1, 2, 3].map((stage) => stages.get(stage));
	if (versions.includes(undefined))
		throw new Error(`${RECORD} was added or deleted on one side: keep the other one.`);
	const [base, ours, theirs] = versions.map((blob) => git(['cat-file', 'blob', blob]));
	const left = MARKED.test(base) ? sharedBlob() : versions[0];
	writeMerge(
		Scans.RECORD,
		mergeRecords(readCommon(base), JSON.parse(ours), JSON.parse(theirs), left)
	);
	console.log(`Then: git add ${RECORD}`);
}

/** The closing step: judges what waits, then observes what is not known. */
function close(since) {
	const record = Scans.readRecord();
	if (isWaiting(record)) {
		const from = since || commitOf(record.left);
		const branch = {
			addedModules: Modules.createAddedModules(from),
			beside: Modules.addedBeside(from)
		};
		const settled = settle(record, loadInventory(ROOT).checks, branch);
		fs.writeFileSync(Scans.RECORD, Recorder.recordText(settled));
	}
	const recorder = path.join(ROOT, repoPaths.rel('tools.test', 'record-check-scans.cjs'));
	return spawnSync(process.execPath, [recorder], { cwd: ROOT, stdio: 'inherit' }).status ?? 1;
}

/** Makes Git call this tool for the record, in this clone and its worktrees. */
function install() {
	const script = path.relative(ROOT, __filename).replaceAll(path.sep, '/');
	git(['config', `merge.${DRIVER}.name`, 'check by check']);
	git(['config', `merge.${DRIVER}.driver`, `node ${script} --driver %O %A %B`]);
	console.log(`Git merges ${RECORD} check by check in this clone.`);
}

function main(args) {
	if (args[0] === '--driver') return drive(args.slice(1));
	if (args.includes('--install')) return install();
	const stages = stagesOf();
	if (stages.size > 0) return mergeFromIndex(stages);
	process.exitCode = close(cliOption('since'));
}

module.exports = { DRIVER, isWaiting, mergeRecords, readCommon, settle };

if (require.main === module) main(process.argv.slice(2));
