// tools/test/lib/prerelease-file-checks.cjs

/**
 * ==============================================================================
 * MODULE: Language Files Of A Prerelease
 * DESCRIPTION:
 * What test-language-files.cjs asks of the files that each prerelease publishes for
 * its own phone applications: a list signed for that tag alone, made, signed, read
 * by both phones, then published, or no prerelease at all.
 *
 * ROOT CAUSE ENCODED:
 * The files of the languages were published by stable releases only: the phone
 * applications of a prerelease had no words, and nobody could try their downloads.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const YAML = require('yaml');
const Build = require('../../build/build-language-files.cjs');
const Signature = require('../../build/update-asset-signature.cjs');
const Catalog = require('../../lib/language-file-catalog.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');

const TAG = 'v2.0.0-dev.3';
const FAST = 'v2.0.0-dev.3.fast.12';
const NOW = '2027-01-02T03:04:05Z';
const policy = Catalog.loadPolicy();
const BUILDER = repoPaths.abs('tools.build', 'build-language-files.cjs');

/** An application of a release holds to the list of that release, and to no other. */
function checkPolicy() {
	for (const tag of [undefined, '', 'v2.0.0']) {
		assert.equal(Catalog.policyFor(policy, tag), policy, `${tag}: the published list`);
		assert.equal(Catalog.sequenceOf(tag), 0);
	}
	for (const [tag, number] of [
		[TAG, 3],
		[FAST, 12]
	]) {
		const own = Catalog.policyFor(policy, tag);
		assert.equal(
			Catalog.addressOf(own),
			repoPaths.manifest.release_download
				.replace('{tag}', tag)
				.replace('{asset}', policy.catalog.file)
		);
		assert.equal(Catalog.sequenceOf(tag), number);
		assert.equal(`${own.release}${number}`, tag, 'its files are in its own release');
		assert.notEqual(own.catalog.record_header, policy.catalog.record_header);
	}
	const headers = [undefined, TAG, FAST, 'v2.0.0-dev.4'].map(
		(tag) => Catalog.policyFor(policy, tag).catalog.record_header
	);
	assert.equal(new Set(headers).size, headers.length, 'each has a signature of its own');
	for (const wrong of ['dev', 'v2.0.0-dev.0', 'v2.0.0-dev.03', 'v2.0.0-dev.4-hotfix', '../v2.0.0'])
		assert.throws(() => Catalog.policyFor(policy, wrong), /is the tag of no release/, wrong);
	assert.deepEqual(Catalog.buildPolicy({}), policy);
	assert.equal(Catalog.buildPolicy({ PHONE_FILES_RELEASE: TAG }).release, 'v2.0.0-dev.');
}

/** The list of a prerelease is refused by every other application, and its complete ones carry it from the run. */
async function checkFiles() {
	const keys = Signature.generateKeyPair();
	const key = keys.publicKeySpkiBase64;
	const own = Catalog.policyFor(policy, TAG);
	const made = Object.entries(policy.kinds).map(([kind, { format, by_language: each, parts }]) => ({
		...{ kind, format, language: each ? 'fr' : Catalog.ALL },
		content: Catalog.join(parts)
	}));
	const { catalog, files } = Build.next(own, null, ['v2.0.0-dev.2'], made, NOW);
	assert.equal(catalog.sequence, 3);
	assert.ok(catalog.files.every(({ release }) => release === TAG));
	const sealed = Catalog.seal(own, catalog, keys.privateKeyPem);
	const verdict = (tag) => Catalog.open(Catalog.policyFor(policy, tag), sealed, key, 0).verdict;
	assert.equal(verdict(TAG), 'newer');
	for (const other of [undefined, 'v2.0.0-dev.4', FAST])
		assert.equal(verdict(other), 'unsigned', `an application of ${other ?? 'a stable release'}`);

	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'prerelease-files-'));
	try {
		for (const [name, bytes] of files) fs.writeFileSync(path.join(folder, name), bytes);
		fs.writeFileSync(path.join(folder, policy.catalog.file), sealed);
		assert.equal(Build.check(own, key, folder).release, TAG);
		assert.throws(() => Build.check(policy, key, folder), /refused: unsigned/);
		const carried = await Build.carried(own, key, [], Build.readFrom(folder));
		assert.deepEqual([...carried.keys()], [policy.catalog.file, ...files.keys()]);

		const run = (args, env) =>
			spawnSync(process.execPath, [BUILDER, ...args], {
				encoding: 'utf8',
				env: { ...process.env, PHONE_FILES_RELEASE: TAG, UPDATE_SIGNING_KEY: '', ...env }
			});
		const refused = (args, why, env = {}) => {
			const { status, stderr } = run(args, env);
			assert.equal(status, 1, String(why));
			assert.match(stderr, why);
		};
		const next = path.join(folder, 'next');
		refused(['make', next, 'none', NOW, 'v2.0.0-dev.2'], /follows no other/);
		refused(['make', next, path.join(folder, policy.catalog.file), NOW], /follows no other/);
		refused(['sign', folder], /UPDATE_SIGNING_KEY is not set/);
		// Signed by another key than that of the applications: nothing is written, nor published unsigned.
		fs.writeFileSync(path.join(folder, 'catalog.json'), JSON.stringify(catalog));
		fs.rmSync(path.join(folder, policy.catalog.file));
		refused(['sign', folder], /the catalog is refused: unsigned/, {
			UPDATE_SIGNING_KEY: keys.privateKeyPem
		});
		assert.ok(!fs.existsSync(path.join(folder, policy.catalog.file)));

		assert.equal(run(['licenses', folder]).status, 0);
		for (const name of Object.keys(Build.LICENSES))
			assert.ok(fs.statSync(path.join(folder, Build.licenseName(name))).size > 0, name);
		const notice = fs.readFileSync(path.join(folder, Build.licenseName('NOTICE.txt')), 'utf8');
		assert.ok(notice.includes('en_agid_licence.txt'), 'the notice names the one beside it');
	} finally {
		fs.rmSync(folder, { recursive: true });
	}
}

