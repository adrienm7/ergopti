// tools/ci/release/managed-ollama-reuse.cjs
'use strict';

/**
 * ============================================================================
 * MODULE: Qualified Managed Ollama Inputs Of The Application Build
 * DESCRIPTION:
 * Gives Build the managed Ollama archives it packages. The "Managed Ollama
 * (<architecture>)" cells of the run qualify them. Outside a stable release the Apple
 * silicon one may instead be an archive an earlier run qualified for the very
 * same sources: GitHub had no Apple silicon Mac for half the jobs of 2026-12-22
 * and 23, and the application, which builds on Intel, waited for one.
 *
 * An unpublished run whose qualifying cell failed or found no Mac packages the
 * archive its build cell made: nothing but that application says whether it starts.
 *
 * Commands (both read the GitHub Actions environment):
 *   await-qualified  require the inputs of this run, or install the kept Apple
 *                    silicon ones, and output the artifact pattern to download
 *   qualified-name   output the name under which the qualified Apple silicon
 *                    inputs of these sources are kept for later runs
 * ============================================================================
 */

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');
const {
	EVERY_ARCHITECTURE,
	LABELS,
	awaitArtifact,
	contractOf,
	fetchArtifact,
	fingerprint,
	listAll,
	members,
	qualifiedArtifactName,
	qualifierCell,
	regular,
	select,
	selectQualified,
	sha256,
	verify
} = require('./managed-ollama-handoff.cjs');

const { REPO_ROOT: ROOT } = repoPaths;
// The one architecture whose Macs GitHub runs out of, and the branch whose runs
// may lend its qualified inputs to the next ones.
const REUSED_ARCHITECTURE = 'arm64';
const DEV_BRANCH = 'dev';
// What the native build reads beside the contract and the sources it names.
const BUILD_INPUTS = Object.freeze([
	repoPaths.rel('github') + '/actions/build-managed-ollama/action.yml',
	repoPaths.rel('ai', 'data/ollama_release.json')
]);
// The archive and its provenance: what a qualifying cell hands to Build.
const PACKAGED_MEMBERS = 2;
// How long Build waits for the cells of its own run.
const WAIT_MINUTES = 40;

/**
 * The name under which qualified inputs wait for a later run: a digest of
 * everything the native build reads from this checkout, so another source never
 * finds them. The commit that built them stays in their provenance.
 */
function reusableArtifactName(architecture, root = ROOT) {
	assert.equal(architecture, REUSED_ARCHITECTURE, 'Only Apple silicon inputs are kept');
	const { contract, digest } = contractOf(root);
	const sources = {
		contract: digest,
		...fingerprint(root, { source_fingerprint_paths: BUILD_INPUTS }),
		...fingerprint(root, contract)
	};
	return ['managed-ollama-qualified', architecture, sha256(JSON.stringify(sources))].join('-');
}

/**
 * The newest kept inputs of these sources that this repository itself built on a
 * branch this run may trust. A fork's pull request uploads into the same listing,
 * under the branch name it likes, so its repository decides first.
 * @param {object[]} artifacts Every artifact of the reusable name.
 * @param {{repositoryId: number, branch: string}} trusted This repository and branch.
 * @returns {{id: number, commit: string}|null}
 */
function selectReusable(artifacts, trusted) {
	const [newest] = artifacts
		.filter(
			({ expired, workflow_run: run }) =>
				expired === false &&
				run?.repository_id === trusted.repositoryId &&
				run.head_repository_id === trusted.repositoryId &&
				[DEV_BRANCH, trusted.branch].includes(run.head_branch)
		)
		.sort((one, other) => Date.parse(other.created_at) - Date.parse(one.created_at));
	if (!newest) return null;
	assert.match(newest.workflow_run.head_sha, /^[a-f0-9]{40}$/, 'Invalid commit of kept inputs');
	return { id: newest.id, commit: newest.workflow_run.head_sha };
}

