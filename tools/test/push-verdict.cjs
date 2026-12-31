// tools/test/push-verdict.cjs

/**
 * ==============================================================================
 * MODULE: Reusable Pre-Push Verdict
 * DESCRIPTION:
 * Lets the pre-push hook reuse a passing verify-change verdict when the same
 * patches are pushed again after a rebase, instead of re-running hours of
 * gates on an identical change.
 *
 * ROOT CAUSE ENCODED:
 * On 2026-12-18 pushes were refused after multi-hour pre-push runs because dev
 * moved meanwhile; the rebased push then re-ran every gate on the same patch.
 *
 * FEATURES & RATIONALE:
 * 1. A verdict is keyed on the stable patch-ids of the pushed commits (git
 *    patch-id --verbatim), which a rebase that applies cleanly keeps, and holds
 *    the gates that passed, the verified base and the patch's files. The identity
 *    counts the blanks, which move a Python line into another block and which the
 *    format gate judges, and what a merge commit holds beyond its two sides.
 * 2. It is reused only when the new base descends from the verified one. The
 *    gates re-run are those the current plan selects that the verdict lacks,
 *    plus those the upstream changes touching the patch's files select; when
 *    upstream touched none of them and the plan is unchanged, nothing runs.
 * 3. overlap tells the hook whether a remote that moved during the run
 *    touched the patch's files, so it can rebase and push instead of failing.
 * 4. base names the pushed commit a working branch is measured from
 *    (lib/push-base.cjs).
 * 5. The store lives in the Git common directory, never in the tree.
 * 6. The patch of the range goes through a file, never through memory: one commit
 *    of word data weighed 512 MB, more than any one git call may give.
 * ==============================================================================
 */

'use strict';

require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();

const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { pushBase } = require('./lib/push-base.cjs');

// Verdicts kept per checkout; the oldest go first.
const MAX_VERDICTS = 50;
const STORE_NAME = 'ergopti-push-verdicts.json';
const GATE_PATTERN = /^[a-z0-9][a-z0-9-]*$/;

/**
 * The most output one git call may give: what Node can hold. The patch of a branch can
 * pass it: on 2026-12-28 one commit of word data weighed 512 MB, and the planner stopped
 * every push of its branch. The patch goes through a file.
 */
const GIT_OUTPUT_MOST = Number.POSITIVE_INFINITY;

/** Runs git in a checkout and returns its output. */
function git(cwd, args, most = GIT_OUTPUT_MOST) {
	return execFileSync('git', args, {
		cwd,
		encoding: 'utf8',
		maxBuffer: most,
		stdio: 'pipe'
	});
}

/** Resolves a revision to its full commit SHA, failing on anything else. */
function commitOf(cwd, revision) {
	return git(cwd, ['rev-parse', '--verify', '--end-of-options', revision + '^{commit}']).trim();
}

/**
 * Whether one commit is an ancestor of another (or the same). A commit this checkout
 * no longer has, such as the base of a branch rebased and collected since, is none:
 * every caller then trusts nothing, and the record of a passing push goes on.
 */
function isAncestor(cwd, ancestor, descendant) {
	try {
		git(cwd, ['merge-base', '--is-ancestor', ancestor, descendant]);
		return true;
	} catch {
		return false;
	}
}

/** The files a revision range changes, sorted. */
function filesBetween(cwd, from, to) {
	return git(cwd, ['diff', '--name-only', '--no-renames', '-z', from, to])
		.split('\0')
		.filter(Boolean)
		.sort();
}

/**
 * The patch-ids of a range's commits, as git patch-id lists them, the patch
 * written to a file in between. A merge counts for what it holds that merging its
 * parents does not give (--remerge-diff), so one that applied cleanly adds nothing.
 * @param {string} cwd Checkout root.
 * @param {string} base Verified base.
 * @param {string} head Pushed head.
 * @param {number} most The most output one git call may give.
 * @returns {string} One line for each commit.
 */
function rangePatchIds(cwd, base, head, most) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-push-patch-'));
	const file = path.join(folder, 'range.patch');
	try {
		git(
			cwd,
			[
				'log',
				'-p',
				'--remerge-diff',
				'--no-color',
				'--no-ext-diff',
				'--output=' + file,
				base + '..' + head
			],
			most
		);
		const patch = fs.openSync(file, 'r');
		try {
			return execFileSync('git', ['patch-id', '--verbatim'], {
				cwd,
				encoding: 'utf8',
				maxBuffer: most,
				stdio: [patch]
			});
		} finally {
			fs.closeSync(patch);
		}
	} finally {
		fs.rmSync(folder, { recursive: true });
	}
}

