// tools/test/test-managed-ollama-reuse.cjs

/**
 * ============================================================================
 * MODULE: Reused Managed Ollama Inputs Tests
 * DESCRIPTION:
 * Outside a release, Build may package the Apple silicon archive an earlier run
 * qualified for the very same sources. These checks refuse every other one: a
 * release, main or a pull request that would reuse, an archive a fork uploaded,
 * other bytes, another commit than the named one, and other sources.
 * ============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const YAML = require('yaml');
const repoPaths = require('../lib/repo-paths.cjs');
const Handoff = require('../ci/release/managed-ollama-handoff.cjs');
const Reuse = require('../ci/release/managed-ollama-reuse.cjs');

const ROOT = repoPaths.REPO_ROOT;
const sha256 = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');
const CONTRACT_BYTES = fs.readFileSync(repoPaths.abs('ai', 'data/managed_ollama_runtime.json'));
const CONTRACT = JSON.parse(CONTRACT_BYTES.toString('utf8'));
const SOURCES = Object.fromEntries(
	CONTRACT.source_fingerprint_paths.map((file) => [
		file,
		sha256(fs.readFileSync(path.join(ROOT, repoPaths.expandData(file))))
	])
);
const SHA = 'c'.repeat(40);
const RUN = { sha: SHA, runId: '42', attempt: 2 };
const e2e = YAML.parse(
	fs.readFileSync(path.join(ROOT, repoPaths.rel('github.workflows'), 'ci-macos.yml'), 'utf8')
).jobs['e2e-hs'];

/** Runs a check over its own empty directory. */
function withScratch(callback) {
	const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-ollama-reuse-'));
	try {
		return callback(scratch);
	} finally {
		fs.rmSync(scratch, { recursive: true, force: true });
	}
}

const env = (release, event, ref) => ({
	ERGOPTI_DEV_RELEASE_RELEASE: release,
	GITHUB_EVENT_NAME: event,
	GITHUB_REF_NAME: ref
});
assert.equal(Reuse.mayReuse(env('false', 'push', 'dev')), true);
const prerelease = { ERGOPTI_DEV_RELEASE_PRERELEASE: 'true' };
const stable = { ERGOPTI_DEV_RELEASE_PRERELEASE: 'false' };
assert.equal(Reuse.mayReuse({ ...env('true', 'push', 'dev'), ...prerelease }), true);
assert.equal(
	Reuse.mayReuse({ ...env('true', 'push', 'dev'), ...stable }),
	false,
	'a stable release qualifies its own'
);
assert.equal(Reuse.mayReuse(env('false', 'push', 'main')), false);
assert.equal(Reuse.mayReuse(env('false', 'pull_request', '12/merge')), false);
assert.throws(() => Reuse.mayReuse(env(undefined, 'push', 'dev')), /release profile/);

const own = { repositoryId: 7, branch: 'topic' };
const kept = (id, day, run = {}, expired = false) => ({
	id,
	expired,
	created_at: `2026-12-${day}T00:00:00Z`,
	workflow_run: {
		repository_id: 7,
		head_repository_id: 7,
		head_branch: 'dev',
		head_sha: SHA,
		...run
	}
});
assert.equal(Reuse.selectReusable([], own), null);
assert.deepEqual(Reuse.selectReusable([kept(1, 20), kept(2, 22), kept(3, 21)], own), {
	id: 2,
	commit: SHA
});
// A fork names its branch « dev » as it likes, and uploads into this listing.
for (const foreign of [
	kept(9, 23, { head_repository_id: 8 }),
	kept(9, 23, { repository_id: 8 }),
	kept(9, 23, { head_branch: 'other' }),
	kept(9, 23, {}, true),
	{ ...kept(9, 23), workflow_run: null }
])
	assert.equal(Reuse.selectReusable([kept(1, 20), foreign], own).id, 1);
assert.equal(Reuse.selectReusable([kept(4, 20, { head_branch: 'topic' })], own).id, 4);

const names = [CONTRACT.assets['macos-arm64'].filename];
names.push(names[0] + '.provenance.json');
const ARCHIVE = Buffer.from('clean native asset arm64');
/** Admits one pair of kept files, changed first. */
const reuse = (change = () => {}, commit = SHA) =>
	withScratch((directory) => {
		fs.writeFileSync(path.join(directory, names[0]), ARCHIVE);
		const provenance = {
			repository_commit: SHA,
			runtime_contract_sha256: sha256(CONTRACT_BYTES),
			repository_source_sha256: SOURCES,
			architecture: 'arm64',
			sha256: sha256(ARCHIVE),
			bytes: ARCHIVE.length
		};
		fs.writeFileSync(path.join(directory, names[1]), JSON.stringify(provenance));
		change(directory);
		return [...Reuse.verifyReusable(directory, commit, ROOT).keys()];
	});
