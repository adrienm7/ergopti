// tools/ci/runner/finished-branches.cjs

/**
 * ==============================================================================
 * MODULE: Finished Branches
 * DESCRIPTION:
 * Finds the remote branches whose work is on dev and removes them once nobody
 * has pushed to them for a day.
 *
 * FEATURES & RATIONALE:
 * 1. Work is never lost: a branch goes only when dev already holds it, by one of
 *    three proofs. Its commits are ancestors of dev, every patch is on dev under
 *    another id, or every file ends in a version dev has held since they parted
 *    (a squashed branch). Any other branch is listed and kept.
 * 2. The age is that of the last push GitHub recorded, not a commit's date: a
 *    commit written yesterday may have been pushed a minute ago. No record, no
 *    removal.
 * 3. A push that arrives meanwhile wins: the removal names the commit it judged,
 *    and Git refuses it when the branch has moved.
 * 4. Pure core: the decision takes plain data, so the gate proves it without
 *    GitHub.
 *
 * USAGE:  node finished-branches.cjs list    every branch and its verdict
 *         node finished-branches.cjs remove  removes the finished ones
 *         (complete clone with every branch fetched; needs GH_TOKEN and
 *         GITHUB_REPOSITORY, and remove a Git credential that may push)
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const repoPaths = require('../../lib/repo-paths.cjs');

const TRUNK = 'dev';
/**
 * Branches that serve for ever: the two trunks, what GitHub Pages, Sparkle and the phone keyboards read, and the
 * sessions' notebook.
 */
const LASTING = Object.freeze([
	'main',
	TRUNK,
	'gh-pages',
	'sparkle-appcasts',
	'language-files',
	'coordination'
]);
const QUIET_MS = 24 * 60 * 60 * 1000;
const PAGE_SIZE = 100;
const MAX_OUTPUT = 512 * 1024 * 1024;
/** A generated file differs with the trunk it was generated on, whatever the work. */
const GENERATED = /(^|\/)_generated\//;
const REMOTE = 'refs/remotes/origin/';

// ============================
// ======= Decision ===========
// ============================

/**
 * Says whether a branch goes.
 * @param {object} branch
 * @param {string} branch.name Branch name.
 * @param {string|null} branch.proof Why its work is on the trunk, null when it is not proven.
 * @param {boolean} branch.open Whether an open pull request uses it.
 * @param {string|null} branch.pushedAt ISO date of its last push, null when GitHub has none.
 * @param {number} now Milliseconds since the epoch.
 * @returns {{remove: boolean, reason: string}} The verdict.
 */
function verdict({ name, proof, open, pushedAt }, now) {
	const keep = (reason) => ({ remove: false, reason });
	if (LASTING.includes(name)) return keep('lasting branch');
	if (open) return keep('open pull request');
	if (!proof) return keep(`holds work ${TRUNK} does not have`);
	const pushed = Date.parse(pushedAt ?? '');
	if (Number.isNaN(pushed)) return keep('last push unknown');
	if (now - pushed < QUIET_MS) return keep('pushed less than a day ago');
	return { remove: true, reason: proof };
}

// ============================
// ======= Proof ==============
// ============================

/** Runs Git and refuses any failure. */
function git(args, cwd) {
	const run = spawnSync('git', args, { cwd, encoding: 'utf8', maxBuffer: MAX_OUTPUT });
	if (run.error) throw run.error;
	if (run.status !== 0) throw new Error(`git ${args[0]}: ${run.stderr.trim()}`);
	return run.stdout;
}

/**
 * Makes the reader of proofs of one checkout.
 * @param {string} cwd The checkout.
 * @param {string} trunk Revision of the trunk.
 * @returns {(tip: string) => {proof: string|null, missing: string[]}} The proof that the
 *   trunk holds a tip, or the files whose last version it never held.
 */
