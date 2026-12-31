// tools/ci/local/actions.cjs

/**
 * ==============================================================================
 * MODULE: Published Actions, Here
 * DESCRIPTION:
 * What each published action the workflows use does to a job, on this host. An
 * action nobody described here makes its job red, never skipped in silence.
 *
 * FEATURES & RATIONALE:
 * 1. Languages come in the version the step asks for: Node from its own
 *    archive, Python, Go and Java from their official images, kept beside the
 *    runs and mounted read-only in every job.
 * 2. The checkout is made from a copy of this repository that holds the commit
 *    under test, with GitHub's depth: a script that needs more history must
 *    fetch it, as on the CI.
 * 3. A cache never hits: the job runs its cold path, the one a hit hides.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { docker } = require('./job-box.cjs');
const { selectedFiles, storeArtifact, storedArtifacts } = require('./artifacts.cjs');

/** Where a job finds the languages it asked for, and where the shelf is mounted. */
const TOOLS = '/opt/hostedtoolcache';
const SHELF = '/opt/ci-local-languages';

/**
 * A language kept on this host, made once and moved into place whole.
 * @param {string} shelf The folder of the languages.
 * @param {string} name Its folder: the language and its version.
 * @param {(folder: string) => void} make Fills a new folder.
 */
function onShelf(shelf, name, make) {
	const kept = path.join(shelf, name);
	if (fs.existsSync(kept)) return;
	fs.mkdirSync(shelf, { recursive: true });
	const draft = fs.mkdtempSync(path.join(shelf, '.new-'));
	fs.chmodSync(draft, 0o755);
	make(draft);
	try {
		fs.renameSync(draft, kept);
	} catch (error) {
		// Another job made it first.
		if (!fs.existsSync(kept)) throw error;
		fs.rmSync(draft, { recursive: true, force: true });
	}
}

/** Copies a folder of an official image. */
function fromImage(image, folder, to) {
	const id = docker(['create', image, 'true']).trim().split('\n').at(-1);
	try {
		docker(['cp', `${id}:${folder}/.`, to]);
	} finally {
		docker(['rm', id]);
	}
}

/**
 * Gives a job a language of the shelf and puts it first on the PATH of the later
 * steps. A layer of the job's own lies over it: a step may install packages in it.
 * @returns {Promise<number>} The exit status.
 */
async function useLanguage(job, name, env = {}) {
	const layer = path.posix.join(job.folder, 'layers', name);
	const script =
		'mkdir -p "$2/upper" "$2/work" "$3" && chown "$4" "$2/upper" && ' +
		'mount -t overlay overlay -o "lowerdir=$1,upperdir=$2/upper,workdir=$2/work" "$3"';
	const target = path.posix.join(TOOLS, name);
	const status = await job.asRoot([
		'sh',
		'-c',
		script,
		'language',
		path.posix.join(SHELF, name),
		layer,
		target,
		job.user
	]);
	job.path.unshift(path.posix.join(target, 'bin'));
	Object.assign(job.env, env);
	return status;
}

