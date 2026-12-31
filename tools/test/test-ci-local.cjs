// tools/test/test-ci-local.cjs

/**
 * ==============================================================================
 * MODULE: Local CI Test
 * DESCRIPTION:
 * `npm run ci:local` reads the workflows as GitHub does and never calls green a
 * run that left something out. The graph and the steps run here on planted
 * workflows, without Docker: a plain folder stands for the job's container.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('#paths');
const { ACTIONS } = require('../ci/local/actions.cjs');
const { evaluate, holds, interpolate } = require('../ci/local/expressions.cjs');
const { STATE, rowsOf, walkPipeline, wantedJobs } = require('../ci/local/pipeline.cjs');
const { assignmentsOf, runJob } = require('../ci/local/run-job.cjs');
const { EXIT, summarize } = require('../ci/local/run.cjs');
const { isWineSuiteWanted } = require('../ci/local/wine-suite.cjs');
const { hostCases } = require('./lib/ci-local-host-cases.cjs');
const { RUNNER_IMAGE } = require('./lib/common-job-tools.cjs');

const quiet = {
	always: () => true,
	cancelled: () => false,
	failure: () => false,
	success: () => true
};
const broken = { ...quiet, failure: () => true, success: () => false };

function expressions() {
	const contexts = { github: { event_name: 'push' }, matrix: { part: 2, 'job-index': 0 }, env: {} };
	const value = (source) => evaluate(source, contexts, quiet);
	assert.equal(value("github.event_name == 'PUSH' && 'yes' || 'no'"), 'yes');
	assert.equal(value('env.missing'), null);
	assert.equal(value("env.missing == ''"), true);
	assert.equal(value("matrix['part'] >= 2 && !cancelled()"), true);
	assert.equal(value("format('{0}-{1}', 'it''s', matrix.job-index)"), "it's-0");
	assert.equal(value(`fromJSON('{"a":[1,{"b":"c"}]}').a[1].b`), 'c');
	assert.equal(value(`contains(fromJSON('["x","y"]'), 'Y')`), true);
	assert.throws(() => value('unheard(1)'), /Unknown function/);
	assert.throws(() => value('a = b'), /Unreadable expression/);
	assert.throws(() => value('a b'), /Unexpected text/);
	assert.deepEqual(interpolate({ rows: '${{ matrix }}', text: 'n${{ matrix.part }}' }, contexts), {
		rows: contexts.matrix,
		text: 'n2'
	});
	// Without a status function, a condition also asks that nothing failed.
	assert.equal(holds("github.event_name == 'push'", contexts, broken), false);
	assert.equal(holds("${{ failure() && github.event_name == 'push' }}", contexts, broken), true);
	assert.equal(holds(undefined, contexts, broken), false);
}

/** Every expression of the real workflows is read; one that is not would throw on the day. */
function everyWorkflowExpression() {
	const folder = repoPaths.expand('{github.workflows}');
	let read = 0;
	for (const name of fs.readdirSync(folder)) {
		const text = fs.readFileSync(path.join(folder, name), 'utf8');
		for (const [, source] of text.matchAll(/\$\{\{([^}]*)\}\}/g)) {
			try {
				evaluate(source, {}, { ...quiet, hashfiles: () => '' });
			} catch (error) {
				// Nothing is defined here, so a fromJSON has no text to read.
				assert.ok(error instanceof SyntaxError, `${name}: ${error.message}`);
			}
			read++;
		}
	}
	assert.ok(read > 1000, `${read} expressions read`);
}

/** Every published action a job on Ubuntu uses is described. */
function everyActionIsKnown() {
	const YAML = require('yaml');
	const folder = repoPaths.expand('{github.workflows}');
	const missing = new Set();
	const visit = (name) => {
		const { jobs } = YAML.parse(fs.readFileSync(path.join(folder, name), 'utf8'), { merge: true });
		for (const job of Object.values(jobs)) {
			if (job.uses) visit(path.basename(job.uses));
			if (!String(job['runs-on']).startsWith('ubuntu')) continue;
			for (const { uses } of job.steps)
				if (uses && !uses.startsWith('./') && !ACTIONS[uses.split('@')[0]]) missing.add(uses);
		}
	};
	visit('ci.yml');
	assert.deepEqual([...missing], []);
}

