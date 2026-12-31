// tools/test/test-site-verdict.cjs

/**
 * ==============================================================================
 * MODULE: Site Verdict Refusal Tests
 * DESCRIPTION:
 * The site Verdict turns a run green only when both proof bundles, the source
 * files and the checked-out commit stay what they were while it read them.
 *
 * ROOT CAUSE ENCODED:
 * The controls of the two bundles never changed anything during the receiving,
 * so every "changed during receiving" refusal could be deleted unnoticed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const { execFileSync, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const subject = require('../ci/verdicts/site-verdict.cjs');
const artifact = require('../ci/release/site-artifact.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { setup } = require('./fixtures/site-verdict-controls.cjs');
const { reader } = require('./fixtures/site-deploy-admission-controls.cjs');
const { isolatedGitEnv } = require('./lib/isolated-git-env.cjs');

const SCRIPT = path.join(__dirname, '..', 'ci', 'verdicts/site-verdict.cjs');
const CNAME_LIMIT = 4096;

function digest(bytes) {
	return crypto.createHash('sha256').update(bytes).digest('hex');
}

/** One planted pair of bundles, removed afterwards. */
async function planted(body, options) {
	const value = setup(artifact, options);
	try {
		return await body(value);
	} finally {
		fs.rmSync(value.root, { recursive: true, force: true });
	}
}

/** Receive the planted bundles; `during` acts on the nth Git read of the Verdict. */
function receive(value, { files, during = {} } = {}) {
	let reads = 0;
	const git = (args) => {
		reads += 1;
		return (during[reads] && during[reads]()) || value.git(args);
	};
	const { readApi } = reader(value.model);
	return subject.verifyBundles(files || value.files, value.env, { artifact, git, readApi });
}

async function refuses(label, reason, prepare, options) {
	await planted(async (value) => {
		const receiving = (prepare && prepare(value)) || {};
		await assert.rejects(() => receive(value, receiving), reason, label);
	}, options);
}

/** Rewrite one Build manifest and keep its browser proof bound to it. */
function rewriteManifest(value, change) {
	change(value.proofs.main.build);
	value.proofs.main.tested.build_receipt_sha256 = digest(
		artifact.canonical(value.proofs.main.build)
	);
	value.write();
}

async function inputs() {
	const closedObject = /expected closed object/;
	for (const [label, files] of [
		['no paths at all', null],
		['paths as a list', ['/a', '/b']]
	]) {
		await assert.rejects(() => subject.verifyBundles(files, {}), closedObject, label);
	}
	for (const [label, files] of [
		['a missing path', { bundleRoot: '/a' }],
		['a third path', { bundleRoot: '/a', sourceRoot: '/b', other: '/c' }]
	]) {
		await assert.rejects(() => subject.verifyBundles(files, {}), /closed site Verdict keys/, label);
	}
	for (const name of ['bundleRoot', 'sourceRoot']) {
		for (const foreign of ['relative/proofs', 7]) {
			await refuses(name + ' ' + foreign, /absolute source and proof paths/, (v) => ({
				files: { ...v.files, [name]: foreign }
			}));
		}
	}
	await refuses('a file in place of the proof root', /ordinary directory/, (v) => {
		const file = path.join(v.root, 'file');
		fs.writeFileSync(file, 'x');
		return { files: { ...v.files, bundleRoot: file } };
	});
}

/** Without a port, a folder that is no checkout is refused in Git's own words. */
async function unreadableCheckout() {
	await planted(async (v) => {
		const { readApi } = reader(v.model);
		await assert.rejects(
			() => subject.verifyBundles(v.files, v.env, { artifact, readApi }),
			/\nfatal: not a git repository/
		);
	});
}

async function content() {
	const cname = (v) => path.join(v.files.sourceRoot, repoPaths.rel('site.cname'));
	await refuses('an empty CNAME', /canonical CNAME bytes are required/, (v) =>
		fs.writeFileSync(cname(v), '')
	);
	// One byte is enough to be read; the manifest is what then refuses it.
	await refuses('a CNAME the manifests do not carry', /foreign CNAME/, (v) =>
		fs.writeFileSync(cname(v), 'x')
	);
	await refuses('an oversized CNAME', /exceeds/, (v) =>
		fs.writeFileSync(cname(v), 'x'.repeat(CNAME_LIMIT + 1))
	);
	await refuses('a CNAME grown past its limit while read', /exceeds/, (v) => ({
		during: { 2: () => fs.writeFileSync(cname(v), 'x'.repeat(CNAME_LIMIT + 1)) }
	}));
	const homepage = (bytes) => (v) =>
		rewriteManifest(v, (build) => {
			build.members.find((row) => row.path === 'index.html').bytes = bytes;
		});
	await refuses('an empty homepage', /no nonempty homepage/, homepage(0));
	await planted(async (v) => {
		homepage(1)(v);
		assert.equal((await receive(v)).scope, 'bound-site-proof-bundles');
	});
}

