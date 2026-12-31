// tools/test/test-ci-run-timing.cjs

/**
 * ==============================================================================
 * MODULE: CI Run Timing Command Test
 * DESCRIPTION:
 * Reads the whole text and Markdown of a planted run, then runs the command
 * with its GitHub calls answered from a file.
 *
 * ROOT CAUSE ENCODED:
 * Only a few cells of the report were read and the command was never run, so a
 * lost table, a wrong lane or an ignored --top would have gone unnoticed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const timing = require('../ci/verdicts/run-timing.cjs');
const { REPOSITORY } = require('../ci/release/site-deploy-admission.cjs');
const { assertSilentImport } = require('./lib/silent-import.cjs');

const SCRIPT = require.resolve('../ci/verdicts/run-timing.cjs');

const at = (seconds) =>
	seconds === null ? null : new Date(Date.UTC(2026, 9, 23, 1, 0, seconds)).toISOString();
/** A job row whose times are seconds after one instant. */
const job = (name, [created, started, completed], more = {}) => ({
	name,
	run_attempt: 1,
	conclusion: 'success',
	created_at: at(created),
	started_at: at(started),
	completed_at: at(completed),
	steps: [],
	...more
});
const step = (name, from, to, conclusion) => ({
	name,
	conclusion,
	started_at: at(from),
	completed_at: at(to)
});

const BUILD = job('Linux / Build', [0, 60, 660], {
	steps: [step('Set up', 60, 60, 'success'), step('Compile', 60, 125)]
});
const RUN = [
	// A partial rerun lists the job again under a later attempt, in any order.
	{ ...BUILD, run_attempt: 3, conclusion: 'rerun copy' },
	BUILD,
	{ ...BUILD, conclusion: 'twin of the first attempt' },
	job('Linux / Test', [0, 660, 665], { conclusion: null }),
	job('Lint', [null, 5, 1205], { steps: [step('Back in time', 9, 5), step('Check', 5, 610)] }),
	job('Mac / Pending', [0, 10, null]),
	job('Mac / Backwards', [0, 20, 10])
];

const TEXT = `Run wall clock: 20m 00s

Lanes (first start to last end):
   20m 00s  Lint (1 job(s))
   10m 05s  Linux (2 job(s))

Slowest jobs (elapsed, queued before start):
   20m 00s  +- queued  Lint
   10m 00s  +1m 00s queued  Linux / Build
    0m 05s  +11m 00s queued  Linux / Test

Slowest steps:
   10m 05s  Check  [Lint]
    1m 05s  Compile  [Linux / Build]
    0m 00s  Set up  [Linux / Build]
`;

const MARKDOWN = `## CI timing

Wall clock of the finished jobs: **20m 00s**

| Lane | Wall clock | Jobs |
| --- | --- | --- |
| Lint | 20m 00s | 1 |
| Linux | 10m 05s | 2 |

| Slowest job | Elapsed | Queued | Conclusion |
| --- | --- | --- | --- |
| Lint | 20m 00s | - | success |
| Linux / Build | 10m 00s | 1m 00s | success |
| Linux / Test | 0m 05s | 11m 00s | - |

| Slowest step | Job | Elapsed | Conclusion |
| --- | --- | --- | --- |
| Check | Lint | 10m 05s | - |
| Compile | Linux / Build | 1m 05s | - |
| Set up | Linux / Build | 0m 00s | success |
`;

/** `count` jobs, the longest last, each with one step. */
const many = (count) =>
	Array.from({ length: count }, (_, index) =>
		job(`job ${index}`, [0, 0, index + 1], { steps: [step('s', 0, index + 1)] })
	);

function theReportIsWholeText() {
	const summary = timing.summarize(RUN);
	assert.equal(timing.render(summary), TEXT);
	assert.equal(timing.renderMarkdown(summary), MARKDOWN);
	assert.equal(timing.clock(undefined), '-');
	const short = timing.summarize(many(16));
	assert.equal(short.jobs.length, 15);
	assert.equal(short.steps.length, 15);
	// GitHub leaves the steps out of a job it lost: the job still counts.
	const lost = timing.summarize([job('Lost', [0, 0, 5], { steps: undefined })]);
	assert.deepEqual([lost.jobs.length, lost.steps], [1, []]);
	// A job without one of its two times was never executed.
	for (const times of [
		[0, null, 5],
		[0, 5, null]
	])
		assert.deepEqual(timing.executedJobs([job('x', times)]), []);
}