/** What gives the image of ci:local each tool the lots expect of the hosted runner. */
const PROVIDERS = {
	python: 'python-is-python3',
	python3: 'python3',
	pwsh: 'powershell',
	javac: 'openjdk-17-jdk-headless',
	cc: 'build-essential',
	go: 'golang-go',
	cargo: 'cargo',
	bzip2: 'bzip2',
	zstd: 'zstd',
	sqlite3: 'sqlite3'
};
/** What Ubuntu itself or its file system gives. */
const OF_UBUNTU = ['dpkg-deb', 'symlink', 'git-long-paths'];

/**
 * A lot that declares a tool of the hosted runner counts on it without installing it: the
 * image lacked the Java compiler, and the lot « Input and actions » was red here alone.
 */
function everyToolOfTheRunner() {
	const recipe = repoPaths.abs('tools.ci', 'local/runner-image/ubuntu.dockerfile');
	const words = new Set(fs.readFileSync(recipe, 'utf8').split(/\s+/));
	const missing = [...RUNNER_IMAGE]
		.filter((tool) => !OF_UBUNTU.includes(tool))
		.filter((tool) => !words.has(PROVIDERS[tool]));
	assert.deepEqual(missing, [], 'tools of the hosted runner the image of ci:local lacks');
}

function matrixRows() {
	assert.deepEqual(rowsOf(undefined), [{}]);
	assert.deepEqual(
		rowsOf({
			os: ['a', 'b'],
			part: [1, 2],
			exclude: [{ os: 'b', part: 2 }],
			include: [{ os: 'a', more: true }, { os: 'c' }]
		}),
		[
			{ os: 'a', part: 1, more: true },
			{ os: 'a', part: 2, more: true },
			{ os: 'b', part: 1 },
			{ os: 'c' }
		]
	);
	assert.deepEqual(rowsOf({ include: [{ a: 1 }, { a: 2 }] }), [{ a: 1 }, { a: 2 }]);
}

const FILES = {
	'entry.yml': `
name: Planted
on: push
jobs:
  late:
    needs: [plan, lane]
    runs-on: ubuntu-latest
    steps: []
  plan:
    name: Plan
    runs-on: ubuntu-latest
    outputs: { rows: x }
    steps: []
  lane:
    name: Lane
    needs: plan
    if: needs.plan.outputs.run == 'true'
    uses: ./called.yml
    with: { rows: '\${{ needs.plan.outputs.rows }}' }
  left:
    needs: plan
    if: needs.plan.outputs.run == 'false'
    runs-on: ubuntu-latest
    steps: []
  mac:
    runs-on: macos-15
    steps: []
  publish:
    runs-on: ubuntu-latest
    permissions: { contents: read, actions: write }
    steps: []
  after-mac:
    needs: mac
    if: always()
    runs-on: ubuntu-latest
    steps: []
`,
	'called.yml': `
name: Called
on:
  workflow_call:
    inputs:
      rows: { type: string }
      extra: { type: string, default: spare }
    outputs:
      word: { value: '\${{ jobs.row.outputs.word }}' }
jobs:
  row:
    strategy: { matrix: '\${{ fromJSON(inputs.rows) }}' }
    runs-on: ubuntu-latest
    env: { EXTRA: '\${{ inputs.extra }}' }
    steps: []
`
};

