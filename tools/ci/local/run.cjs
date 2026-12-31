// tools/ci/local/run.cjs

/**
 * ==============================================================================
 * MODULE: The CI On This Host
 * DESCRIPTION:
 * Runs on a Linux host with Docker the jobs of the CI a range of commits would
 * start, several at a time, before the branch reaches GitHub. The pre-push hook
 * runs the gates; this runs the jobs themselves, installations included.
 *
 * FEATURES & RATIONALE:
 * 1. The CI plans: its own "Release plan" job reads the range and says which
 *    lanes, rows and lots it touches, here as there.
 * 2. A job green on a commit is not run again on that commit. Only a clean copy
 *    of the commit is tested, so nothing else can change its result.
 * 3. The Windows unit tests run whole under Wine beside their rows (wine-suite.cjs).
 * 4. What did not run is printed with its reason, and the run is then never
 *    called green: it ends with its own exit code.
 *
 * USAGE:
 *     npm run ci:local                                  what HEAD adds to origin/dev
 *     npm run ci:local -- --range=<commit>..<commit>
 *     npm run ci:local -- --complete                    every job, as a manual run
 *     npm run ci:local -- --only='^linux/install'       these jobs and what they need
 *     npm run ci:local -- --only='^linux/install' --row=Flatpak
 *                                                       only the rows of it with this name
 *     npm run ci:local -- --again --jobs=2 --keep       no reuse, two at once, folders kept
 *
 * EXIT CODES: 0 every job ran green, 1 a job is red, 2 green but not everything ran.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { createHash } = require('node:crypto');
const { execFileSync } = require('node:child_process');
const repoPaths = require('#paths');
const { cliOption } = require('../../lib/host/cli-option.cjs');
const { isolatedGitEnv } = require('../../test/lib/isolated-git-env.cjs');
const Slots = require('../../test/lib/job-slots.cjs');
const { SHELF } = require('./actions.cjs');
const { docker, emptyFolder, openBox } = require('./job-box.cjs');
const { STATE, walkPipeline, wantedJobs } = require('./pipeline.cjs');
const { runJob } = require('./run-job.cjs');
const WineSuite = require('./wine-suite.cjs');

const ROOT = repoPaths.REPO_ROOT;
const ENTRY = repoPaths.rel('github.workflows', 'ci.yml');
/** Out of the repository: a checkout below node_modules is taken for an installed package. */
const CACHE = path.join(
	process.env.XDG_CACHE_HOME || path.join(os.homedir(), '.cache'),
	'ergopti-ci-local'
);
/** A person's /tmp may be memory: a job writes gigabytes. */
const JOB_FOLDERS = `/var/tmp/ergopti-ci-${os.userInfo().username}`;
const JOB_NAME_LENGTH = 8;
const { hosts: HOSTS } = require(
	repoPaths.abs('ergoptia.shared', 'core/text/data/identifiers.json')
);
const EXIT = Object.freeze({ green: 0, red: 1, incomplete: 2 });
const SHORT = 12;
/** A hosted runner has four cores: half of them keep a job within its time limits. */
const CORES_PER_JOB = 2;
const LAST_LINES = 25;

const git = (...args) =>
	execFileSync('git', args, {
		cwd: ROOT,
		encoding: 'utf8',
		env: isolatedGitEnv(),
		maxBuffer: 256 * 1024 * 1024
	}).trim();

/** The options of the command line. */
function options(argv) {
	const known = ['range', 'only', 'row', 'jobs'];
	const flags = new Set(['--complete', '--again', '--keep']);
	for (const argument of argv)
		if (!flags.has(argument) && !known.some((name) => argument.startsWith(`--${name}=`)))
			throw new Error(`Unknown option ${argument}; see the header of this file.`);
	const [from, to] = cliOption('range', 'origin/dev..HEAD').split('..');
	if (!from || !to) throw new Error('--range is <commit>..<commit>.');
	const only = cliOption('only', '');
	const row = cliOption('row', '');
	if (row && !only) throw new Error('--row names rows of the jobs --only asks for.');
	const jobs = Number(cliOption('jobs', Math.max(1, Math.floor(Slots.hostJobs() / CORES_PER_JOB))));
	if (!Number.isSafeInteger(jobs) || jobs < 1) throw new Error('--jobs is a positive number.');
	return {
		base: git('merge-base', from, to),
		head: git('rev-parse', `${to}^{commit}`),
		isComplete: argv.includes('--complete'),
		isAgain: argv.includes('--again'),
		isKept: argv.includes('--keep'),
		only: only ? new RegExp(only) : null,
		row: row ? new RegExp(row) : null,
		jobs
	};
}

/**
 * A bare repository that stands for GitHub's: the branches of origin, the tags
 * and the commit under test, over the objects of this clone.
 * @returns {{folder: string, objects: string}}
 */
