// tools/test/test-prerelease-fast-workflow.cjs

/**
 * ==============================================================================
 * MODULE: Fast Prerelease Workflow Contract
 * DESCRIPTION:
 * The prerelease-fast.yml workflow publishes a dev prerelease without the
 * test suites, for testers who need a fix while ci.yml is red for another
 * reason. This test holds it to the maintainer's terms of 2026-12-14.
 *
 * ROOT CAUSE ENCODED:
 * A second release path is two copies of the build and the publication unless
 * both workflows run the same units, and a copy drifts: the next fix to one
 * would leave the other publishing differently. A bypass of the test stages is
 * also a hazard to the full CI if it can reach ci.yml's lanes. So:
 * 1. The shared units: ci-windows.yml's package-windows, ci-linux.yml's
 *    package-linux, ci-macos.yml's e2e-ollama-build and package-macos and
 *    ci-release.yml's release run the same composite actions the fast
 *    workflow runs, and no workflow file holds a step of an action.
 * 2. No bypass in the full CI: the package jobs still admit their test stages
 *    before the build action (package-macos its E2E stage and its native
 *    qualification receipts), the release job still publishes the three OSes
 *    with no fast notice, and no pipeline file names the fast workflow.
 * 3. The fast workflow: dispatch only, its own concurrency group, read-only
 *    token but for publish, the exact inputs, a publish that waits for every
 *    selected build.
 * 4. Its plan (fast-prerelease-plan.sh of the CI tools), run for real against
 *    temporary repositories: the tag numbering beside ci.yml's dev counter
 *    (dev-release-series.sh beside it) without collision, the macOS build
 *    number Sparkle must order after the published one (2026-12-18: a fast
 *    run number below ci.yml's would never be offered), and every refused
 *    input, main included.
 * ==============================================================================
 */

'use strict';

// A hook's GIT_DIR / GIT_INDEX_FILE must not reach a fixture repository's git calls.
require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();