/**
 * The patch identity of a pushed range: the sorted patch-ids of its commits
 * (rangePatchIds), the hash that keys the verdict, and the files they touch.
 * @param {string} cwd Checkout root.
 * @param {string} base Verified base.
 * @param {string} head Pushed head.
 * @param {number} [most] The most output one git call may give.
 * @returns {{key: string, patchIds: string[], files: string[]}}
 */
function patchIdentity(cwd, base, head, most = GIT_OUTPUT_MOST) {
	const patchIds = rangePatchIds(cwd, base, head, most)
		.split('\n')
		.filter(Boolean)
		.map((line) => line.split(' ')[0])
		.sort();
	if (patchIds.length === 0)
		throw new Error('The pushed range ' + base + '..' + head + ' has no patch.');
	const files = [
		...new Set(
			git(cwd, [
				'log',
				'--remerge-diff',
				'--name-only',
				'--no-renames',
				'--format=',
				base + '..' + head
			])
				.split('\n')
				.filter(Boolean)
		)
	].sort();
	const key = crypto.createHash('sha256').update(JSON.stringify(patchIds)).digest('hex');
	return { key, patchIds, files };
}

/** The verdict store path of a checkout. */
function storePath(cwd) {
	const common = git(cwd, ['rev-parse', '--path-format=absolute', '--git-common-dir']).trim();
	return path.join(common, STORE_NAME);
}

/** Reads the store; a missing file is an empty store, a malformed one an error. */
function readStore(cwd) {
	const file = storePath(cwd);
	if (!fs.existsSync(file)) return { schema_version: 1, verdicts: [] };
	const store = JSON.parse(fs.readFileSync(file));
	if (!store || store.schema_version !== 1 || !Array.isArray(store.verdicts))
		throw new Error('Malformed push verdict store: ' + file);
	return store;
}

/** Writes the store atomically. */
function writeStore(cwd, store) {
	const file = storePath(cwd);
	const temporary = `${file}.${process.pid}.tmp`;
	fs.writeFileSync(temporary, JSON.stringify(store, null, '\t') + '\n');
	fs.renameSync(temporary, file);
}

/** Validates a gate list. */
function gateList(gates) {
	if (!Array.isArray(gates) || gates.some((gate) => !GATE_PATTERN.test(gate)))
		throw new Error('Invalid gate list: ' + JSON.stringify(gates));
	return [...new Set(gates)].sort();
}

/**
 * Records a passing verdict of a range; a verdict of the same patches merges
 * its gates (a partial re-run adds what it ran).
 * @param {string} cwd Checkout root.
 * @param {string} base Verified base.
 * @param {string} head Pushed head.
 * @param {string[]} gates Gates that passed.
 * @param {() => string} [now] Clock seam.
 */
function record(cwd, base, head, gates, now = () => new Date().toISOString()) {
	const baseSha = commitOf(cwd, base);
	const identity = patchIdentity(cwd, baseSha, commitOf(cwd, head));
	const store = readStore(cwd);
	const previous = store.verdicts.find((verdict) => verdict.key === identity.key);
	const kept = previous && isAncestor(cwd, previous.base, baseSha) ? previous.gates : [];
	const verdict = {
		key: identity.key,
		patch_ids: identity.patchIds,
		files: identity.files,
		base: baseSha,
		gates: gateList([...kept, ...gateList(gates)]),
		recorded_at: now()
	};
	store.verdicts = [verdict, ...store.verdicts.filter((entry) => entry.key !== identity.key)].slice(
		0,
		MAX_VERDICTS
	);
	writeStore(cwd, store);
	return verdict;
}

/**
 * Decides what a push must run.
 * @param {string} cwd Checkout root.
 * @param {string} base Base of the push.
 * @param {string} head Pushed head.
 * @param {(range: string, files: string[]|null, textRange: string) => string[]} selectGates
 *   Gates verify-change selects for a range, or for given files of it.
 * @returns {{decision: 'full'|'reuse'|'gates', gates: string[], reason: string}}
 */
