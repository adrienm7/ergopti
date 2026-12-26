// tools/test/test-ci-ollama-reuse-command.cjs

/**
 * ==============================================================================
 * MODULE: Managed Ollama Inputs Command Tests
 * DESCRIPTION:
 * Runs the commands the macOS build calls, with GitHub replaced: which inputs
 * it installs, what it writes for the next steps and which commit it says built
 * them.
 *
 * ROOT CAUSE ENCODED:
 * The choices had tests; the command that carries them out had none, so a kept
 * archive could be installed or announced wrongly with every check green.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const Handoff = require('../ci/release/managed-ollama-handoff.cjs');
const Reuse = require('../ci/release/managed-ollama-reuse.cjs');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const { preloadPatch } = require('./lib/preload-patch.cjs');
const { assertSilentImport } = require('./lib/silent-import.cjs');

const SCRIPT = require.resolve('../ci/release/managed-ollama-reuse.cjs');
const HANDOFF = require.resolve('../ci/release/managed-ollama-handoff.cjs');
const SHA = 'c'.repeat(40);
const BUILT = 'd'.repeat(40);
const ARCHIVE = 'kept archive';
const NAME = Reuse.reusableArtifactName('arm64');

const { contract, digest } = Handoff.contractOf(REPO_ROOT);
const [asset, provenanceName] = Handoff.members(contract, 'arm64');
const PROVENANCE = JSON.stringify({
	repository_commit: BUILT,
	runtime_contract_sha256: digest,
	architecture: 'arm64',
	sha256: crypto.createHash('sha256').update(ARCHIVE).digest('hex'),
	bytes: Buffer.byteLength(ARCHIVE),
	repository_source_sha256: Handoff.fingerprint(REPO_ROOT, contract)
});
const KEPT = {
	id: 31,
	expired: false,
	created_at: '2026-12-01T00:00:00Z',
	workflow_run: {
		repository_id: 7,
		head_repository_id: 7,
		head_branch: 'topic',
		head_sha: BUILT
	}
};

/** The members of the handoff module replaced, each call written to the log. */
function fakeHandoff(log, planted) {
	const members = JSON.stringify({ [asset]: ARCHIVE, [provenanceName]: PROVENANCE });
	return `(() => {
	const fs = require('node:fs');
	const path = require('node:path');
	const planted = ${planted};
	const note = (...line) => fs.appendFileSync(${JSON.stringify(log)}, JSON.stringify(line) + '\\n');
	return {
		listAll: async (route, field) => (note('list', route, field), planted.kept),
		fetchArtifact: (id, directory) => {
			note('fetch', id, path.basename(directory));
			fs.mkdirSync(directory, { recursive: true });
			for (const [name, text] of Object.entries(${members}))
				fs.writeFileSync(path.join(directory, name), text);
		},
		verify: (directory, run, root, attempt) => {
			note('verify', path.basename(directory), run.architecture, run.sha, attempt);
			const files = require(${JSON.stringify(HANDOFF)}).members;
			const { contract } = require(${JSON.stringify(HANDOFF)}).contractOf(root);
			return { files: new Map(files(contract, run.architecture).map((n) => [n, Buffer.from(n)])) };
		},
		// The cells of the run: red or not, and what their choice answers.
		qualifierCell: () =>
			planted.red ? { status: 'completed', conclusion: 'failure' } : undefined,
		select: () => ({ state: planted.sealed }),
		selectQualified: (jobs, artifacts, context, architectures) => {
			note('qualify', architectures);
			return { state: 'ready', names: [] };
		},
		awaitArtifact: async (run, minutes, choose, what) => {
			note('await', run, minutes, what);
			note('chosen', choose([], [], run).state);
			return planted;
		}
	};
})()`;
}