function theJobsAreReadToTheEnd() {
	const seen = [];
	const read = (answers) =>
		timing.readJobs('7', (endpoint) => {
			seen.push(endpoint);
			return answers.shift();
		});
	assert.equal(
		read([
			{ total_count: 5, jobs: [1] },
			{ total_count: 5, jobs: [] }
		]).length,
		1
	);
	// A short page is not the last one: only an empty page or the full count ends it.
	assert.equal(seen.length, 2);
	assert.equal(seen[0], `repos/${REPOSITORY}/actions/runs/7/jobs?filter=all&per_page=30&page=1`);
	assert.throws(() => read([{ total_count: 1 }]), /^Error: The jobs answer has no job list\.$/);
}

function aSummaryNeedsItsRun() {
	const good = {
		GITHUB_RUN_ID: '9',
		GITHUB_REPOSITORY: 'owner/repo',
		GITHUB_STEP_SUMMARY: '/s.md'
	};
	const write = (change) =>
		timing.writeStepSummary({
			env: { ...good, ...change },
			top: 1,
			readApi: () => assert.fail('nothing is read for a refused environment'),
			append: () => assert.fail('nothing is written'),
			log: () => {}
		});
	for (const value of [undefined, '', 5])
		assert.throws(() => write({ GITHUB_STEP_SUMMARY: value }), /needs GITHUB_STEP_SUMMARY/);
	const run = /needs GITHUB_RUN_ID and GITHUB_REPOSITORY\./;
	for (const value of [undefined, '', '0', 'x'])
		assert.throws(() => write({ GITHUB_RUN_ID: value }), run, String(value));
	for (const value of [undefined, '', 'alone'])
		assert.throws(() => write({ GITHUB_REPOSITORY: value }), run, String(value));
}

/** The reader may refuse with a plain text: the summary still gives it. */
function aReasonWithoutAnErrorIsTold() {
	const written = [];
	const told = timing.writeStepSummary({
		env: { GITHUB_RUN_ID: '9', GITHUB_REPOSITORY: 'owner/repo', GITHUB_STEP_SUMMARY: '/s.md' },
		top: 1,
		readApi: () => {
			throw 'no answer\nmore';
		},
		append: (...given) => written.push(given),
		log: (line) => written.push([line])
	});
	const reason = "The run's job timings could not be read: no answer";
	assert.equal(told, false);
	assert.deepEqual(written, [
		['/s.md', `## CI timing\n\n${reason}\n`],
		[`::warning title=CI timing::${reason}`]
	]);
}

/** Answers the command's `gh api` calls with one page read from a file. */
const FAKE_GH = `require('node:child_process').execFileSync = (file, args, options) => {
	const fs = require('node:fs');
	fs.appendFileSync(process.env.GH_LOG, [file, ...args].join(' ') + '\\n');
	const answer = fs.readFileSync(process.env.GH_ANSWER, 'utf8');
	if (answer.startsWith('refuse'))
		throw Object.assign(new Error('gh: Forbidden (HTTP 403)\\nmore'), { status: 1, stderr: 'gh: Forbidden (HTTP 403)' });
	if (Buffer.byteLength(answer) > (options.maxBuffer ?? 1 << 20))
		throw Object.assign(new Error('spawnSync gh ENOBUFS'), { code: 'ENOBUFS' });
	return answer;
};\n`;