async function changesWhileReading() {
	const metadata = /source metadata changed during receiving/;
	await refuses('the lockfile changes', metadata, (v) => ({
		during: {
			2: () => fs.writeFileSync(path.join(v.files.sourceRoot, 'package-lock.json'), '{}\n')
		}
	}));
	await refuses('the CNAME changes', metadata, (v) => ({
		during: {
			2: () =>
				fs.writeFileSync(path.join(v.files.sourceRoot, repoPaths.rel('site.cname')), 'other\n')
		}
	}));
	await refuses('the checkout moves', /checked-out source changed during receiving/, () => ({
		during: { 3: () => 'd'.repeat(40) + '\n' }
	}));
}

/** Every identity field of a proof directory is compared again after reading. */
async function replacedDirectories() {
	const original = fs.lstatSync;
	for (const field of ['dev', 'ino', 'size', 'mtimeNs', 'ctimeNs']) {
		for (const [member, reason] of [
			['main', /proof bundle changed during receiving/],
			['', /proof root changed during receiving/]
		]) {
			await planted(async (value) => {
				const watched = path.join(value.files.bundleRoot, member);
				let seen = 0;
				fs.lstatSync = (file, options) => {
					const stat = original(file, options);
					if (file === watched && ++seen > 1) stat[field] += 1n;
					return stat;
				};
				try {
					await assert.rejects(() => receive(value), reason, field + ' of ' + watched);
				} finally {
					fs.lstatSync = original;
				}
			});
		}
	}
}

/** The command line, with the real Git and a `gh` answering from the modelled run. */
async function commandLine() {
	const repository = fs.mkdtempSync(path.join(fs.realpathSync(require('node:os').tmpdir()), 'sv-'));
	const git = (...args) =>
		execFileSync('git', ['-C', repository, ...args], { encoding: 'utf8', env: isolatedGitEnv() });
	git('init', '-q');
	const identity = ['-c', 'user.name=t', '-c', 'user.email=t@t.invalid'];
	git(...identity, '-c', 'commit.gpgsign=false', 'commit', '-q', '--allow-empty', '-m', 'planted');
	const source = git('rev-parse', 'HEAD').trim();
	try {
		await planted((value) => runCommand(value, repository, source), {
			event: 'pull_request',
			source
		});
	} finally {
		fs.rmSync(repository, { recursive: true, force: true });
	}
}

function runCommand(value, repository, source) {
	fs.renameSync(path.join(repository, '.git'), path.join(value.files.sourceRoot, '.git'));
	value.model.run.head_repository = { id: 12, full_name: 'fixture/contribution' };
	const model = path.join(value.root, 'model.json');
	const preload = path.join(value.root, 'gh.cjs');
	fs.writeFileSync(model, JSON.stringify(value.model));
	fs.writeFileSync(
		preload,
		`const child = require('node:child_process');
const run = child.execFileSync;
let api;
child.execFileSync = (command, args, options) => {
	if (command !== 'gh') return run(command, args, options);
	const fixture = ${JSON.stringify(require.resolve('./fixtures/site-deploy-admission-controls.cjs'))};
	api = api || require(fixture).reader(require(${JSON.stringify(model)}));
	return JSON.stringify(api.readApi(args[1]));
};
`
	);
	const cli = (...args) =>
		spawnSync(process.execPath, [SCRIPT, ...args], {
			cwd: value.files.sourceRoot,
			encoding: 'utf8',
			env: {
				...isolatedGitEnv(),
				...value.env,
				NODE_OPTIONS: `${process.env.NODE_OPTIONS || ''} --require ${JSON.stringify(preload)}`
			}
		});
	const done = cli('verify', path.relative(value.files.sourceRoot, value.files.bundleRoot));
	assert.equal(done.status, 0, done.stderr);
	const proof = { build_run_attempt: '1', testbuild_run_attempt: '2', manifest_files: 3 };
	assert.deepEqual(JSON.parse(done.stdout), {
		schema_version: 1,
		scope: 'bound-site-proof-bundles',
		source_sha: source,
		api_head_sha: value.model.run.head_sha,
		run_id: '123',
		run_attempt: '2',
		targets: { main: proof, dev: proof }
	});
	for (const args of [[], ['verify'], ['check', 'proofs'], ['verify', 'proofs', 'more']]) {
		const refused = cli(...args);
		assert.equal(refused.status, 1, args.join(' '));
		assert.equal(refused.stdout, '');
		assert.match(refused.stderr, /usage: site-verdict\.cjs verify <bundle-root>/);
	}
}

async function returned() {
	await planted(async (value) => {
		const printed = [];
		const log = console.log;
		console.log = (line) => printed.push(line);
		try {
			const result = await subject.main(
				['verify', value.files.bundleRoot],
				value.env,
				value.files.sourceRoot,
				{ artifact, git: value.git, readApi: reader(value.model).readApi }
			);
			assert.deepEqual(printed, [JSON.stringify(result)]);
			assert.equal(result.source_sha, value.source);
		} finally {
			console.log = log;
		}
	});
}

async function main() {
	await inputs();
	await unreadableCheckout();
	await content();
	await changesWhileReading();
	await replacedDirectories();
	await commandLine();
	await returned();
	console.log('Site Verdict refusals: passed.');
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