/** Runs one command over planted answers, and returns everything it did. */
function command(args, { env = {}, kept = [], names = [], unqualified = [], ...more } = {}) {
	const { red = false, sealed = 'ready', existing } = more;
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'ollama-command-'));
	try {
		const log = path.join(work, 'log');
		const output = path.join(work, 'output');
		const environment = path.join(work, 'env');
		const temp = path.join(work, 'temp');
		for (const file of [log, output, environment]) fs.writeFileSync(file, '');
		const planted = JSON.stringify({ kept, names, unqualified, red, sealed });
		const stub = path.join(work, 'stub.cjs');
		const source = preloadPatch([[HANDOFF, fakeHandoff(log, planted)]]);
		fs.writeFileSync(stub, source);
		const inputs = path.join(temp, 'managed-ollama-package', 'inputs');
		if (existing) {
			fs.mkdirSync(inputs, { recursive: true });
			fs.writeFileSync(path.join(inputs, existing), 'there already');
		}
		const done = spawnSync(process.execPath, ['--require', stub, SCRIPT, ...args], {
			encoding: 'utf8',
			env: {
				...process.env,
				ERGOPTI_DEV_RELEASE_RELEASE: 'false',
				ERGOPTI_DEV_RELEASE_PRERELEASE: '',
				GITHUB_EVENT_NAME: 'push',
				GITHUB_REF_NAME: 'topic',
				GITHUB_REPOSITORY: 'o/r',
				GITHUB_REPOSITORY_ID: '7',
				GITHUB_SHA: SHA,
				GITHUB_RUN_ID: '42',
				GITHUB_RUN_ATTEMPT: '2',
				GITHUB_OUTPUT: output,
				GITHUB_ENV: environment,
				RUNNER_TEMP: temp,
				...env
			}
		});
		return {
			...done,
			calls: fs.readFileSync(log, 'utf8').split('\n').filter(Boolean).map(JSON.parse),
			output: fs.readFileSync(output, 'utf8'),
			environment: fs.readFileSync(environment, 'utf8'),
			inputs: fs.existsSync(inputs)
				? Object.fromEntries(
						fs
							.readdirSync(inputs)
							.sort()
							.map((name) => [name, fs.readFileSync(path.join(inputs, name), 'utf8')])
					)
				: null
		};
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
}

const run = { sha: SHA, runId: '42', attempt: 2 };

function theKeptInputsReplaceTheAppleSiliconOnes() {
	const done = command(['await-qualified'], { kept: [KEPT], names: ['one-intel'] });
	assert.equal(done.status, 0, done.stderr);
	assert.deepEqual(done.calls, [
		['list', `/repos/o/r/actions/artifacts?name=${NAME}`, 'artifacts'],
		['fetch', 31, NAME],
		['await', run, 40, 'qualified inputs'],
		['qualify', ['amd64']],
		['chosen', 'ready']
	]);
	assert.deepEqual(done.inputs, { [asset]: ARCHIVE, [provenanceName]: PROVENANCE });
	assert.equal(done.environment, `ERGOPTI_OLLAMA_REUSED_ARM64_COMMIT=${BUILT}\n`);
	assert.equal(done.output, 'pattern=one-intel\n');
	assert.equal(
		done.stdout,
		`::notice::The Apple silicon Ollama of this build was qualified on ${BUILT}, ` +
			'for the same sources; this run did not wait for its own\n' +
			'Qualified managed Ollama inputs ready: one-intel\n'
	);
}

function theRunQualifiesItsOwnWhenNothingIsKept() {
	const names = ['one-arm', 'one-intel'];
	const done = command(['await-qualified'], { names });
	assert.equal(done.status, 0, done.stderr);
	assert.equal(
		done.output,
		`pattern=${Handoff.qualifiedArtifactName(run, Handoff.EVERY_ARCHITECTURE)}\n`
	);
	assert.equal(done.environment, '');
	assert.equal(done.inputs, null);
	// With nothing kept, the Apple silicon inputs are still waited for.
	assert.deepEqual(done.calls[2], ['qualify', ['arm64', 'amd64']]);
	assert.ok(done.stdout.startsWith(`No earlier run kept ${NAME}: this run qualifies its own\n`));
	assert.ok(done.stdout.endsWith('ready: one-arm, one-intel\n'), done.stdout);
	// A stable release does not look; with nothing to download it says nothing.
	const stable = command(['await-qualified'], {
		kept: [KEPT],
		env: { ERGOPTI_DEV_RELEASE_RELEASE: 'true', ERGOPTI_DEV_RELEASE_PRERELEASE: 'false' }
	});
	assert.equal(stable.status, 0, stable.stderr);
	assert.deepEqual(stable.calls[1], ['qualify', ['arm64', 'amd64']]);
	assert.deepEqual([stable.output, stable.stdout, stable.inputs], ['', '', null]);
}