/** The key reaches the two steps that need it, and what they do is in this order. */
function checkMaking(read) {
	const { runs } = YAML.parse(read('github', 'actions/build-phone-files/action.yml'));
	const secret = '${{ inputs.update_signing_key }}';
	assert.deepEqual(
		runs.steps
			.filter(({ env }) => Object.values(env ?? {}).includes(secret))
			.map(({ name }) => name),
		['Require the signing key of the files', 'Sign their list']
	);
	const said = runs.steps.map(({ run = '', uses = '' }) => run + uses).join('\n');
	const order = [
		'exit 1',
		'cjs make ',
		'cjs licenses ',
		'cjs sign ',
		'cjs check ',
		'upload-artifact'
	];
	const places = order.map((what) => said.indexOf(what));
	assert.ok(
		places.every((at, i) => at > (places[i - 1] ?? -1)),
		`order of the steps: ${places}`
	);
	const { with: kept } = runs.steps.at(-1);
	assert.doesNotMatch(
		kept.path,
		/catalog\.json/,
		'the list without its signature stays in the run'
	);
	assert.equal(kept.name, 'assets-phone-files');
}

/** No step that makes, signs or reads the files may fail in silence, and Publish waits for both jobs. */
function checkWorkflows() {
	const read = (...parts) => fs.readFileSync(repoPaths.abs(...parts), 'utf8');
	checkMaking(read);
	const action = (name) => `./${repoPaths.rel('github', `actions/${name}`)}`;
	for (const [file, plan, publisher, packages, when] of [
		[
			...['ci-release.yml', 'publication-plan', 'release', ['android-apk', 'ios-packages']],
			"needs.publication-plan.outputs.prerelease == 'true'"
		],
		['prerelease-fast.yml', 'plan', 'publish', ['android', 'ios'], undefined]
	]) {
		const { jobs } = YAML.parse(read('github.workflows', file));
		const tag = `needs.${plan}.outputs.tag`;
		for (const [job, name, more] of [
			[
				...['phone-files', 'build-phone-files'],
				{ update_signing_key: '${{ secrets.UPDATE_SIGNING_KEY }}' }
			],
			['phone-files-read', 'read-phone-files', { phone: '${{ matrix.phone }}' }]
		]) {
			const step = jobs[job].steps.find(({ uses }) => uses === action(name));
			assert.deepEqual(step.with, { tag: `\${{ ${tag} }}`, ...more }, `${file}: ${job}`);
			assert.equal(step.if, when, `${file}: ${job}`);
			for (const one of [jobs[job], ...jobs[job].steps])
				assert.equal(one['continue-on-error'], undefined, `${file}: ${job} never fails in silence`);
			assert.ok(jobs[publisher].needs.includes(job), `${file}: ${publisher} waits for ${job}`);
		}
		assert.deepEqual(jobs['phone-files-read'].needs, [plan, 'phone-files']);
		assert.deepEqual(jobs['phone-files-read'].strategy.matrix.phone, ['android', 'ios']);
		for (const id of packages) {
			const step = jobs[id].steps.find(({ with: given }) => given && 'required' in given);
			assert.equal(step.with.tag, `\${{ ${tag} }}`, `${file}: ${id} is told its release`);
			assert.equal(
				step.with.prerelease,
				when ? '${{ needs.publication-plan.outputs.prerelease }}' : 'true',
				`${file}: ${id}`
			);
		}
	}
	const { jobs } = YAML.parse(read('github.workflows', 'prerelease-fast.yml'));
	for (const job of ['phone-files', 'phone-files-read'])
		assert.ok(jobs.publish.if.includes(`needs.${job}.result == 'success'`), job);
	const publication = read('github', 'actions/publish-release/action.yml');
	assert.match(
		publication,
		/PHONE_FILES_RELEASE="\$TAG" node tools\/build\/build-language-files\.cjs check release-assets/,
		'the files are read once more among the assets, just before they are published'
	);
	// The suites run on the published rules: only what is signed is made for a prerelease.
	for (const name of ['build-android', 'build-ios']) {
		const { runs } = YAML.parse(read('github', `actions/${name}/action.yml`));
		const told = runs.steps.filter(({ env }) => env?.PHONE_FILES_RELEASE);
		assert.ok(told.length >= 2, name);
		assert.ok(
			told.every(({ run }) => !run.includes('test:')),
			name
		);
		const complete = told.filter(({ env }) => env.PHONE_FILES_FOLDER);
		assert.equal(complete.length, 1, `${name}: the complete application alone carries them`);
		assert.notEqual(complete[0].env.PHONE_DATA, 'light');
	}
}

module.exports = { checkFiles, checkPolicy, checkWorkflows };