/** Walks the planted workflows; `red` names the rows that end red. */
async function walked(red = [], partial = [], only = null) {
	const started = [];
	const waits = {};
	const reports = [];
	const read = (file) => FILES[file];
	await walkPipeline({
		read,
		entry: 'entry.yml',
		github: {},
		inputs: {},
		wanted: wantedJobs(read, 'entry.yml', only),
		start: async ({ id, title, contexts, followers }) => {
			started.push(id);
			waits[id] = followers;
			const state = red.includes(id)
				? STATE.red
				: partial.includes(id)
					? STATE.partial
					: STATE.green;
			const outputs =
				id === 'plan'
					? { run: 'true', rows: '{"n":[1,2]}' }
					: { word: `${contexts.inputs.extra ?? ''}${contexts.needs.lane?.outputs.word ?? ''}` };
			reports.push({ id, title, state });
			return { state, outputs };
		},
		report: (entry) => reports.push(entry)
	});
	const of = (id) => reports.find((entry) => entry.id === id);
	return { started, waits, of };
}

async function graph() {
	const whole = await walked();
	assert.deepEqual(whole.started, ['plan', 'lane/row/1', 'lane/row/2', 'late']);
	assert.deepEqual(whole.waits, { plan: 2, 'lane/row/1': 0, 'lane/row/2': 0, late: 0 });
	assert.equal(whole.of('lane/row/2').title, 'Lane / row (2)');
	assert.equal(whole.of('left').state, STATE.skipped);
	assert.match(whole.of('mac').reason, /real Mac/);
	assert.equal(whole.started.includes('publish'), false);
	assert.match(whole.of('publish').reason, /changes something on GitHub/);
	// always() would run it on nothing: its verdict would say nothing here.
	assert.equal(whole.of('after-mac').state, STATE.notHere);
	assert.match(whole.of('after-mac').reason, /waits for mac/);

	const red = await walked(['lane/row/1']);
	assert.equal(red.started.includes('late'), false);
	assert.match(red.of('late').reason, /waits for lane, red/);

	const partial = await walked([], ['lane/row/2']);
	assert.equal(partial.of('late').state, STATE.notHere);

	const only = await walked([], [], /^lane/);
	assert.deepEqual(only.started, ['plan', 'lane/row/1', 'lane/row/2']);
	await assert.rejects(walked([], [], /^nothing$/), /No job of the workflows matches/);
	const read = (file) => FILES[file];
	assert.equal(wantedJobs(read, 'entry.yml', /^beside$/, ['beside']).size, 0);
}

/** A folder that stands for a container: the steps run on this host. */
function plainBox(home) {
	return {
		home,
		user: 'runner',
		path: process.env.PATH,
		async exec(command, { cwd, env, log }) {
			const { status } = spawnSync(command[0], command.slice(1), {
				cwd,
				env,
				stdio: ['ignore', log, log]
			});
			return { status, isLate: false };
		},
		copyOut: () => false,
		stop() {}
	};
}

/** What runs planted jobs in a folder. */
function jobRunner(work) {
	return async (name, job) => {
		const folder = path.join(work, name);
		fs.mkdirSync(folder);
		const file = path.join(work, `${name}.log`);
		const log = fs.openSync(file, 'w');
		const ended = await runJob(
			{
				job,
				contexts: { github: { sha: 'abc' }, needs: {}, matrix: { n: 3 }, inputs: {} },
				workflowEnv: {},
				folder,
				store: path.join(work, 'store'),
				owner: name,
				shelf: work,
				log
			},
			() => plainBox(folder)
		);
		fs.closeSync(log);
		return { ...ended, text: fs.readFileSync(file, 'utf8') };
	};
}