const ACTIONS = {
	'actions/checkout': async (
		job,
		{ ref, path: folder = '.', 'fetch-depth': depth = 1, filter }
	) => {
		const cwd = path.posix.join(job.workspace, folder);
		const target = ref || job.contexts.github.sha;
		const isWhole = Number(depth) === 0;
		// The remote keeps its public name; the box's Git configuration names the copy here.
		const script = [
			'set -euo pipefail',
			'mkdir -p "$1" && cd "$1"',
			'git init --quiet --initial-branch=checkout-local',
			`git remote add origin "$2"`,
			isWhole
				? `git fetch --quiet --prune --tags ${filter ? `--filter=${filter}` : ''} origin '+refs/heads/*:refs/remotes/origin/*'`
				: `git fetch --quiet --no-tags --prune --depth=${Number(depth)} ${filter ? `--filter=${filter}` : ''} origin "$3"`,
			// FETCH_HEAD starts with the first ref asked for: the commit is asked for alone.
			...(isWhole ? ['git fetch --quiet --no-tags origin "$3"'] : []),
			'git -c advice.detachedHead=false checkout --quiet --force FETCH_HEAD'
		].join('\n');
		const url = `${job.contexts.github.server_url}/${job.contexts.github.repository}`;
		return job.run(['bash', '-c', script, 'checkout', cwd, url, target]);
	},

	'actions/setup-node': async (job, input) => {
		const version = (
			input['node-version'] ??
			fs.readFileSync(path.join(job.workspace, input['node-version-file']), 'utf8')
		).trim();
		const name = `node-${version}`;
		onShelf(job.shelf, name, (folder) => fromImage(`node:${version}`, '/usr/local', folder));
		return useLanguage(job, name);
	},

	'actions/setup-python': async (job, { 'python-version': version }) => {
		const name = `python-${version}`;
		onShelf(job.shelf, name, (folder) => fromImage(`python:${version}-slim`, '/usr/local', folder));
		return useLanguage(job, name, {
			pythonLocation: path.posix.join(TOOLS, name),
			LD_LIBRARY_PATH: path.posix.join(TOOLS, name, 'lib')
		});
	},

	'actions/setup-go': async (job, { 'go-version': version }) => {
		const name = `go-${version}`;
		onShelf(job.shelf, name, (folder) => fromImage(`golang:${version}`, '/usr/local/go', folder));
		job.path.push(path.posix.join(job.home, 'go/bin'));
		return useLanguage(job, name);
	},

	'actions/setup-java': async (job, { 'java-version': version }) => {
		const name = `java-${version}`;
		onShelf(job.shelf, name, (folder) =>
			fromImage(`eclipse-temurin:${version}-jdk`, '/opt/java/openjdk', folder)
		);
		return useLanguage(job, name, { JAVA_HOME: path.posix.join(TOOLS, name) });
	},

	'actions/cache': async (_job, { key }, step) => {
		step.outputs['cache-primary-key'] = key;
		step.outputs['cache-hit'] = '';
		return 0;
	},
	'actions/cache/save': async () => 0,

	'actions/upload-artifact': async (job, input, step) => {
		const missing = input['if-no-files-found'] ?? 'warn';
		const files = selectedFiles(
			input.path,
			{
				cwd: job.workspace,
				home: job.home,
				withHidden: String(input['include-hidden-files']) === 'true'
			},
			(folder) => job.onHost(folder)
		);
		if (files.length === 0) {
			job.say(`No files were found with the provided path: ${input.path}`);
			// A step this host left out may be the one that makes them: the job is told as partial.
			return missing === 'error' && !job.isPartial ? 1 : 0;
		}
		const name = input.name ?? 'artifact';
		storeArtifact(job.store, name, files, {
			owner: job.owner,
			mayReplace: String(input.overwrite) === 'true'
		});
		step.outputs['artifact-id'] = encodeURIComponent(name);
		job.say(`Artifact ${name}: ${files.length} file(s)`);
		return 0;
	},

	'actions/download-artifact': async (job, input) => {
		const isMerged = String(input['merge-multiple']) === 'true' || Boolean(input.name);
		const to = path.posix.resolve(
			job.workspace,
			(input.path ?? '.').replace(/^~(?=\/|$)/, job.home)
		);
		for (const { name, folder } of storedArtifacts(job.store, input)) {
			job.say(`Download ${name}`);
			const target = isMerged ? to : path.posix.join(to, name);
			const status = await job.run([
				'sh',
				'-c',
				'mkdir -p "$2" && cp -R "$1/." "$2"',
				'download',
				folder,
				target
			]);
			if (status !== 0) return status;
		}
		return 0;
	}
};
ACTIONS['actions/cache/restore'] = ACTIONS['actions/cache'];

/**
 * What runs a published action here.
 * @param {string} uses Its reference, with its version.
 * @returns {(job: object, input: Record<string, any>, step: object) => Promise<number>}
 */
function actionFor(uses) {
	const run = ACTIONS[uses.split('@')[0]];
	if (!run) throw new Error(`ci:local does not know the action ${uses}.`);
	return run;
}

module.exports = { ACTIONS, SHELF, TOOLS, actionFor };