function proofReader(cwd, trunk) {
	const heldSince = new Map();
	const held = (base) => {
		if (!heldSince.has(base)) {
			const objects = git(['rev-list', '--objects', `${base}..${trunk}`], cwd).split('\n');
			heldSince.set(base, new Set(objects.map((line) => line.split(' ')[0])));
		}
		return heldSince.get(base);
	};
	const present = new Set(git(['ls-tree', '-r', '-z', '--name-only', trunk], cwd).split('\0'));
	return (tip) => {
		if (git(['rev-list', '--count', `${trunk}..${tip}`], cwd).trim() === '0')
			return { proof: `every commit is on ${TRUNK}`, missing: [] };
		const patches = git(
			['rev-list', '--cherry-pick', '--right-only', '--no-merges', '--count', `${trunk}...${tip}`],
			cwd
		);
		if (patches.trim() === '0') return { proof: `every patch is on ${TRUNK}`, missing: [] };
		const base = git(['merge-base', trunk, tip], cwd).trim();
		const rows = git(['diff', '--raw', '--no-renames', '--abbrev=40', '-z', base, tip], cwd).split(
			'\0'
		);
		const missing = [];
		for (let at = 0; at + 1 < rows.length; at += 2) {
			const [, , , blob, status] = rows[at].split(' ');
			const file = rows[at + 1];
			if (GENERATED.test(file)) continue;
			if (status === 'D' ? present.has(file) : !held(base).has(blob)) missing.push(file);
		}
		const proof = missing.length ? null : `every file ended on ${TRUNK} in this version`;
		return { proof, missing };
	};
}

// ============================
// ======= GitHub =============
// ============================

/** Reads the GitHub API with the gh client, refusing any failure. */
function api(path) {
	const run = spawnSync('gh', ['api', path], { encoding: 'utf8', maxBuffer: MAX_OUTPUT });
	if (run.error) throw run.error;
	if (run.status !== 0) throw new Error(`gh api ${path}: ${run.stderr.trim()}`);
	return JSON.parse(run.stdout);
}

/** The branches the open pull requests of this repository use, as source or target. */
function openBranches(root) {
	const names = new Set();
	for (let page = 1; ; page++) {
		const part = api(`${root}/pulls?state=open&per_page=${PAGE_SIZE}&page=${page}`);
		for (const { head, base } of part) names.add(head.ref).add(base.ref);
		if (part.length < PAGE_SIZE) return names;
	}
}

/** The date of the last push to a branch, null when GitHub has no record of one. */
function lastPush(root, name) {
	const ref = encodeURIComponent(`refs/heads/${name}`);
	return api(`${root}/activity?ref=${ref}&per_page=1`)[0]?.timestamp ?? null;
}

function main([command]) {
	const repository = process.env.GITHUB_REPOSITORY;
	if (!/^[\w.-]+\/[\w.-]+$/.test(repository ?? '')) throw new Error('GITHUB_REPOSITORY is not set');
	if (!['list', 'remove'].includes(command)) throw new Error('usage: list | remove');
	const cwd = repoPaths.REPO_ROOT;
	const root = `repos/${repository}`;
	const open = openBranches(root);
	const prove = proofReader(cwd, `${REMOTE}${TRUNK}`);
	const now = Date.now();
	const refs = git(['for-each-ref', '--format=%(objectname) %(refname)', REMOTE], cwd);
	for (const line of refs.trim().split('\n')) {
		const [tip, ref] = line.split(' ');
		const name = ref.slice(REMOTE.length);
		if (name === 'HEAD') continue;
		const lasting = LASTING.includes(name);
		const { proof, missing } = lasting ? { proof: null, missing: [] } : prove(tip);
		const pushedAt = proof ? lastPush(root, name) : null;
		const { remove, reason } = verdict({ name, proof, open: open.has(name), pushedAt }, now);
		const files = missing.length ? `${missing.length} files, first ${missing[0]}` : '';
		console.log([remove ? 'remove' : 'keep', name, tip, reason, files].join('\t'));
		if (remove && command === 'remove')
			git(
				['push', `--force-with-lease=refs/heads/${name}:${tip}`, 'origin', `:refs/heads/${name}`],
				cwd
			);
	}
}

if (require.main === module) main(process.argv.slice(2));

module.exports = { LASTING, QUIET_MS, proofReader, verdict };