const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const YAML = require('yaml');
const pipeline = require('./ci-pipeline.cjs');
const { bashExecutable, bashPath } = require('../lib/host/git-bash.cjs');
const { sharedRel } = require('../lib/paths.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = pipeline.ROOT;
// Every path from manifest/paths.json, never spelled here.
const WORKFLOW = (name) => repoPaths.rel('github.workflows', name);
const ACTION = (name) => `./${repoPaths.rel('github', 'actions', name)}`;
const FAST_REL = WORKFLOW('prerelease-fast.yml');
const ACTIONS = {
	windows: ACTION('build-windows'),
	linux: ACTION('build-linux'),
	ollama: ACTION('build-managed-ollama'),
	macos: ACTION('build-macos'),
	android: ACTION('build-android'),
	ios: ACTION('build-ios'),
	words: ACTION('build-words'),
	phoneFiles: ACTION('build-phone-files'),
	phoneReading: ACTION('read-phone-files'),
	publish: ACTION('publish-release')
};
const PLAN_SCRIPT = repoPaths.rel('tools.ci', 'release/fast-prerelease-plan.sh');
const SERIES_SCRIPT = repoPaths.rel('tools.ci', 'release/dev-release-series.sh');
let passed = 0;

/** Runs one named check and counts it. */
function check(name, body) {
	try {
		body();
		passed++;
	} catch (error) {
		error.message = `${name}: ${error.message}`;
		throw error;
	}
}

const fastText = fs.readFileSync(path.join(ROOT, FAST_REL), 'utf8');
const fast = YAML.parse(fastText);

/** Returns the steps of one job of the fast workflow that run `uses`. */
function stepsUsing(job, uses) {
	return (fast.jobs[job]?.steps ?? []).filter((step) => step.uses === uses);
}

// ==================================
// ==================================
// ======= 1/ The Shared Units ======
// ==================================
// ==================================

check('both workflows run the same build and publication actions', () => {
	for (const [job, action] of [
		['package-windows', ACTIONS.windows],
		['package-linux', ACTIONS.linux],
		['e2e-ollama-build', ACTIONS.ollama],
		['package-macos', ACTIONS.macos],
		['android-apk', ACTIONS.android],
		['ios-packages', ACTIONS.ios],
		['computer-words', ACTIONS.words],
		['phone-files', ACTIONS.phoneFiles],
		['phone-files-read', ACTIONS.phoneReading],
		['release', ACTIONS.publish]
	]) {
		const calls = pipeline
			.steps(pipeline.job(job))
			.filter((step) => pipeline.stepField(step.body, 'uses') === action);
		assert.equal(calls.length, 1, `${job} must run ${action} once`);
	}
	assert.equal(stepsUsing('windows', ACTIONS.windows).length, 1);
	assert.equal(stepsUsing('linux', ACTIONS.linux).length, 1);
	assert.equal(stepsUsing('macos-ollama', ACTIONS.ollama).length, 1);
	assert.equal(stepsUsing('macos', ACTIONS.macos).length, 1);
	assert.equal(stepsUsing('android', ACTIONS.android).length, 1);
	assert.equal(stepsUsing('ios', ACTIONS.ios).length, 1);
	assert.equal(stepsUsing('words', ACTIONS.words).length, 1);
	assert.equal(stepsUsing('phone-files', ACTIONS.phoneFiles).length, 1);
	assert.equal(stepsUsing('phone-files-read', ACTIONS.phoneReading).length, 1);
	assert.equal(stepsUsing('publish', ACTIONS.publish).length, 1);
	assert.deepEqual(
		pipeline
			.actions()
			.map((entry) => entry.rel)
			.sort(),
		// These prepare a runner or keep evidence; no package comes from them.
		[
			...Object.values(ACTIONS),
			...['install-android-tools', 'install-wine', 'upload-artifact'].map(ACTION)
		]
			.map((action) => `${action.slice(2)}/action.yml`)
			.sort()
	);
});

check('the loader follows an action that runs another, and refuses one that runs itself', () => {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'pipeline-'));
	const write = (rel, text) => {
		fs.mkdirSync(path.dirname(path.join(root, rel)), { recursive: true });
		fs.writeFileSync(path.join(root, rel), text);
	};
	const action = (name, step) =>
		write(
			`${ACTION(name).slice(2)}/action.yml`,
			`runs:\n  using: composite\n  steps:\n    - name: From ${name}\n      ${step}\n`
		);
	try {
		const job = `  a:\n    steps:\n      - uses: ${ACTION('outer')}\n`;
		write(WORKFLOW('ci.yml'), `jobs:\n${job}  b:\n    uses: ./${WORKFLOW('ci-other.yml')}\n`);
		write(WORKFLOW('ci-other.yml'), `jobs:\n${job.replace('  a:', '  c:')}`);
		action('outer', `uses: ${ACTION('inner')}`);
		action('inner', 'run: echo inner');
		assert.match(pipeline.open(root).job('a'), /From outer[^]*From inner[^]*echo inner/);
		action('inner', `uses: ${ACTION('outer')}`);
		assert.throws(() => pipeline.open(root).job('a'), /an action runs itself/);
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
});