async function greenSteps(run) {
	const green = await run('green', {
		env: { ROW: 'row ${{ matrix.n }}' },
		outputs: { said: '${{ steps.say.outputs.said }}' },
		steps: [
			{ run: 'echo "account $USER $LOGNAME"' },
			{ run: 'echo "KEPT=from a step" >> "$GITHUB_ENV"; echo "$RUNNER_TEMP" >> "$GITHUB_PATH"' },
			{
				id: 'say',
				env: { OWN: 'own' },
				run: 'printf "said<<END\\n%s\\n%s\\nEND\\n" "$ROW $KEPT" "$OWN" >> "$GITHUB_OUTPUT"; case "$PATH" in "$RUNNER_TEMP":*) ;; *) exit 1 ;; esac'
			},
			{ if: "env.KEPT == 'from a step' && env.OWN == ''", run: 'echo reached' },
			{ if: 'failure()', run: 'echo never' },
			{ run: 'mkdir -p out/deep; echo a > out/a.txt; echo b > out/deep/b.txt' },
			{ uses: 'actions/upload-artifact@v4', with: { name: 'kept', path: 'out/' } },
			{ uses: 'actions/download-artifact@v4', with: { name: 'kept', path: 'back' } },
			{ run: 'test "$(cat back/deep/b.txt)" = b' }
		]
	});
	assert.deepEqual(green.failed, [], green.text);
	assert.match(green.text, /^account runner runner$/m);
	assert.equal(green.result, 'success');
	assert.equal(green.outputs.said, 'row 3 from a step\nown');
	assert.match(green.text, /^reached$/m);
	assert.doesNotMatch(green.text, /^never$/m);
}

async function redSteps(run) {
	const red = await run('red', {
		steps: [
			{ run: 'exit 3', 'continue-on-error': true, id: 'excused' },
			{
				if: "steps.excused.outcome == 'failure'",
				run: 'false | true',
				shell: 'bash',
				name: 'Pipe'
			},
			{ run: 'echo after' },
			{ if: 'always()', run: 'echo always' },
			{ if: 'failure()', uses: 'some/unknown@v1' }
		]
	});
	assert.equal(red.result, 'failure');
	assert.deepEqual(red.failed, ['Pipe', 'some/unknown@v1']);
	assert.doesNotMatch(red.text, /^after$/m);
	assert.match(red.text, /^always$/m);
}

/** Every check of a job says what it finds, what prepares them runs, and no action follows a red one. */
async function redChecks(run) {
	const scripts = { 'test:bad': 'exit 1', 'test:good': 'echo checked' };
	const steps = [
		{ run: `echo '${JSON.stringify({ scripts })}' > package.json` },
		{ name: 'Bad', run: 'npm run test:bad' },
		{ name: 'Good', run: 'npm run test:good -- --shots="$RUNNER_TEMP"' },
		{ run: 'echo prepared' },
		{ uses: 'some/unknown@v1' }
	];
	const red = await run('checks', { steps: [...steps, { name: 'Last', run: 'npm run test:bad' }] });
	assert.deepEqual(red.failed, ['Bad', 'Last']);
	assert.equal(red.result, 'failure');
	assert.match(red.text, /^checked /m);
	assert.match(red.text, /^prepared$/m);

	const stopped = await run('stopped', {
		steps: [steps[0], { run: 'exit 1', name: 'Build' }, steps[2]]
	});
	assert.deepEqual(stopped.failed, ['Build']);
	assert.doesNotMatch(stopped.text, /^checked /m);
}