/**
 * Admits kept inputs: exactly the archive and its provenance, for these sources
 * and the commit GitHub says the run tested. The catalogue owner checks the rest
 * of the provenance, as for inputs of this run.
 * @returns {Map<string, Buffer>} The two members.
 */
function verifyReusable(directory, commit, root = ROOT) {
	const { contract, digest } = contractOf(root);
	const [asset, provenanceName] = members(contract, REUSED_ARCHITECTURE);
	assert.deepEqual(
		fs.readdirSync(directory).sort(),
		[asset, provenanceName].sort(),
		'Kept inputs must be the archive and its provenance'
	);
	const files = new Map(
		[asset, provenanceName].map((name) => [name, regular(path.join(directory, name))])
	);
	const provenance = JSON.parse(files.get(provenanceName).toString('utf8'));
	for (const [field, value] of Object.entries({
		repository_commit: commit,
		runtime_contract_sha256: digest,
		architecture: REUSED_ARCHITECTURE,
		sha256: sha256(files.get(asset)),
		bytes: files.get(asset).length
	}))
		assert.equal(provenance[field], value, 'Kept provenance ' + field + ' does not bind them');
	assert.deepEqual(
		provenance.repository_source_sha256,
		fingerprint(root, contract),
		'The kept inputs were built from other bridge sources'
	);
	return files;
}

/**
 * Whether this run may package inputs an earlier one qualified: never a stable
 * release, nor what could become one (main), nor a pull request, whose code is not
 * ours yet (maintainer, 2026-12-23). A dev prerelease may (2026-12-24).
 */
function mayReuse(environment = process.env) {
	const release = environment.ERGOPTI_DEV_RELEASE_RELEASE;
	assert.ok(['true', 'false'].includes(release), 'Unknown release profile');
	return (
		(release === 'false' || environment.ERGOPTI_DEV_RELEASE_PRERELEASE === 'true') &&
		environment.GITHUB_EVENT_NAME !== 'pull_request' &&
		environment.GITHUB_REF_NAME !== 'main'
	);
}

/**
 * Installs the Apple silicon inputs an earlier run qualified for these sources,
 * when there are some, and tells the packaging which commit built them.
 * @returns {Promise<boolean>} Whether they were installed.
 */
async function reuseQualified() {
	const repository = '/repos/' + process.env.GITHUB_REPOSITORY;
	const name = reusableArtifactName(REUSED_ARCHITECTURE);
	const found = selectReusable(
		await listAll(repository + '/actions/artifacts?name=' + name, 'artifacts'),
		{
			repositoryId: Number(process.env.GITHUB_REPOSITORY_ID),
			branch: process.env.GITHUB_REF_NAME
		}
	);
	if (!found) {
		console.log('No earlier run kept ' + name + ': this run qualifies its own');
		return false;
	}
	const directory = path.join(process.env.RUNNER_TEMP, name);
	fetchArtifact(found.id, directory);
	const files = verifyReusable(directory, found.commit);
	const inputs = path.join(process.env.RUNNER_TEMP, 'managed-ollama-package', 'inputs');
	fs.mkdirSync(inputs, { recursive: true });
	for (const [member, bytes] of files)
		fs.writeFileSync(path.join(inputs, member), bytes, { flag: 'wx' });
	fs.appendFileSync(
		process.env.GITHUB_ENV,
		'ERGOPTI_OLLAMA_REUSED_ARM64_COMMIT=' + found.commit + '\n'
	);
	console.log(
		'::notice::The Apple silicon Ollama of this build was qualified on ' +
			found.commit +
			', for the same sources; this run did not wait for its own'
	);
	return true;
}

/**
 * Chooses what Build packages: the qualified inputs, and for an unpublished run the
 * sealed build of each architecture whose qualifying cell ended without success.
 * @param {object[]} jobs Jobs of the run.
 * @param {object[]} artifacts Its artifacts.
 * @param {{sha: string, runId: string, attempt: number}} context The build job's run.
 * @param {string[]} architectures Those this run must provide.
 * @param {boolean} isPublishable Whether the run may publish what it builds.
 * @returns {{state: 'wait'}|{state: 'ready', names: string[], unqualified: object[]}}
 */