function standInRemote(folder, head) {
	const objects = path.resolve(ROOT, git('rev-parse', '--git-common-dir'), 'objects');
	fs.rmSync(folder, { recursive: true, force: true });
	git('init', '--quiet', '--bare', folder);
	fs.writeFileSync(path.join(folder, 'objects', 'info', 'alternates'), `${objects}\n`);
	const refs = git(
		'for-each-ref',
		'--format=%(objectname) %(refname)',
		'refs/remotes/origin',
		'refs/tags'
	)
		.split('\n')
		.filter((line) => line && !line.endsWith('/HEAD'))
		.map((line) => line.split(' '))
		.map(([id, name]) => `update ${name.replace(/^refs\/remotes\/origin\//, 'refs/heads/')} ${id}`);
	refs.push(`update refs/pull/1/merge ${head}`);
	execFileSync('git', ['-C', folder, 'update-ref', '--stdin'], {
		env: isolatedGitEnv(),
		input: `${refs.join('\n')}\n`
	});
	return { folder, objects };
}

/** The github context: a pull request of the range, or a manual complete run. */
function githubContext({ base, head, isComplete }) {
	const [owner, repository] = git('config', '--get', 'remote.origin.url')
		.replace(/\.git$/, '')
		.split(/[/:]/)
		.slice(-2);
	const ref = isComplete ? 'refs/heads/ci-local' : 'refs/pull/1/merge';
	return {
		actor: owner,
		api_url: `https://${HOSTS.github_api}`,
		base_ref: isComplete ? '' : 'dev',
		event: isComplete ? {} : { number: 1, pull_request: { base: { sha: base } } },
		event_name: isComplete ? 'workflow_dispatch' : 'pull_request',
		graphql_url: `https://${HOSTS.github_api}/graphql`,
		head_ref: isComplete ? '' : 'ci-local',
		job: '',
		ref,
		ref_name: ref.replace(/^refs\/(?:heads|pull)\//, ''),
		ref_type: 'branch',
		repository: `${owner}/${repository}`,
		repository_owner: owner,
		run_attempt: '1',
		run_id: '1',
		run_number: '1',
		server_url: `https://${HOSTS.github}`,
		sha: head,
		token: process.env.GH_TOKEN ?? ''
	};
}

/** The end of a red job's log. */
function lastLines(file) {
	return fs.readFileSync(file, 'utf8').trimEnd().split('\n').slice(-LAST_LINES).join('\n');
}

const minutes = (ms) => `${(ms / 60000).toFixed(1)} min`;

/** What every job of a run finds on this host: its folders, the remote and the event. */
function layOut(asked, github) {
	const key = asked.isComplete ? 'complete' : asked.base.slice(0, SHORT);
	const name = `${asked.head.slice(0, SHORT)}-${key}`;
	const at = (...parts) => path.join(CACHE, name, ...parts);
	if (asked.isAgain) fs.rmSync(at(), { recursive: true, force: true });
	for (const folder of ['results', 'logs', 'artifacts'])
		fs.mkdirSync(at(folder), { recursive: true });
	const shelf = path.join(CACHE, 'languages');
	fs.mkdirSync(shelf, { recursive: true });
	const remote = standInRemote(at('remote.git'), asked.head);
	for (const setting of ['uploadpack.allowFilter', 'uploadpack.allowAnySHA1InWant'])
		git('-C', remote.folder, 'config', setting, 'true');
	const url = `${github.server_url}/${github.repository}`;
	fs.writeFileSync(
		at('gitconfig'),
		`[safe]\n\tdirectory = *\n[url "file://${remote.folder}"]\n\tinsteadOf = ${url}\n`
	);
	fs.writeFileSync(at('event.json'), JSON.stringify(github.event));
	github.event_path = at('event.json');
	const seen = [remote.folder, remote.objects, at('artifacts'), at('event.json')];
	const mounts = [
		{ from: shelf, to: SHELF },
		...seen.map((place) => ({ from: place, to: place })),
		{ from: at('gitconfig'), to: '/etc/gitconfig' }
	];
	return { at, key, name, shelf, mounts };
}

/** The jobs of a run as they end, each told at once. */
class Journal {
	entries = [];

	report(entry) {
		this.entries.push(entry);
		if (entry.state === STATE.skipped) return;
		const detail = entry.reason ? ` — ${entry.reason}` : '';
		console.log(`[${entry.state}] ${entry.title}${detail}`);
	}
}

/**
 * The folder of a job, short: the programs of its steps open sockets below it, and Linux
 * takes 107 characters for the path of one.
 */
function jobFolder(run, job) {
	const name = createHash('sha256').update(`${run}/${job}`).digest('hex');
	return path.join(JOB_FOLDERS, name.slice(0, JOB_NAME_LENGTH));
}

/** Runs a job in a new folder and container, all its output in its log. */
async function runInBox(task, { asked, place, name, file }) {
	const folder = jobFolder(place.name, name);
	const log = fs.openSync(file, 'w');
	fs.writeSync(log, `Folder of the job: ${folder}\n`);
	const { shelf, mounts } = place;
	const open = ({ container }) =>
		openBox({ id: name, run: place.name, runner: task.runner, container, folder, mounts });
	try {
		if (fs.existsSync(folder)) emptyFolder(folder);
		fs.mkdirSync(folder, { recursive: true });
		const store = place.at('artifacts');
		return await (task.onHost?.({ folder, log }) ??
			runJob({ ...task, folder, log, shelf, store, owner: name }, open));
	} catch (error) {
		fs.writeSync(log, `\nci:local: ${error.stack}\n`);
		return { result: 'failure', outputs: {}, notHere: [], failed: [error.message] };
	} finally {
		fs.closeSync(log);
		if (!asked.isKept && fs.existsSync(folder)) emptyFolder(folder);
	}
}

/** How a job that ran ended. */
function stateOf({ result, notHere }) {
	if (result === 'failure') return STATE.red;
	return notHere.length > 0 ? STATE.partial : STATE.green;
}

/** Whether a row belongs to a job asked for by name and is not one of the rows asked for. */
function isOtherRow({ only, row }, { id, title }) {
	return row !== null && /\/\d+$/.test(id) && only.test(id) && !row.test(title);
}

/** What runs one job of the graph, or takes its kept result. */
function starter({ asked, place, journal, environment }) {
	return async (task) => {
		if (isOtherRow(asked, task)) {
			const other = { id: task.id, title: task.title, state: STATE.notHere, outputs: {} };
			journal.report({ ...other, reason: 'not asked for (--row)' });
			return other;
		}
		const name = task.id.replaceAll('/', '_');
		const kept = place.at('results', `${name}.json`);
		if (fs.existsSync(kept)) {
			const result = JSON.parse(fs.readFileSync(kept, 'utf8'));
			journal.report({ ...result, reason: 'already green on this commit' });
			return result;
		}
		// The slots go to the longest first; a job counts the ones that wait for it.
		const release = await Slots.acquireSlot(task.followers, environment);
		const began = Date.now();
		const file = place.at('logs', `${name}.log`);
		const ended = await runInBox(task, { asked, place, name, file }).finally(release);
		const state = stateOf(ended);
		const result = { id: task.id, title: task.title, state, outputs: ended.outputs };
		const reason = [
			minutes(Date.now() - began),
			...ended.failed,
			...ended.notHere.map((step) => `${step.step}: ${step.reason}`)
		].join('; ');
		journal.report({ ...result, reason });
		if (state === STATE.red) console.log(`${lastLines(file)}\n  whole log: ${file}`);
		if (state === STATE.green) fs.writeFileSync(kept, JSON.stringify(result));
		return result;
	};
}

async function main(argv) {
	const asked = options(argv);
	docker(['version']);
	const github = githubContext(asked);
	const place = layOut(asked, github);
	const range = asked.isComplete ? ', complete' : ` since ${place.key}`;
	console.log(
		`CI of ${asked.head.slice(0, SHORT)}${range}, ${asked.jobs} job(s) at a time. Logs: ${place.at('logs')}`
	);
	if (git('status', '--porcelain', '--untracked-files=no') !== '')
		console.log('What is not committed is not tested.');
	const read = (file) => git('show', `${asked.head}:${file}`);
	const journal = new Journal();
	const slots = Slots.startSlotServer(asked.jobs);
	const environment = { [Slots.ADDRESS_VARIABLE]: slots.address };
	const start = starter({ asked, place, journal, environment });
	try {
		await walkPipeline({
			read,
			entry: ENTRY,
			github,
			inputs: asked.isComplete ? { os_lanes: 'all', scope: 'complete', base: 'dev' } : {},
			wanted: wantedJobs(read, ENTRY, asked.only, [WineSuite.ID]),
			start,
			report: (entry) => journal.report(entry)
		});
		if (WineSuite.isWineSuiteWanted(asked.only, journal.entries))
			await start(WineSuite.wineSuite(asked.head));
	} finally {
		slots.stop();
	}
	return summarize(journal.entries);
}

/** Prints how many jobs ended how, and gives the exit code. */
function summarize(entries) {
	const of = (state) => entries.filter((entry) => entry.state === state);
	const red = of(STATE.red);
	const missing = [...of(STATE.partial), ...of(STATE.notHere)];
	console.log(
		`\n${of(STATE.green).length} green, ${red.length} red, ${missing.length} not run or not whole here, ${of(STATE.skipped).length} left out by the CI.`
	);
	for (const { title, reason } of of(STATE.skipped).filter((entry) => / red$/.test(entry.reason)))
		console.log(`  skipped: ${title} — ${reason}`);
	if (red.length > 0) {
		console.log(`RED:\n${red.map(({ title }) => `  ${title}`).join('\n')}`);
		return EXIT.red;
	}
	if (missing.length > 0 || of(STATE.green).length === 0) {
		console.log('NOT GREEN: the CI on GitHub still has to prove what did not run here.');
		return EXIT.incomplete;
	}
	console.log('GREEN: every job this range starts ran here.');
	return EXIT.green;
}

if (require.main === module)
	main(process.argv.slice(2)).then(
		(status) => {
			process.exitCode = status;
		},
		(error) => {
			console.error(`ci:local: ${error.stack}`);
			process.exitCode = EXIT.red;
		}
	);

module.exports = { CACHE, EXIT, isOtherRow, jobFolder, summarize };
