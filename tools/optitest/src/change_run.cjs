// src/change_run.cjs

/**
 * ==============================================================================
 * MODULE: Run Of A Change
 * DESCRIPTION:
 * Runs the checks a change needs, keeps what already passed, and says whether a red is
 * the change's own.
 *
 * FEATURES & RATIONALE:
 * 1. The groups marked `first` run alone, and a red of theirs stops the run: they are
 *    quick, and the rest would have to run again after the correction.
 * 2. A red runs again alone, then on the base: only one the change made stops it.
 * 3. A result is kept for the commit it was made on, and for the next one when nothing
 *    changed since reaches its check. A check that reads what no record says, or whose
 *    record is partial, is never kept from one commit to the next.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { createBaseWorktree } = require('./base_checkout.cjs');
const { createCarrier } = require('./carrier.cjs');
const Evidence = require('./evidence.cjs');
const { createGuard } = require('./guard.cjs');
const { NAME, temporaryPrefix } = require('./identity.cjs');
const { hostJobs } = require('./job_slots.cjs');
const { runChecks } = require('./runner.cjs');
const { unrecordedChanges } = require('./tree_changes.cjs');
const { readsUnseen } = require('./unseen.cjs');
const { classifyFailures, describeVerdict, watchTrackedFiles } = require('./verdict.cjs');

const UNIT = 'checks';
const MARKS = { skipped: 'SKIPPED:', measured: 'MEASURED:' };
const SHARED = ['node_modules'];
// A check names no tool it needs.
const NOTHING = () => [];

/** Whether a check depends on more than the files its record names. */
const looksBeyond =
	({ record, sourcesOf }) =>
	(check) =>
		check.always ||
		record.checks[check.id]?.partial === true ||
		sourcesOf(check).some(({ source }) => readsUnseen(source));

/** The results this host already has for the commit under test. */
function openResults(session, { start, files }) {
	const { root, configuration, planner, sourcesOf, trunk, git } = session;
	const isBeyond = looksBeyond(session);
	const byId = new Map(configuration.checks.map((check) => [check.id, check]));
	const isBound = (_, id) => isBeyond(byId.get(id));
	const texts = configuration.checks.flatMap((check) =>
		sourcesOf(check).map(({ source }) => source)
	);
	const host = Evidence.hostFingerprint(process.env, (name) =>
		texts.some((text) => text.includes(name))
	);
	const since = {
		changedSince(commit) {
			try {
				return git(['diff', '--name-only', '--no-renames', '-z', `${commit}..HEAD`])
					.split('\0')
					.filter(Boolean);
			} catch {
				// The commit was rewritten away and collected: it proves nothing here.
				return null;
			}
		},
		reached(commit, changed) {
			if (unrecordedChanges(root, `${commit}..HEAD`).length > 0) return () => true;
			const { selected, unjudged } = planner.plan(changed);
			return (_, id) => selected.has(id) || unjudged.includes(id) || isBeyond(byId.get(id));
		}
	};
	const kept = Evidence.openEvidence({
		root,
		range: `${start}..HEAD`,
		files,
		integration: `refs/remotes/${trunk}`,
		host,
		isBound,
		carrierOf: (earlier) => createCarrier({ earlier, files, isBound, ...since })
	});
	return { kept, base: Evidence.openBaseResults({ root, base: start, host }) };
}

/** Runs some checks in a checkout and returns those that are red. */
async function runIn(root, checks, { say, jobs, guard = null, title, journals }) {
	const parent = journals ?? os.tmpdir();
	fs.mkdirSync(parent, { recursive: true });
	const folder = fs.mkdtempSync(path.join(parent, temporaryPrefix('run')));
	const { results } = await runChecks(checks, {
		root,
		folder,
		jobs,
		guard: guard?.(folder) ?? null,
		header: { suite: NAME },
		secondsOf: ({ seconds }) => seconds,
		marks: MARKS,
		words: { title, noun: 'check' },
		say
	});
	const red = results.filter(({ isGreen }) => !isGreen).map(({ check }) => check);
	// The output of a red one stays for whoever repairs it.
	if (red.length === 0 && !journals) fs.rmSync(folder, { recursive: true });
	return red;
}