assert.deepEqual(reuse(), names);
assert.throws(() => reuse(undefined, 'f'.repeat(40)), /repository_commit does not bind/);
assert.throws(
	() => reuse((directory) => fs.appendFileSync(path.join(directory, names[0]), 'x')),
	/sha256 does not bind/
);
assert.throws(
	() => reuse((directory) => fs.writeFileSync(path.join(directory, 'foreign'), 'x')),
	/must be the archive and its provenance/
);
assert.throws(
	() =>
		reuse((directory) => {
			const file = path.join(directory, names[1]);
			const provenance = JSON.parse(fs.readFileSync(file, 'utf8'));
			provenance.repository_source_sha256 = { other: 'sources' };
			fs.writeFileSync(file, JSON.stringify(provenance));
		}),
	/other bridge sources/
);

// Another source is another name, so its archive is never even found.
const name = Reuse.reusableArtifactName('arm64');
assert.match(name, /^managed-ollama-qualified-arm64-[a-f0-9]{64}$/);
assert.throws(() => Reuse.reusableArtifactName('amd64'), /Only Apple silicon/);
withScratch((scratch) => {
	const inputs = [
		repoPaths.rel('ai', 'data/managed_ollama_runtime.json'),
		repoPaths.rel('ai', 'data/ollama_release.json'),
		`${repoPaths.rel('github')}/actions/build-managed-ollama/action.yml`,
		...repoPaths.expandData(CONTRACT.source_fingerprint_paths)
	];
	for (const file of inputs) {
		fs.mkdirSync(path.dirname(path.join(scratch, file)), { recursive: true });
		fs.copyFileSync(path.join(ROOT, file), path.join(scratch, file));
	}
	assert.equal(Reuse.reusableArtifactName('arm64', scratch), name);
	for (const file of inputs) {
		const bytes = fs.readFileSync(path.join(scratch, file));
		fs.appendFileSync(path.join(scratch, file), '\n');
		assert.notEqual(Reuse.reusableArtifactName('arm64', scratch), name, file);
		fs.writeFileSync(path.join(scratch, file), bytes);
	}
});

// Only a wholly green cell keeps its inputs, after every other check of it.
const upload = e2e.steps.find(
	(step) => step.name === 'Upload qualified native inputs for the application catalogue'
);
const keep = e2e.steps.findIndex(
	(step) => step.name === 'Keep the qualified Apple silicon inputs for later runs'
);
assert.ok(keep > 0 && /&& success\(\)\)/.test(e2e.steps[keep].if));
assert.match(e2e.steps[keep].if, /github\.event_name != 'pull_request'/);
// Only what a manual run alone observes may follow.
const later = e2e.steps
	.slice(keep + 1)
	.filter((step) => /'managed-ollama-native'/.test(step.if ?? ''));
assert.ok(later.every((step) => /workflow_dispatch/.test(step.if)));
assert.equal(e2e.steps[keep].with.path, upload.with.path);
// An amd64 cell alone is awaited once the Apple silicon inputs are reused.
const done = [
	{ name: Handoff.qualifierJobSuffix('amd64'), status: 'completed', conclusion: 'success' }
].map((job) => ({ ...job, run_attempt: 1 }));
const uploaded = [{ id: 1, name: Handoff.qualifiedArtifactName(RUN, 'amd64'), expired: false }];
assert.equal(Handoff.selectQualified(done, uploaded, RUN).state, 'wait');
assert.deepEqual(Handoff.selectQualified(done, uploaded, RUN, ['amd64']), {
	state: 'ready',
	names: [uploaded[0].name]
});

// An unpublished run packages the sealed build of a cell that failed or found no Mac.
{
	const cell = (suffix, conclusion) => ({
		name: suffix,
		status: conclusion === null ? 'in_progress' : 'completed',
		conclusion,
		run_attempt: 1
	});
	const sealed = (architecture, id) => ({
		id,
		name: Handoff.artifactName({ ...RUN, attempt: 1, architecture }),
		expired: false
	});
	const jobs = (intel, apple) => [
		cell(Handoff.producerJobSuffix('amd64'), 'success'),
		cell(Handoff.producerJobSuffix('arm64'), 'success'),
		cell(Handoff.qualifierJobSuffix('amd64'), intel),
		cell(Handoff.qualifierJobSuffix('arm64'), apple)
	];
	const files = [...uploaded, sealed('amd64', 2), sealed('arm64', 3)];
	const both = ['arm64', 'amd64'];
	const chosen = Reuse.selectPackaged(jobs('success', 'cancelled'), files, RUN, both, false);
	assert.deepEqual(chosen.names, [uploaded[0].name], 'the qualified one is still the one packaged');
	assert.deepEqual(
		chosen.unqualified.map(({ architecture, id }) => [architecture, id]),
		[['arm64', 3]]
	);
	const none = Reuse.selectPackaged(jobs('failure', 'failure'), files, RUN, both, false);
	assert.deepEqual([none.state, none.names, none.unqualified.length], ['ready', [], 2]);
	assert.equal(
		Reuse.selectPackaged(jobs(null, 'failure'), files, RUN, both, false).state,
		'wait',
		'a cell still running may qualify its archive'
	);
	assert.throws(
		() => Reuse.selectPackaged(jobs('success', 'failure'), files, RUN, both, true),
		/concluded failure/,
		'a release packages qualified archives alone'
	);
}

console.log('PASS: an earlier run lends its Apple silicon Ollama for the same sources only.');
