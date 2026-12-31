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
const { selectedFiles, storeArtifact, storedArtifacts } = require('../ci/local/artifacts.cjs');
const { openBox } = require('../ci/local/job-box.cjs');
const { evaluate, holds, interpolate } = require('../ci/local/expressions.cjs');
const { STATE, rowsOf, walkPipeline, wantedJobs } = require('../ci/local/pipeline.cjs');
const { assignmentsOf, runJob } = require('../ci/local/run-job.cjs');
const { CACHE, EXIT, summarize } = require('../ci/local/run.cjs');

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

async function steps(work) {
	const run = async (name, job) => {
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

	if (!fs.existsSync('/dev/uinput')) {
		const partial = await run('partial', { steps: [{ name: 'Load', run: 'modprobe uinput' }] });
		assert.equal(partial.result, 'success');
		assert.deepEqual(
			partial.notHere.map(({ step }) => step),
			['Load']
		);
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

function artifacts(work) {
	const job = path.join(work, 'files');
	for (const file of ['a/one.log', 'a/two.txt', 'a/.hidden', 'b/three.log']) {
		fs.mkdirSync(path.dirname(path.join(job, file)), { recursive: true });
		fs.writeFileSync(path.join(job, file), file);
	}
	const where = { cwd: job, home: work, withHidden: false };
	const seen = (folder) => (fs.existsSync(folder) ? folder : null);
	const names = (patterns, more = {}) =>
		selectedFiles(patterns, { ...where, ...more }, seen).map(({ name }) => name);
	assert.deepEqual(names('a/one.log'), ['one.log']);
	assert.deepEqual(names('a/'), ['one.log', 'two.txt']);
	assert.deepEqual(names('a/', { withHidden: true }), ['.hidden', 'one.log', 'two.txt']);
	assert.deepEqual(names('a/*.log'), ['one.log']);
	assert.deepEqual(names('a/\n!a/two.txt'), ['one.log']);
	assert.deepEqual(names('a/one.log\nb/three.log'), ['a/one.log', 'b/three.log']);
	assert.deepEqual(names('missing/'), []);
	const store = path.join(work, 'shelf');
	const put = (by) => storeArtifact(store, 'n/1', selectedFiles('a/', where, seen), by);
	put({ owner: 'first', mayReplace: false });
	put({ owner: 'first', mayReplace: false });
	assert.throws(() => put({ owner: 'second', mayReplace: false }), /already exists/);
	put({ owner: 'second', mayReplace: true });
	assert.deepEqual(
		storedArtifacts(store, { pattern: 'n*/*' }).map(({ name }) => name),
		['n/1']
	);
	assert.throws(() => storedArtifacts(store, { name: 'other' }), /not found/);
}

/**
 * A hosted machine has a system bus, which Flatpak asks before it installs anything; the
 * image a job names for itself has none on GitHub either. A planted `docker` notes the calls.
 */
function systemBus(work) {
	const tools = path.join(work, 'planted');
	const calls = path.join(work, 'docker-calls');
	fs.mkdirSync(tools);
	fs.writeFileSync(
		path.join(tools, 'docker'),
		`#!/bin/sh\nprintf '%s\\n' "$*" >> '${calls}'\necho ergopti\n`,
		{ mode: 0o755 }
	);
	const kept = { PATH: process.env.PATH, authority: process.env.NODE_EXTRA_CA_CERTS };
	process.env.PATH = `${tools}${path.delimiter}${kept.PATH}`;
	delete process.env.NODE_EXTRA_CA_CERTS;
	const busesOf = (container) => {
		fs.writeFileSync(calls, '');
		const folder = path.join(work, 'boxed');
		openBox({ id: 'j', run: 'r', runner: 'ubuntu-latest', container, folder, mounts: [] });
		return fs.readFileSync(calls, 'utf8').match(/^exec -u root .*dbus-daemon --system/gm) ?? [];
	};
	try {
		assert.equal(busesOf(null).length, 1);
		assert.equal(busesOf('debian:13').length, 0);
	} finally {
		process.env.PATH = kept.PATH;
		if (kept.authority) process.env.NODE_EXTRA_CA_CERTS = kept.authority;
	}
}

/** A container a step started ends with its job, as on the machine GitHub throws away. */
function strayContainers(work) {
	const tools = path.join(work, 'planted-strays');
	const calls = path.join(work, 'stray-calls');
	const folder = path.join(work, 'strays');
	fs.mkdirSync(tools);
	fs.writeFileSync(
		path.join(tools, 'docker'),
		`#!/bin/sh
printf '%s\\n' "$*" >> '${calls}'
case "$1" in
	ps) echo inside; echo beside ;;
	inspect) echo 'inside ["${folder}/work"]'; echo 'beside ["${folder}-other/work"]' ;;
	*) echo ergopti ;;
esac
`,
		{ mode: 0o755 }
	);
	const kept = { PATH: process.env.PATH, authority: process.env.NODE_EXTRA_CA_CERTS };
	process.env.PATH = `${tools}${path.delimiter}${kept.PATH}`;
	delete process.env.NODE_EXTRA_CA_CERTS;
	try {
		openBox({
			id: 'j',
			run: 'r',
			runner: 'ubuntu-latest',
			container: null,
			folder,
			mounts: []
		}).stop();
		const removed = fs.readFileSync(calls, 'utf8').match(/^rm --force --volumes \w+$/gm);
		assert.deepEqual(removed, ['rm --force --volumes inside']);
	} finally {
		process.env.PATH = kept.PATH;
		if (kept.authority) process.env.NODE_EXTRA_CA_CERTS = kept.authority;
	}
}

/** Whatever history a job asks for, it tests the commit of the run and no branch of the remote. */
async function checkout(work) {
	const remote = path.join(work, 'owner', 'remote');
	const git = (cwd, ...args) => {
		const { status, stdout, stderr } = spawnSync(
			'git',
			['-c', 'user.name=ci', '-c', 'user.email=ci@localhost', ...args],
			{ cwd, encoding: 'utf8' }
		);
		assert.equal(status, 0, stderr);
		return stdout.trim();
	};
	fs.mkdirSync(remote, { recursive: true });
	git(remote, 'init', '--quiet', '--initial-branch=a-branch');
	git(remote, 'config', 'uploadpack.allowAnySHA1InWant', 'true');
	git(remote, 'commit', '--quiet', '--allow-empty', '-m', 'under test');
	const sha = git(remote, 'rev-parse', 'HEAD');
	git(remote, 'commit', '--quiet', '--allow-empty', '-m', 'the branch went on');
	for (const depth of [0, 1]) {
		const workspace = path.join(work, `checkout-${depth}`);
		await ACTIONS['actions/checkout'](
			{
				workspace,
				contexts: { github: { sha, server_url: `file://${work}`, repository: 'owner/remote' } },
				run: async ([command, ...args]) => {
					const { status, stderr } = spawnSync(command, args, { encoding: 'utf8' });
					assert.equal(status, 0, stderr);
				}
			},
			{ 'fetch-depth': depth }
		);
		assert.equal(git(workspace, 'rev-parse', 'HEAD'), sha, `fetch-depth ${depth}`);
	}
}

/**
 * Below node_modules Node refuses TypeScript and the tools skip every file as installed;
 * below a repository the Linux installer refuses a source checkout.
 */
function workFolders() {
	assert.ok(!CACHE.split(path.sep).includes('node_modules'), CACHE);
	assert.ok(path.relative(repoPaths.REPO_ROOT, CACHE).startsWith('..'), CACHE);
}

/** What the hosted runner has and a job uses without installing it. */
function runnerTools() {
	const image = fs.readFileSync(
		path.join(
			path.dirname(require.resolve('../ci/local/job-box.cjs')),
			'runner-image',
			'Dockerfile'
		),
		'utf8'
	);
	const installed = image.match(/apt-get install([\s\S]*?)&& rm/)[1].split(/\s+/);
	// libxkbcommon0: the hosted runner carries it, and the unit tests load it without installing it.
	for (const name of ['cargo', 'gh', 'libxkbcommon0'])
		assert.ok(installed.includes(name), `the image of the runner has no ${name}`);
	assert.match(image, /^RUN .*\/usr\/bin\/pwsh/m, 'the image of the runner has no PowerShell');
	assert.match(image, /google-chrome-stable/, 'the image of the runner has no browser');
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
	matrixRows();
	await graph();
	assert.deepEqual(assignmentsOf('a=b=c\nd<<E\n1\n2\nE\n'), { a: 'b=c', d: '1\n2' });
	assert.throws(() => assignmentsOf('no value'), /Invalid format/);
	verdict();
	if (process.platform === 'win32') return;
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'ci-local-'));
	try {
		runnerTools();
		workFolders();
		await checkout(work);
		if (fs.existsSync('/var/run/docker.sock')) {
			systemBus(work);
			strayContainers(work);
		}
		artifacts(work);
		await steps(work);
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