function anUnqualifiedBuildIsPackagedWithAWarning() {
	const unqualified = [{ architecture: 'amd64', id: 55, attempt: 1 }];
	const done = command(['await-qualified'], {
		names: [],
		unqualified,
		red: true,
		env: { GITHUB_REF_NAME: 'main' }
	});
	assert.equal(done.status, 0, done.stderr);
	// Every cell is red in a run that publishes nothing: nothing is left to qualify.
	assert.deepEqual(done.calls.slice(1), [
		['chosen', 'ready'],
		['fetch', 55, 'managed-ollama-unqualified-amd64'],
		['verify', 'managed-ollama-unqualified-amd64', 'amd64', SHA, 1]
	]);
	const [archive, provenance] = Handoff.members(contract, 'amd64');
	assert.deepEqual(done.inputs, { [archive]: archive, [provenance]: provenance });
	assert.equal(
		done.stdout,
		'::warning::The amd64 Ollama of this build was not qualified: its cell failed or found no Mac. ' +
			'This run publishes nothing.\n'
	);
}

function theChoiceWaitsForWhatIsMissing() {
	const chosen = (options) =>
		command(['await-qualified'], options).calls.filter(([kind]) => /^(qualify|chosen)$/.test(kind));
	// A red cell whose build is not sealed yet is waited for.
	const unsealed = { red: true, sealed: 'wait', env: { GITHUB_REF_NAME: 'main' } };
	assert.deepEqual(chosen(unsealed), [['chosen', 'wait']]);
	// A run that may publish never takes an unqualified build.
	const published = {
		ERGOPTI_DEV_RELEASE_RELEASE: 'true',
		ERGOPTI_DEV_RELEASE_PRERELEASE: 'false'
	};
	assert.deepEqual(chosen({ red: true, env: published }), [
		['qualify', ['arm64', 'amd64']],
		['chosen', 'ready']
	]);
}

/** An input another step left is never written over. */
function anInputAlreadyThereIsNotReplaced() {
	const kept = command(['await-qualified'], { kept: [KEPT], existing: asset });
	assert.equal(kept.status, 1);
	assert.match(kept.stderr, /EEXIST/);
	const [archive] = Handoff.members(contract, 'amd64');
	const unqualified = [{ architecture: 'amd64', id: 55, attempt: 1 }];
	const sealed = command(['await-qualified'], { unqualified, existing: archive });
	assert.equal(sealed.status, 1);
	assert.match(sealed.stderr, /EEXIST/);
	const foreign = { ...KEPT, workflow_run: { ...KEPT.workflow_run, head_sha: 'x' } };
	assert.throws(
		() => Reuse.selectReusable([foreign], { repositoryId: 7, branch: 'topic' }),
		/Invalid commit of kept inputs/
	);
}

function theNameAndTheRefusals() {
	const named = command(['qualified-name']);
	assert.equal(named.status, 0, named.stderr);
	assert.equal(named.output, `name=${NAME}\n`);
	assert.deepEqual(named.calls, []);
	for (const [args, message] of [
		[[], /\[FAIL\] qualified managed Ollama inputs: /],
		[['qualified-name', 'x'], /\[FAIL\] qualified managed Ollama inputs: /],
		[['other'], /\[FAIL\] qualified managed Ollama inputs: Unknown command\n/]
	]) {
		const refused = command(args);
		assert.equal(refused.status, 1, args.join(' '));
		assert.match(refused.stderr, message);
		assert.equal(refused.output, '');
	}
	assertSilentImport(SCRIPT);
}

theKeptInputsReplaceTheAppleSiliconOnes();
theRunQualifiesItsOwnWhenNothingIsKept();
anUnqualifiedBuildIsPackagedWithAWarning();
theChoiceWaitsForWhatIsMissing();
anInputAlreadyThereIsNotReplaced();
theNameAndTheRefusals();
console.log('PASS managed Ollama inputs command: what it installs, writes and says');