function theCommandPrintsOrSummarizes(work) {
	const preload = path.join(work, 'preload.cjs');
	fs.writeFileSync(preload, FAKE_GH);
	const answer = path.join(work, 'answer.json');
	const log = path.join(work, 'gh.log');
	const summaryFile = path.join(work, 'summary.md');
	const run = (args, jobs, env = {}) => {
		fs.writeFileSync(answer, jobs ? JSON.stringify({ total_count: jobs.length, jobs }) : 'refuse');
		fs.rmSync(summaryFile, { force: true });
		fs.rmSync(log, { force: true });
		return spawnSync(process.execPath, ['--require', preload, SCRIPT, ...args], {
			encoding: 'utf8',
			env: {
				...process.env,
				GH_ANSWER: answer,
				GH_LOG: log,
				GITHUB_RUN_ID: '9',
				GITHUB_REPOSITORY: 'owner/repo',
				GITHUB_STEP_SUMMARY: summaryFile,
				...env
			}
		});
	};
	const printed = run(['7'], RUN);
	assert.deepEqual([printed.status, printed.stdout, printed.stderr], [0, TEXT, '']);
	assert.match(fs.readFileSync(log, 'utf8'), /^gh api repos\/[^ ]+\/actions\/runs\/7\/jobs\?/);
	// An answer well past Node's default megabyte is read whole.
	const long = run(['7'], [...RUN, job('pad', [0, 0, null], { note: 'x'.repeat(3 << 20) })]);
	assert.deepEqual([long.status, long.stdout], [0, TEXT]);
	// One past the sixteen megabytes it accepts is refused, never cut short.
	const shell = Buffer.byteLength(JSON.stringify({ total_count: 1, jobs: [{ note: '' }] }));
	const padded = (bytes) => [{ note: 'x'.repeat(bytes - shell) }];
	assert.match(run(['7'], padded((16 << 20) + 1)).stderr, /ENOBUFS/);
	assert.doesNotMatch(run(['7'], padded(16 << 20)).stderr, /ENOBUFS/);
	const rows = (result) => result.stdout.split('Slowest jobs')[1].split('Slowest steps')[0];
	const listed = (result) => rows(result).match(/queued  job/g).length;
	assert.equal(listed(run(['7'], many(16))), 15);
	assert.equal(listed(run(['7', '--top', '1'], many(16))), 1);
	assert.equal(listed(run(['7', '--top', '16'], many(16))), 16);
	const summarized = (args) => {
		const result = run(args, many(41));
		assert.equal(result.status, 0, result.stderr);
		assert.equal(result.stdout, '');
		const table = fs.readFileSync(summaryFile, 'utf8').split('| Slowest job |')[1];
		return table.split('| Slowest step |')[0].match(/^\| job /gm).length;
	};
	assert.equal(summarized(['--step-summary']), 40);
	assert.equal(summarized(['--step-summary', '--top', '2']), 2);
	assert.equal(summarized(['--top', '3', '--step-summary']), 3);
	assert.match(fs.readFileSync(log, 'utf8'), /repos\/owner\/repo\/actions\/runs\/9\/jobs/);
	const unread = run(['--step-summary'], null);
	assert.equal(unread.status, 0, unread.stderr);
	assert.match(unread.stdout, /^::warning title=CI timing::.+could not be read: .*403/);
	assert.ok(!unread.stdout.includes('more'));
	assert.doesNotMatch(unread.stdout, /could not be read: Error:/);
	assert.match(fs.readFileSync(summaryFile, 'utf8'), /^## CI timing\n\n.+could not be read: /);
	for (const args of [[], ['x'], ['0'], ['--top', '2', '7'], ['7', '--top', '0'], ['7', '--top']]) {
		const refused = run(args, RUN);
		assert.equal(refused.status, 1, args.join(' '));
		assert.match(refused.stderr, /^usage: run-timing\.cjs <run-id> \[--top N\]/, args.join(' '));
		assert.equal(refused.stdout, '');
	}
	assertSilentImport(SCRIPT);
}

const work = fs.mkdtempSync(path.join(os.tmpdir(), 'run-timing-'));
try {
	theReportIsWholeText();
	theJobsAreReadToTheEnd();
	aSummaryNeedsItsRun();
	aReasonWithoutAnErrorIsTold();
	theCommandPrintsOrSummarizes(work);
	console.log('PASS run timing: the whole report, and the command in both modes');
} finally {
	fs.rmSync(work, { recursive: true, force: true });
}