/** Which of these checks are red on the base; one the base does not have is not. */
async function redOnBase(session, start, checks, { results, say }) {
	const { root, git, sourcesOf } = session;
	const known = new Map(checks.map((check) => [check.id, results.get(UNIT, check.id)]));
	const asked = checks.filter((check) => known.get(check.id) === null);
	if (asked.length > 0) {
		const common = git(['rev-parse', '--path-format=absolute', '--git-common-dir']).trim();
		const folder = path.join(path.basename(common), `${NAME}-base`);
		const base = createBaseWorktree(root, start, { folder, shared: SHARED });
		try {
			const isThere = ({ file, depth }) => depth > 0 || fs.existsSync(path.join(base.root, file));
			const present = asked.filter((check) => sourcesOf(check).every(isThere));
			const red = await runIn(base.root, present, { say, jobs: 1, title: 'On the base' });
			for (const check of present) known.set(check.id, red.includes(check) ? 'red' : 'green');
			results.record(UNIT, Object.fromEntries(present.map(({ id }) => [id, known.get(id)])));
		} finally {
			base.dispose();
		}
	}
	return {
		failed: checks.map(({ id }) => id).filter((id) => known.get(id) === 'red'),
		unknown: []
	};
}

/** Runs one stage; whether the change made none of its reds. */
async function runStage(session, { start }, checks, { kept, base, say, title, journals }) {
	const { root, planner } = session;
	const guard = (folder) =>
		createGuard({ root, folder, selects: planner.selects, recordCommand: `${NAME} record` });
	const changedFiles = watchTrackedFiles(root);
	const red = await runIn(root, checks, { say, jobs: hostJobs(), guard, title, journals });
	kept?.record(
		UNIT,
		checks.filter((check) => !red.includes(check)).map(({ id }) => id)
	);
	if (red.length === 0) return true;
	const alone = await runIn(root, red, { say, jobs: 1, guard, title: 'The red ones again, alone' });
	const baseline = await redOnBase(session, start, alone, { results: base, say });
	const verdict = classifyFailures({
		failed: red.map(({ id }) => id),
		requiresOf: NOTHING,
		missing: NOTHING,
		retry: () => alone.map(({ id }) => id),
		baseline: () => baseline,
		changedFiles
	});
	for (const line of describeVerdict(verdict)) say(line);
	return verdict.blocking.length === 0;
}

/**
 * Runs what a change needs.
 * @param {object} session openSession's.
 * @param {{start: string, files: string[]}} change Its change.
 * @param {Set<string>} ids The checks it needs.
 * @param {{isFresh: boolean, journals?: string, say: (line: string) => void}} options `isFresh`
 *   runs again what already passed; `journals` is the folder that keeps the timings.
 * @returns {Promise<boolean>} Whether the change made no red.
 */
async function runChange(session, change, ids, { isFresh, journals, say }) {
	const { checks, groups } = session.configuration;
	const { kept, base } = openResults(session, change);
	const here = isFresh ? new Set() : (kept?.passed(UNIT) ?? new Set());
	const open = [...ids].filter((id) => !here.has(id));
	const carried = isFresh ? new Map() : (kept?.carried(UNIT, open) ?? new Map());
	const reuse = Evidence.describeReuse(ids.size - open.length, carried);
	if (reuse) say(`${reuse}; not run again.`);
	const left = checks.filter(({ id }) => ids.has(id) && !here.has(id) && !carried.has(id));
	kept?.record(UNIT, [...carried.keys()]);
	const isFirst = ({ group }) => group !== null && groups[group].first === true;
	const stages = [
		['Checks that stop the run', left.filter(isFirst)],
		['Checks of this change', left.filter((check) => !isFirst(check))]
	];
	for (const [title, stage] of stages) {
		if (stage.length === 0) continue;
		if (!(await runStage(session, change, stage, { kept, base, say, title, journals })))
			return false;
	}
	return true;
}

module.exports = { runChange };