check('neither caller keeps a copy of a shared step', () => {
	// The raw job bodies, before the loader inlines anything: the jobs that run
	// an action, and the whole fast workflow. (A test job may build its own
	// helper under the same step name; that is no release step.)
	const raw = (rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8');
	const callers = [
		[WORKFLOW('ci-windows.yml'), 'package-windows'],
		[WORKFLOW('ci-linux.yml'), 'package-linux'],
		[WORKFLOW('ci-macos.yml'), 'e2e-ollama-build'],
		[WORKFLOW('ci-macos.yml'), 'package-macos'],
		[WORKFLOW('ci-release.yml'), 'android-apk'],
		[WORKFLOW('ci-release.yml'), 'ios-packages'],
		[WORKFLOW('ci-release.yml'), 'computer-words'],
		[WORKFLOW('ci-release.yml'), 'phone-files'],
		[WORKFLOW('ci-release.yml'), 'phone-files-read'],
		[WORKFLOW('ci-release.yml'), 'release']
	].map(([rel, id]) => ({
		where: `${rel} ${id}`,
		text: pipeline.jobsOfText(raw(rel), rel).find((job) => job.id === id).body
	}));
	callers.push({ where: FAST_REL, text: fastText });
	let names = 0;
	for (const action of Object.values(ACTIONS)) {
		const parsed = YAML.parse(raw(`${action.slice(2)}/action.yml`));
		assert.equal(parsed.runs.using, 'composite', `${action} must be a composite action`);
		for (const step of parsed.runs.steps) {
			if (!step.name) continue;
			names++;
			for (const caller of callers) {
				assert.ok(
					!caller.text.split('\n').some((line) => line.trim() === `- name: ${step.name}`),
					`${caller.where} copies the step "${step.name}" of ${action}`
				);
			}
		}
	}
	assert.ok(names > 90, `only ${names} shared step names were read`);
	// The guard can fail: a pasted step is found.
	const sample = (YAML.parse(raw(`${ACTIONS.windows.slice(2)}/action.yml`)).runs.steps.at(-1) || {})
		.name;
	const pasted = `${callers[0].text}\n      - name: ${sample}\n`;
	assert.ok(pasted.split('\n').some((line) => line.trim() === `- name: ${sample}`));
});

// ==========================================
// ==========================================
// ======= 2/ No Bypass In The Full CI ======
// ==========================================
// ==========================================

check('the full CI keeps its admissions, its three OSes and no fast notice', () => {
	for (const [job, lane] of [
		['package-windows', 'windows'],
		['package-linux', 'linux']
	]) {
		const steps = pipeline.steps(pipeline.job(job));
		const build = steps.findIndex((step) => /^ {8}uses: \.\/\.github\/actions\//m.test(step.body));
		assert.ok(build >= 0, `${job} builds with the shared action`);
		assert.ok(pipeline.needsOf(pipeline.job(`${lane}-ok`)).includes(job));
		assert.equal(
			pipeline.stepField(steps[build].body, 'if'),
			null,
			`${job} builds unconditionally`
		);
		assert.match(steps[build].body, /^ {10}release: \$\{\{ inputs\.release \}\}$/m);
	}
	// package-macos builds only once its E2E stage was admitted and the qualified
	// managed Ollama inputs arrived.
	const macos = pipeline.steps(pipeline.job('package-macos'));
	const at = (predicate, what) => {
		const index = macos.findIndex(predicate);
		assert.ok(index >= 0, `package-macos has no ${what}`);
		return index;
	};
	const admitted = at(
		(step) =>
			(pipeline.runOf(step.body) ?? []).some((line) =>
				line.startsWith(
					`node ${repoPaths.rel('tools.ci', 'verdicts/macos-stage-roles.cjs')} admit build `
				)
			),
		'E2E stage admission'
	);
	const qualified = at(
		(step) =>
			(pipeline.runOf(step.body) ?? []).includes(
				`node ${repoPaths.rel('tools.ci', 'release/managed-ollama-reuse.cjs')} await-qualified`
			),
		'qualified input wait'
	);
	const built = at(
		(step) => pipeline.stepField(step.body, 'uses') === ACTIONS.macos,
		'build action call'
	);
	assert.ok(admitted < qualified && qualified < built);
	assert.equal(
		pipeline.stepField(macos[built].body, 'if'),
		"${{ steps.stage-admission.outcome == 'success' }}"
	);
	assert.match(macos[built].body, /^ {10}release: \$\{\{ inputs\.release \}\}$/m);
	assert.match(macos[built].body, /^ {10}build_number: \$\{\{ github\.run_number \}\}$/m);
	const release = pipeline.job('release');
	assert.equal(
		pipeline.field(release, 'if'),
		"github.event_name == 'push' && needs.publication-plan.outputs.release == 'true'"
	);
	const call = pipeline.step(release, 'Publish the release, its feeds and its notes');
	assert.match(call, /^ {10}platforms: windows,macos,linux$/m);
	assert.match(call, /^ {10}fast: 'false'$/m);
	assert.doesNotMatch(call, /^ {10}notes:/m, 'a full release carries no fast note');
	for (const { rel, text } of pipeline.files()) {
		const code = text.split('\n').filter((line) => !line.trimStart().startsWith('#'));
		assert.ok(
			!code.some((line) => line.includes('prerelease-fast')),
			`${rel} must not reach the fast workflow`
		);
		assert.ok(!text.includes("fast: 'true'"), `${rel} must never publish as a fast prerelease`);
	}
});

check('the fast workflow calls no lane of the full CI', () => {
	assert.doesNotMatch(fastText, /uses: \.\/\.github\/workflows\//);
	assert.doesNotMatch(fastText, /ci-stage-status\.cjs|publication-plan\.cjs/);
});

// ======================================
// ======================================
// ======= 3/ The Fast Workflow =========
// ======================================
// ======================================

check('dispatch only, its own concurrency group, write only to publish', () => {
	assert.deepEqual(Object.keys(fast.on), ['workflow_dispatch']);
	const inputs = fast.on.workflow_dispatch.inputs;
	assert.deepEqual(Object.keys(inputs), ['ref', 'os', 'notes', 'offer_to_dev_updater']);
	assert.equal(inputs.ref.default, 'dev');
	assert.equal(inputs.os.type, 'choice');
	assert.deepEqual(inputs.os.options, ['windows', 'linux', 'windows+linux', 'all']);
	assert.equal(inputs.os.default, 'windows');
	assert.equal(inputs.offer_to_dev_updater.type, 'boolean');
	assert.equal(inputs.offer_to_dev_updater.default, false);
	assert.deepEqual(fast.concurrency, { group: 'prerelease-fast', 'cancel-in-progress': false });
	const root = YAML.parse(fs.readFileSync(path.join(ROOT, pipeline.ENTRY_REL), 'utf8'));
	assert.ok(!String(root.concurrency.group).includes('prerelease-fast'));
	assert.deepEqual(fast.permissions, { contents: 'read' });
	for (const [id, job] of Object.entries(fast.jobs)) {
		if (id === 'publish') assert.deepEqual(job.permissions, { contents: 'write' });
		else assert.equal(job.permissions, undefined, `${id} must keep the read-only token`);
	}
	const publish = stepsUsing('publish', ACTIONS.publish)[0].with;
	assert.equal(publish.fast, 'true');
	assert.equal(publish.prerelease, '${{ needs.plan.outputs.prerelease }}');
	assert.equal(publish.platforms, '${{ needs.plan.outputs.platforms }}');
	assert.equal(publish.source_sha, '${{ needs.plan.outputs.sha }}');
	for (const job of ['windows', 'linux', 'macos-ollama', 'macos', 'publish']) {
		const checkout = fast.jobs[job].steps.find((step) => step.uses === 'actions/checkout@v4');
		assert.equal(
			checkout.with.ref,
			'${{ needs.plan.outputs.sha }}',
			`${job} builds the planned commit`
		);
	}
	assert.equal(stepsUsing('windows', ACTIONS.windows)[0].with.release, 'true');
	// The macOS lane builds both managed Ollama architectures on ci-macos.yml's
	// hosts, then the application from exactly those inputs, as a release.
	const { HOSTS } = require('../ci/verdicts/macos-stage-roles.cjs');
	assert.deepEqual(
		fast.jobs['macos-ollama'].strategy.matrix.include,
		['arm64', 'amd64'].map((architecture) => ({ architecture, runner: HOSTS[architecture].runner }))
	);
	assert.equal(fast.jobs.macos['runs-on'], HOSTS.host.runner);
	assert.deepEqual(fast.jobs.macos.needs, ['plan', 'macos-ollama']);
	const ollama = stepsUsing('macos-ollama', ACTIONS.ollama)[0].with;
	assert.equal(ollama.release, 'true');
	assert.equal(ollama.source_sha, '${{ needs.plan.outputs.sha }}');
	assert.equal(ollama.tag, '${{ needs.plan.outputs.tag }}');
	const app = stepsUsing('macos', ACTIONS.macos)[0].with;
	assert.equal(app.release, 'true');
	assert.equal(app.source_sha, '${{ needs.plan.outputs.sha }}');
	assert.equal(app.build_number, '${{ needs.plan.outputs.macos_build }}');
	const received = fast.jobs.macos.steps.find(
		(step) => step.uses === 'actions/download-artifact@v4'
	);
	assert.equal(received.with.path, '${{ runner.temp }}/managed-ollama-package/inputs');
	assert.equal(received.with['merge-multiple'], true);
	for (const job of ['macos-ollama', 'macos'])
		assert.equal(fast.jobs[job].if, "needs.plan.outputs.lane_macos == 'true'");
});

check('publish waits for every selected build and skips none', () => {
	const condition = fast.jobs.publish.if.replace(/\s+/g, ' ');
	for (const lane of ['windows', 'linux', 'macos']) {
		assert.ok(
			condition.includes(
				`(needs.plan.outputs.lane_${lane} == 'true' && needs.${lane}.result == 'success' || needs.plan.outputs.lane_${lane} == 'false' && needs.${lane}.result == 'skipped')`
			),
			`publish must require the ${lane} build when selected`
		);
	}
	assert.ok(condition.startsWith("always() && !cancelled() && needs.plan.result == 'success'"));
});

check('the shared release step never marks a prerelease latest', () => {
	const create = pipeline.step(
		pipeline.job('release'),
		'Create draft release, verify assets and publish'
	);
	assert.ok(create.includes('true) flags+=("--prerelease") ;;'));
	assert.ok(!create.includes('--latest'), 'no step may ask GitHub to mark a release latest');
});

// ======================================
// ======================================
// ======= 4/ The Plan, Executed ========
// ======================================
// ======================================

const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-fast-plan-'));
const emptyConfig = path.join(scratch, 'empty.gitconfig');
fs.writeFileSync(emptyConfig, '');
const GIT_ENV = {
	...process.env,
	GIT_CONFIG_NOSYSTEM: '1',
	GIT_CONFIG_GLOBAL: emptyConfig,
	GIT_AUTHOR_NAME: 'CI Test',
	GIT_AUTHOR_EMAIL: 'ci@example.invalid',
	GIT_COMMITTER_NAME: 'CI Test',
	GIT_COMMITTER_EMAIL: 'ci@example.invalid'
};

/** Runs git and returns its trimmed stdout, failing on any error. */
function git(cwd, ...args) {
	const result = spawnSync('git', args, { cwd, env: GIT_ENV, encoding: 'utf8' });
	assert.equal(result.status, 0, `git ${args.join(' ')}: ${result.stderr}`);
	return result.stdout.trim();
}

/** Commits once on the current branch, with the shared actions unless told otherwise. */
function commit(work, message, withActions = true) {
	for (const action of Object.values(ACTIONS)) {
		const file = path.join(work, action, 'action.yml');
		if (withActions) {
			fs.mkdirSync(path.dirname(file), { recursive: true });
			fs.writeFileSync(file, `# ${message}\n`);
		} else fs.rmSync(path.dirname(file), { recursive: true, force: true });
	}
	git(work, 'add', '-A', '.github');
	git(work, 'commit', '--quiet', '--allow-empty', '-m', message);
	return git(work, 'rev-parse', 'HEAD');
}

/** One published Sparkle feed naming one build. */
function appcast(build) {
	return `<?xml version="1.0" encoding="utf-8"?>\n<rss><channel><item>\n      <sparkle:version>${build}</sparkle:version>\n</item></channel></rss>\n`;
}

/**
 * Publishes the sparkle-appcasts branch of origin with the given dev and main
 * builds, as publish-release leaves it, and fetches it into the clone.
 */
function feeds(work, dev, main) {
	const branch = path.join(scratch, `${path.basename(work)}-feeds`);
	fs.rmSync(branch, { recursive: true, force: true });
	git(scratch, 'init', '--quiet', '--initial-branch=sparkle-appcasts', branch);
	fs.writeFileSync(path.join(branch, 'appcast-dev.xml'), appcast(dev));
	fs.writeFileSync(path.join(branch, 'appcast-main.xml'), appcast(main));
	git(branch, 'add', '-A');
	git(branch, 'commit', '--quiet', '-m', 'chore: feeds');
	git(
		branch,
		'push',
		'--quiet',
		'--force',
		git(work, 'remote', 'get-url', 'origin'),
		'sparkle-appcasts'
	);
	git(
		work,
		'fetch',
		'--quiet',
		'--force',
		'origin',
		'+sparkle-appcasts:refs/remotes/origin/sparkle-appcasts'
	);
}

/**
 * Builds an origin with a dev branch and the given tags on its head, and a
 * full clone holding the plan's own tools.
 */
function repository(name, tags) {
	const origin = path.join(scratch, `${name}.git`);
	const work = path.join(scratch, name);
	git(scratch, 'init', '--quiet', '--bare', origin);
	git(scratch, 'init', '--quiet', '--initial-branch=dev', work);
	git(work, 'remote', 'add', 'origin', origin);
	commit(work, 'chore: start');
	for (const tag of tags) {
		commit(work, `feat: before ${tag}`);
		git(work, 'tag', tag);
	}
	commit(work, 'fix: the fix testers need');
	git(work, 'push', '--quiet', 'origin', 'dev', '--tags');
	git(work, 'fetch', '--quiet', '--tags', 'origin');
	for (const relative of [
		PLAN_SCRIPT,
		SERIES_SCRIPT,
		repoPaths.rel('tools.build', 'release-channel.cjs'),
		// The plan finds the actions folder through the paths manifest.
		repoPaths.rel('tools.lib', 'repo-paths.cjs'),
		repoPaths.MANIFEST_REL,
		sharedRel('updater', 'data', 'channels.json'),
		sharedRel('updater', 'data', 'version.js'),
		sharedRel('ui', 'update_channels.js')
	]) {
		const target = path.join(work, relative);
		fs.mkdirSync(path.dirname(target), { recursive: true });
		fs.copyFileSync(path.join(ROOT, relative), target);
	}
	return work;
}

/** Runs the real plan; returns its exit status, outputs and stderr. */
function plan(work, inputs) {
	const result = spawnSync(
		bashExecutable(),
		['--noprofile', '--norc', bashPath(path.join(work, PLAN_SCRIPT))],
		{
			cwd: work,
			encoding: 'utf8',
			timeout: HANG_BOUND_MS,
			env: {
				...GIT_ENV,
				FAST_REF: 'dev',
				FAST_OS: 'windows',
				FAST_NOTES: '',
				FAST_OFFER: 'false',
				GITHUB_REF: 'refs/heads/dev',
				GITHUB_SHA: git(work, 'rev-parse', 'refs/remotes/origin/dev'),
				GITHUB_RUN_NUMBER: '7',
				...inputs
			}
		}
	);
	if (result.error) throw result.error;
	const outputs = {};
	for (const line of result.stdout.split('\n')) {
		const at = line.indexOf('=');
		if (at > 0) outputs[line.slice(0, at)] = line.slice(at + 1);
	}
	return { status: result.status, outputs, stderr: result.stderr };
}

/** Asserts a refused plan names its reason and prints no output. */
function refused(work, inputs, reason) {
	const result = plan(work, inputs);
	assert.notEqual(result.status, 0, `${JSON.stringify(inputs)} must be refused`);
	assert.match(result.stderr, reason);
	assert.deepEqual(result.outputs, {}, 'a refused plan emits no output');
}

/** The next dev tag of ci.yml's own rule in this clone. */
function nextDevTag(work) {
	const result = spawnSync(
		bashExecutable(),
		['--noprofile', '--norc', '-c', `. ${SERIES_SCRIPT} && dev_release_series && echo "$tag"`],
		{ cwd: work, env: GIT_ENV, encoding: 'utf8' }
	);
	assert.equal(result.status, 0, result.stderr);
	return result.stdout.trim();
}

try {
	const work = repository('numbering', ['v1.1.5', 'v1.1.5-dev.1', 'v1.1.6-dev.1', 'v1.1.6-dev.2']);
	const head = git(work, 'rev-parse', 'HEAD');

	check('an unoffered fast prerelease takes the next fast number after the newest dev tag', () => {
		const first = plan(work, { FAST_NOTES: 'Windows test prerelease' });
		assert.equal(first.status, 0, first.stderr);
		assert.deepEqual(first.outputs, {
			sha: head,
			tag: 'v1.1.6-dev.2.fast.1',
			version: '1.1.6-dev.2.fast.1',
			title: 'Ergopti v1.1.6-dev.2.fast.1',
			channel: 'dev',
			prerelease: 'true',
			platforms: 'windows',
			lane_windows: 'true',
			lane_linux: 'false',
			lane_macos: 'false',
			macos_build: '',
			offer: 'false',
			linux_version: ''
		});
		// ci.yml's counter ignores the fast tag: its next dev prerelease is
		// unchanged, and semver orders it after the fast one.
		git(work, 'tag', 'v1.1.6-dev.2.fast.1');
		git(work, 'push', '--quiet', 'origin', 'v1.1.6-dev.2.fast.1');
		assert.equal(nextDevTag(work), 'v1.1.6-dev.3');
		const second = plan(work, { FAST_OS: 'linux' });
		assert.equal(second.status, 0, second.stderr);
		assert.equal(second.outputs.tag, 'v1.1.6-dev.2.fast.2');
		assert.equal(second.outputs.platforms, 'linux');
		assert.equal(second.outputs.lane_windows, 'false');
	});

	check('an offered fast prerelease is the next dev prerelease and needs both OSes', () => {
		refused(work, { FAST_OFFER: 'true' }, /needs os=windows\+linux or all/);
		refused(work, { FAST_OFFER: 'true', FAST_OS: 'linux' }, /needs os=windows\+linux or all/);
		const offered = plan(work, { FAST_OFFER: 'true', FAST_OS: 'windows+linux' });
		assert.equal(offered.status, 0, offered.stderr);
		assert.equal(offered.outputs.tag, nextDevTag(work));
		assert.equal(offered.outputs.tag, 'v1.1.6-dev.3');
		assert.equal(offered.outputs.linux_version, '1.1.6-dev.3');
		assert.equal(offered.outputs.platforms, 'windows,linux');
		assert.equal(offered.outputs.lane_macos, 'false');
		assert.equal(offered.outputs.macos_build, '');
	});

	check(
		'macOS is built only offered, from the dispatched commit, after the published build',
		() => {
			refused(work, { FAST_OS: 'all' }, /os=all needs offer_to_dev_updater=true/);
			refused(
				work,
				{ FAST_OS: 'macos', FAST_OFFER: 'true' },
				/is not windows, linux, windows\+linux or all/
			);
			const all = { FAST_OS: 'all', FAST_OFFER: 'true' };
			refused(work, all, /no sparkle-appcasts branch/);
			// ci.yml's build 5047 is on main and dev: B.R orders after it, before 5048.
			feeds(work, '5047', '5047');
			const offered = plan(work, all);
			assert.equal(offered.status, 0, offered.stderr);
			assert.equal(offered.outputs.tag, 'v1.1.6-dev.3');
			assert.equal(offered.outputs.platforms, 'windows,macos,linux');
			assert.equal(offered.outputs.lane_windows, 'true');
			assert.equal(offered.outputs.lane_linux, 'true');
			assert.equal(offered.outputs.lane_macos, 'true');
			assert.equal(offered.outputs.macos_build, '5047.7');
			// The highest feed wins, and an earlier fast build's B.R keeps its B.
			feeds(work, '5047.3', '5101');
			assert.equal(plan(work, { ...all, GITHUB_RUN_NUMBER: '12' }).outputs.macos_build, '5101.12');
			feeds(work, '5047.3', '5010');
			assert.equal(plan(work, { ...all, GITHUB_RUN_NUMBER: '12' }).outputs.macos_build, '5047.12');
			refused(work, { ...all, GITHUB_RUN_NUMBER: '' }, /is not a run number/);
			feeds(work, 'none', '5010');
			refused(work, all, /appcast-dev\.xml on sparkle-appcasts names no single build number/);
			feeds(work, '5047', '5047');
			const older = git(work, 'rev-parse', 'HEAD~1');
			refused(work, { ...all, FAST_REF: older }, /not the dispatched commit/);
			// Windows and Linux alone never read the feeds or the dispatched commit.
			assert.equal(plan(work, { FAST_REF: older, GITHUB_SHA: '' }).status, 0);
		}
	);

	check('a full SHA on dev is built as given; one off dev is refused', () => {
		const older = git(work, 'rev-parse', 'HEAD~1');
		assert.equal(plan(work, { FAST_REF: older }).outputs.sha, older);
		git(work, 'checkout', '--quiet', '-b', 'side');
		const side = commit(work, 'feat: not on dev');
		git(work, 'push', '--quiet', 'origin', 'side');
		git(work, 'fetch', '--quiet', 'origin');
		refused(work, { FAST_REF: side }, /is not on origin\/dev/);
		refused(work, { FAST_REF: 'side' }, /is not on origin\/dev/);
		git(work, 'checkout', '--quiet', 'dev');
	});

	check('main, a lone macOS and malformed inputs are refused', () => {
		for (const ref of ['main', 'refs/heads/main', 'origin/main'])
			refused(work, { FAST_REF: ref }, /names main/);
		refused(work, { GITHUB_REF: 'refs/heads/main' }, /dispatched from main/);
		refused(work, { FAST_OS: 'macos' }, /is not windows, linux, windows\+linux or all/);
		refused(work, { FAST_OS: 'windows+macos' }, /is not windows, linux, windows\+linux or all/);
		refused(work, { FAST_OS: '' }, /is not windows, linux, windows\+linux or all/);
		refused(work, { FAST_OFFER: 'yes' }, /is not true or false/);
		refused(work, { FAST_REF: '' }, /ref is empty/);
		refused(work, { FAST_REF: '-f' }, /is not a branch, tag or commit name/);
		refused(work, { FAST_REF: 'nowhere' }, /neither a branch of origin/);
		refused(work, { FAST_NOTES: 'x'.repeat(501) }, /at most 500/);
		refused(work, { FAST_NOTES: 'two\nlines' }, /one line/);
		refused(work, { FAST_NOTES: 'a <!-- b' }, /HTML comment marker/);
		// Release notes are English: the v1.2.1-dev.4 and .5 notes shipped French.
		refused(work, { FAST_NOTES: 'Pré-version de test' }, /written in English/);
		refused(work, { FAST_NOTES: 'menu « Debug »' }, /written in English/);
		assert.equal(
			plan(work, { FAST_NOTES: 'x'.repeat(500) }).status,
			0,
			'a 500-character note is admitted'
		);
	});

	check('a commit without the shared actions is refused', () => {
		const bare = repository('predates', ['v1.1.5']);
		const lacking = commit(bare, 'chore: before the shared actions', false);
		git(bare, 'push', '--quiet', 'origin', 'dev');
		git(bare, 'fetch', '--quiet', 'origin');
		refused(bare, { FAST_REF: lacking }, /predates \.github\/actions\//);
		const first = plan(bare, {});
		assert.notEqual(first.status, 0, 'the dev head itself lacks the actions here');
	});

	check('after a minor stable release the fast number starts on the new core', () => {
		// The 1.2.0 release of 2026-12-16 followed v1.1.6-dev.3 and its fast
		// build: a fast build after it must order after 1.2.0, so it takes the
		// new core's counter 0, never v1.1.6-dev.3.fast.2.
		const minor = repository('minor', ['v1.1.5', 'v1.1.6-dev.3', 'v1.1.6-dev.3.fast.1', 'v1.2.0']);
		assert.equal(nextDevTag(minor), 'v1.2.1-dev.1');
		const fast = plan(minor, {});
		assert.equal(fast.status, 0, fast.stderr);
		assert.equal(fast.outputs.tag, 'v1.2.1-dev.0.fast.1');
		// Its core, 1.2.1, is what semver orders after 1.2.0.
		assert.equal(fast.outputs.version, '1.2.1-dev.0.fast.1');
		const offered = plan(minor, { FAST_OFFER: 'true', FAST_OS: 'windows+linux' });
		assert.equal(offered.outputs.tag, 'v1.2.1-dev.1');
	});

	check('the fast number follows a dev series that a request moved to a higher version', () => {
		const major = repository('major', ['v1.2.0', 'v1.2.1-dev.7', 'v2.0.0-dev.1', 'v1.2.1']);
		assert.equal(nextDevTag(major), 'v2.0.0-dev.2');
		assert.equal(plan(major, {}).outputs.tag, 'v2.0.0-dev.1.fast.1');
		const offered = plan(major, { FAST_OFFER: 'true', FAST_OS: 'windows+linux' });
		assert.equal(offered.outputs.tag, 'v2.0.0-dev.2');
	});

	check('a taken tag is refused, never reused', () => {
		const taken = repository('taken', ['v1.1.5', 'v1.1.6-dev.1']);
		const head2 = git(taken, 'rev-parse', 'HEAD');
		// Pushed on origin but absent from the clone's listing: ls-remote sees it.
		git(taken, 'push', '--quiet', 'origin', `${head2}:refs/tags/v1.1.6-dev.1.fast.1`);
		refused(taken, {}, /already exists on origin/);
	});
} finally {
	fs.rmSync(scratch, { recursive: true, force: true });
}

console.log(`[OK] fast prerelease workflow: ${passed} check(s)`);