function selectPackaged(jobs, artifacts, context, architectures, isPublishable) {
	const isRed = (architecture) => {
		const cell = qualifierCell(jobs, architecture);
		return !isPublishable && cell?.status === 'completed' && cell.conclusion !== 'success';
	};
	const unqualified = architectures.filter(isRed).map((architecture) => ({
		architecture,
		...select(jobs, artifacts, { ...context, architecture })
	}));
	const others = architectures.filter((architecture) => !isRed(architecture));
	const qualified =
		others.length === 0
			? { state: 'ready', names: [] }
			: selectQualified(jobs, artifacts, context, others);
	if (qualified.state !== 'ready' || unqualified.some(({ state }) => state !== 'ready'))
		return { state: 'wait' };
	return { state: 'ready', names: qualified.names, unqualified };
}

/** Installs the sealed build of an architecture nothing qualified. */
function installUnqualified({ architecture, id, attempt }, run) {
	const directory = path.join(
		process.env.RUNNER_TEMP,
		'managed-ollama-unqualified-' + architecture
	);
	fetchArtifact(id, directory);
	const { files } = verify(directory, { ...run, architecture }, ROOT, attempt);
	const inputs = path.join(process.env.RUNNER_TEMP, 'managed-ollama-package', 'inputs');
	fs.mkdirSync(inputs, { recursive: true });
	for (const member of members(contractOf(ROOT).contract, architecture).slice(0, PACKAGED_MEMBERS))
		fs.writeFileSync(path.join(inputs, member), files.get(member), { flag: 'wx' });
	console.log(
		'::warning::The ' +
			architecture +
			' Ollama of this build was not qualified: its cell failed or found no Mac. This run publishes nothing.'
	);
}

/** Finds every input Build packages and names those it must download. */
async function awaitQualified() {
	const run = {
		sha: process.env.GITHUB_SHA,
		runId: process.env.GITHUB_RUN_ID,
		attempt: Number(process.env.GITHUB_RUN_ATTEMPT)
	};
	const reused = mayReuse() && (await reuseQualified());
	const own = Object.keys(LABELS).filter(
		(architecture) => !reused || architecture !== REUSED_ARCHITECTURE
	);
	const isPublishable = process.env.ERGOPTI_DEV_RELEASE_RELEASE === 'true';
	const { names, unqualified } = await awaitArtifact(
		run,
		WAIT_MINUTES,
		(jobs, artifacts, context) => selectPackaged(jobs, artifacts, context, own, isPublishable),
		'qualified inputs'
	);
	for (const build of unqualified) installUnqualified(build, run);
	// Without a name the next step has nothing to download, and skips.
	if (names.length === 0) return;
	console.log('Qualified managed Ollama inputs ready: ' + names.join(', '));
	// Only what this run must provide: its own Apple silicon inputs, finished
	// meanwhile, would replace the reused archive under another commit's name.
	const pattern = names.length > 1 ? qualifiedArtifactName(run, EVERY_ARCHITECTURE) : names[0];
	fs.appendFileSync(process.env.GITHUB_OUTPUT, 'pattern=' + pattern + '\n');
}

async function main(args) {
	assert.equal(args.length, 1);
	if (args[0] === 'await-qualified') return awaitQualified();
	assert.equal(args[0], 'qualified-name', 'Unknown command');
	fs.appendFileSync(
		process.env.GITHUB_OUTPUT,
		'name=' + reusableArtifactName(REUSED_ARCHITECTURE) + '\n'
	);
}

module.exports = {
	mayReuse,
	reusableArtifactName,
	selectPackaged,
	selectReusable,
	verifyReusable
};
if (require.main === module)
	main(process.argv.slice(2)).catch((error) => {
		console.error('[FAIL] qualified managed Ollama inputs: ' + error.message);
		process.exitCode = 1;
	});