function plan(cwd, base, head, selectGates) {
	const baseSha = commitOf(cwd, base);
	const headSha = commitOf(cwd, head);
	const identity = patchIdentity(cwd, baseSha, headSha);
	const verdict = readStore(cwd).verdicts.find((entry) => entry.key === identity.key);
	if (!verdict)
		return { decision: 'full', gates: [], reason: 'no passing verdict of these patches' };
	if (!isAncestor(cwd, verdict.base, baseSha))
		return {
			decision: 'full',
			gates: [],
			reason: 'the new base does not descend from the verified one'
		};
	const planned = selectGates(baseSha + '..' + headSha, null, baseSha + '..' + headSha);
	const missing = planned.filter((gate) => !verdict.gates.includes(gate));
	const upstream = filesBetween(cwd, verdict.base, baseSha);
	const touched = upstream.filter((file) => identity.files.includes(file));
	const touchedGates =
		touched.length === 0
			? []
			: selectGates(baseSha + '..' + headSha, touched, verdict.base + '..' + baseSha).filter(
					(gate) => planned.includes(gate)
				);
	const gates = gateList([...missing, ...touchedGates]);
	const reason =
		upstream.length +
		' upstream file(s) since the verified base, ' +
		touched.length +
		' of them in the patch' +
		(missing.length ? '; gates new to the plan: ' + missing.join(', ') : '');
	return gates.length === 0
		? { decision: 'reuse', gates: [], reason }
		: { decision: 'gates', gates, reason };
}

/**
 * The patch files a moved remote touched: the files changed from the
 * verified remote to the new one that the pushed range also changes.
 * @param {string} cwd Checkout root.
 * @param {string} oldRemote Remote head the push was verified against.
 * @param {string} newRemote Remote head now.
 * @param {string} base Base of the pushed range.
 * @param {string} head Pushed head.
 * @returns {string[]}
 */
function overlap(cwd, oldRemote, newRemote, base, head) {
	const from = commitOf(cwd, oldRemote);
	const to = commitOf(cwd, newRemote);
	if (!isAncestor(cwd, from, to)) throw new Error('The remote was rewritten, not advanced.');
	const patch = new Set(patchIdentity(cwd, commitOf(cwd, base), commitOf(cwd, head)).files);
	return filesBetween(cwd, from, to).filter((file) => patch.has(file));
}

/** The gates verify-change selects, through its own selector. */
function verifyChangeSelector(range, files, textRange) {
	const Verify = require('./verify-change.cjs');
	const changed = files === null ? Verify.changedFiles(range) : files;
	return [
		...Verify.selectPushGates(changed, { changedText: Verify.diffTextReader(textRange) }).keys()
	];
}

function main(argv, cwd, out) {
	const [command, ...rest] = argv;
	if (command === 'plan' && rest.length === 2) {
		const result = plan(cwd, rest[0], rest[1], verifyChangeSelector);
		console.error('pre-push verdict: ' + result.decision + ' (' + result.reason + ').');
		out(
			result.decision === 'gates'
				? 'gates=' + result.gates.join(',') + '\n'
				: result.decision + '\n'
		);
	} else if (command === 'record' && rest.length === 3) {
		const { gates } = JSON.parse(fs.readFileSync(rest[2]));
		record(cwd, rest[0], rest[1], gates);
	} else if (command === 'base' && rest.length === 3) {
		const { base, files, fallbackFiles } = pushBase(cwd, ...rest);
		if (base !== rest[2])
			console.error(
				`pre-push: compared with ${base.slice(0, 10)}, already pushed: ${files} file(s) differ, not ${fallbackFiles}.`
			);
		out(base + '\n');
	} else if (command === 'overlap' && rest.length === 4) {
		out(overlap(cwd, ...rest).join('\n') + '\n');
	} else {
		throw new Error(
			'Usage: push-verdict base <remote> <head> <fallback> | plan <base> <head> | record <base> <head> <gates.json> | overlap <old-remote> <new-remote> <base> <head>'
		);
	}
}

if (require.main === module) {
	try {
		main(process.argv.slice(2), process.cwd(), (text) => process.stdout.write(text));
	} catch (error) {
		console.error('push-verdict: ' + error.message);
		process.exitCode = 1;
	}
}

module.exports = { patchIdentity, record, plan, overlap, readStore, storePath, MAX_VERDICTS };