/** A step this host cannot run is told, and never green. */
async function stepsNotHere(run) {
	if (!fs.existsSync('/dev/uinput')) {
		const partial = await run('partial', { steps: [{ name: 'Load', run: 'modprobe uinput' }] });
		assert.equal(partial.result, 'success');
		assert.deepEqual(
			partial.notHere.map(({ step }) => step),
			['Load']
		);
	}

	const needing = (name, script) => run(name, { steps: [{ name, run: `echo ${script}` }] });
	for (const [script, need] of [
		['run_uinput_roundtrip.lua', '/dev/uinput'],
		['run_grab_race.lua', '/dev/uinput'],
		['run_llm_ipv6_endpoints.py', '/proc/net/if_inet6'],
		['run_http_literal_url_receipts.lua', '/proc/net/if_inet6']
	])
		assert.equal(
			(await needing(script, script)).notHere.length,
			fs.existsSync(need) ? 0 : 1,
			script
		);

	const { GH_TOKEN } = process.env;
	try {
		process.env.GH_TOKEN = 'replaced-by-a-proxy';
		const upload = {
			uses: 'actions/upload-artifact@v4',
			with: { path: 'absent', 'if-no-files-found': 'error' }
		};
		const left = await run('refused', { steps: [{ run: 'echo run_updater_live.sh' }, upload] });
		assert.deepEqual([left.notHere.length, left.failed], [1, []]);
		assert.equal((await run('unmade', { steps: [upload] })).failed.length, 1);
		assert.equal((await needing('proof', 'linux_update_proof.py')).notHere.length, 1);
		process.env.GH_TOKEN = 'gho_planted';
		assert.equal((await needing('answered', 'run_changelog_live.lua')).notHere.length, 0);
	} finally {
		if (GH_TOKEN === undefined) delete process.env.GH_TOKEN;
		else process.env.GH_TOKEN = GH_TOKEN;
	}

	// A container inherits the mode of the device: its user mounts nothing it may not open.
	const isFuseOpen =
		fs.existsSync('/dev/fuse') && (fs.statSync('/dev/fuse').mode & 0o006) === 0o006;
	const appimage = await run('appimage', {
		steps: [{ name: 'Smoke', run: 'echo appimage-oldest-lts.sh smoke' }]
	});
	assert.deepEqual(
		appimage.notHere.map(({ step }) => step),
		isFuseOpen ? [] : ['Smoke']
	);
}

/** The Windows tests run under Wine when the CI would start their rows, or when asked for. */
function wineSuiteBesideItsRows() {
	const row = (state) => [{ id: 'windows/test-ahk/3', state }];
	assert.ok(isWineSuiteWanted(null, row(STATE.notHere)));
	assert.ok(!isWineSuiteWanted(null, row(STATE.skipped)), 'the CI leaves the rows out');
	assert.ok(!isWineSuiteWanted(null, [{ id: 'windows/package', state: STATE.notHere }]));
	assert.ok(isWineSuiteWanted(/^windows\/wine/, []));
	assert.ok(!isWineSuiteWanted(/^linux/, row(STATE.notHere)));
	// Its rows are the ones of the real workflows.
	const read = (file) => fs.readFileSync(path.join(repoPaths.REPO_ROOT, file), 'utf8');
	const entry = repoPaths.rel('github.workflows', 'ci.yml');
	assert.ok(wantedJobs(read, entry, /^windows\/test-ahk$/).has('windows/test-ahk'));
}

/** Only a run where every job ran green ends green. */
function verdict() {
	const print = console.log;
	const said = [];
	console.log = (line) => said.push(line);
	const end = (...states) => {
		said.length = 0;
		return summarize(states.map((state) => ({ title: state, state, reason: '' })));
	};
	try {
		assert.equal(end(STATE.green, STATE.skipped), EXIT.green);
		assert.match(said.join('\n'), /^GREEN/m);
		for (const missing of [STATE.partial, STATE.notHere]) {
			assert.equal(end(STATE.green, missing), EXIT.incomplete);
			assert.doesNotMatch(said.join('\n'), /^GREEN/m);
			assert.equal(end(STATE.red, missing), EXIT.red);
		}
		assert.equal(end(), EXIT.incomplete, 'nothing ran: nothing is proved');
	} finally {
		console.log = print;
	}
}

async function main() {
	expressions();
	everyWorkflowExpression();
	everyActionIsKnown();
	everyToolOfTheRunner();
	matrixRows();
	await graph();
	assert.deepEqual(assignmentsOf('a=b=c\nd<<E\n1\n2\nE\n'), { a: 'b=c', d: '1\n2' });
	assert.throws(() => assignmentsOf('no value'), /Invalid format/);
	verdict();
	wineSuiteBesideItsRows();
	if (process.platform === 'win32') return;
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'ci-local-'));
	try {
		await hostCases(work);
		const run = jobRunner(work);
		await greenSteps(run);
		await redSteps(run);
		await redChecks(run);
		await stepsNotHere(run);
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
}

main().then(
	() => console.log('[OK] ci:local: the graph, the steps and the verdict of the CI, on this host.'),
	(error) => {
		console.error(error);
		process.exitCode = 1;
	}
);
