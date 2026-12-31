// tools/test/lib/ubuntu-archive-steps.cjs
/** The steps that keep the Ubuntu archives a job installs between runs, as a job must call them. */
'use strict';

const YAML = require('yaml');
const pipeline = require('../ci-pipeline.cjs');
const { rel } = require('../../lib/repo-paths.cjs');

const ACTIONS_REL = `${rel('github')}/actions`;
const RESTORE = `./${ACTIONS_REL}/restore-ubuntu-archives`;
const KEEP = `./${ACTIONS_REL}/save-ubuntu-archives`;

/** Keeps nothing when the archives were not asked for: the job stopped before, or skipped them. */
const RESTORED = "${{ !cancelled() && steps.archives.outcome == 'success' }}";

/** The set of the browsers' archives. */
const BROWSERS = 'shared-ui';

/** The restore call of a browser job; one that keeps the archives afterwards names it. */
function restoreStep(id) {
	const name = "Restore the browsers' Ubuntu archives";
	const call = { uses: RESTORE, with: { set: BROWSERS } };
	return id ? { name, id, ...call } : { name, ...call };
}

const KEEP_STEP = {
	name: "Keep the browsers' Ubuntu archives",
	if: '${{ !cancelled() }}',
	uses: KEEP,
	with: { set: BROWSERS, matched_key: '${{ steps.browser-archives.outputs.matched_key }}' }
};

/** The jobs that keep the archives they installed, their step that does it, and its condition. */
const KEEPERS = (common, linux, entry, release) => [
	[common, 'common-e2e', KEEP_STEP.name, KEEP_STEP.if],
	[common, 'common-testbuild', KEEP_STEP.name, KEEP_STEP.if],
	[common, 'shared-validation', "Keep the lots' Ubuntu archives", RESTORED],
	[linux, 'e2e-linux', "Keep the row's Ubuntu archives", '${{ !cancelled() }}'],
	[entry, 'windows-load'],
	[entry, 'android', "Keep the Android tools' Ubuntu archives", RESTORED],
	[release, 'android-apk', "Keep the Android tools' Ubuntu archives", RESTORED],
	[release, 'phone-files-read', "Keep the Android tools' Ubuntu archives", RESTORED]
];

/**
 * The conditions of those steps, the action's own included. They run also after a
 * stopped install, so the next run resumes it (2026-11-05).
 */
function conditions(...workflows) {
	return KEEPERS(...workflows).flatMap(([workflow, job, name, condition]) => [
		...(name ? [[workflow, job, name, condition]] : []),
		[workflow, job, 'Name the used Ubuntu archive set', '${{ !cancelled() }}'],
		[
			workflow,
			job,
			'Save the Ubuntu archive cache',
			"${{ !cancelled() && steps.used.outputs.count != '0' && steps.used.outputs.key != inputs.matched_key }}"
		]
	]);
}

/** Leaves each job the steps it declares: the loader lists an action's own after its call. */
function keepDeclaredSteps(...jobs) {
	const unrolled = new Set(
		pipeline
			.actions()
			.filter((action) => [RESTORE, KEEP].includes(`./${action.rel.replace(/\/action\.yml$/, '')}`))
			.flatMap(({ text }) => [...text.matchAll(/^ {4}- name: (.+)$/gm)].map((match) => match[1]))
	);
	for (const job of jobs) job.steps = job.steps.filter((step) => !unrolled.has(step.name));
}

/** The steps that judge the site, which no condition may skip: keeping archives judges nothing. */
function judgedSteps(job) {
	return job.steps.filter((step) => step.name !== KEEP_STEP.name);
}

/** The installs too long to fetch again at each run, by the set that holds their archives. */
const HEAVY = {
	[BROWSERS]: /install-playwright\.cjs (.+)/,
	'native-tools': /ubuntu_apt\.py" (.*\bclang\b.*)/,
	'screen-reader': /ubuntu_apt\.py" (.*\borca\b.*)/,
	wine: /ubuntu_apt\.py" (.*\bwine\b.*)/,
	android: /ubuntu_apt\.py"? (.*"\$\{packages\[@\]\}")/
};

/** What one step list does with one set: the packages it installs, and where it restores and keeps them. */
function useOf(set, steps) {
	const calls = (action) =>
		steps.findIndex((step) => step.uses === action && step.with?.set === set);
	const line = steps.map((step) => HEAVY[set].exec(step.run ?? '')?.[1]);
	const install = line.findIndex(Boolean);
	const [restored, kept] = [RESTORE, KEEP].map(calls);
	const found = steps[restored]?.id;
	return {
		install,
		packages: line[install],
		restored: restored !== -1 && restored < install,
		keeps: kept !== -1,
		wellKept:
			kept > install &&
			steps[kept].with.matched_key === `\${{ steps.${found}.outputs.matched_key }}`
	};
}

/**
 * The long installs that fetch every archive again, or spoil the set another job reads.
 * @param {{rel: string, text: string}[]} files Workflows and composite actions.
 * @returns {string[]} One sentence for each fault.
 */
function archiveProblems(files) {
	const problems = [];
	const lists = files.flatMap(({ rel, text }) => {
		const { jobs, runs } = YAML.parse(text);
		return Object.entries(jobs ?? { action: runs }).map(([job, body]) => ({
			where: `${rel} ${job}`,
			steps: body.steps ?? []
		}));
	});
	for (const set of Object.keys(HEAVY)) {
		const uses = lists
			.map(({ where, steps }) => ({ where, ...useOf(set, steps) }))
			.filter(({ install }) => install !== -1);
		const kept = new Set(uses.filter(({ keeps }) => keeps).map(({ packages }) => packages));
		if (kept.size !== 1) problems.push(`${set}: ${kept.size} package lists are kept, not one`);
		for (const { where, restored, keeps, wellKept, packages } of uses) {
			if (!restored) problems.push(`${where}: ${set} is not restored before its install`);
			if (kept.has(packages) && !wellKept)
				problems.push(`${where}: ${set} is ${keeps ? 'kept wrongly' : 'not kept'}`);
		}
	}
	return problems;
}

module.exports = {
	archiveProblems,
	ACTIONS_REL,
	KEEP_STEP,
	restoreStep,
	conditions,
	keepDeclaredSteps,
	judgedSteps
};
