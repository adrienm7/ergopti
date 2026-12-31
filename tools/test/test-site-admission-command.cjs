// tools/test/test-site-admission-command.cjs

/**
 * ==============================================================================
 * MODULE: Site Deployment Admission Command Tests
 * DESCRIPTION:
 * The deploy workflow hands the admission from one job to the next as a file and
 * three commands: admit, verify and current. These give them wrong arguments,
 * wrong files and a moved branch, and read what each writes.
 *
 * ROOT CAUSE ENCODED:
 * The admission file's own checks and the command lines had no test, so a
 * forged or stale receipt could have reached the write-enabled job unnoticed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const subject = require('../ci/release/site-deploy-admission.cjs');
const controls = require('./fixtures/site-deploy-admission-controls.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { isolatedGitEnv } = require('./lib/isolated-git-env.cjs');

const { fixture, reader, producerPlan } = controls;
const SCRIPT = path.join(__dirname, '..', 'ci', 'release/site-deploy-admission.cjs');
const OTHER = 'd'.repeat(40);
const RECEIPT_LIMIT = 65536;
const CNAME_LIMIT = 4096;
const EVENT_LIMIT = 2 * 1024 * 1024;

const ENV = Object.freeze({
	GITHUB_ACTIONS: 'true',
	GITHUB_REPOSITORY: subject.REPOSITORY,
	GITHUB_EVENT_NAME: 'workflow_dispatch'
});

const image = (value) => JSON.stringify(value, null, 2) + '\n';

async function admission() {
	const model = fixture();
	const { readApi } = reader(model);
	return subject.admitProducer(model.selection, readApi, undefined, producerPlan(model.selection));
}

/** Each field of a receipt is checked before the branch it names is read. */
async function receipts(admitted) {
	const unread = () => assert.fail('a refused receipt reads nothing');
	const reused = { ...admitted, producer_run_id: '124', producer_sha: OTHER };
	const reference = (sha) => () => ({
		ref: 'refs/heads/main',
		object: { type: 'commit', sha }
	});
	await subject.requireCurrentTarget(admitted, reference(admitted.producer_sha));
	await subject.requireCurrentTarget(reused, reference(OTHER));
	const schema = /unknown admission schema or repository/;
	const source = /invalid admitted source/;
	const lineage = /a reused site comes from another run and source/;
	for (const [wrong, reason] of [
		[{ extra: 1 }, /closed deployment admission keys/],
		[{ schema_version: 1 }, schema],
		[{ repository: 'a/b' }, schema],
		[{ source_sha: 'abc' }, source],
		[{ producer_sha: [admitted.producer_sha] }, source],
		[{ producer_sha: OTHER }, lineage],
		[{ producer_run_id: '124' }, lineage],
		[{ run_attempt: 2 }, /canonical strings/],
		[{ testbuild_artifact_id: admitted.build_artifact_id }, /artifact identities overlap/],
		[{ base_path: '/dev' }, /BASE_PATH/]
	]) {
		await assert.rejects(
			() => subject.requireCurrentTarget({ ...admitted, ...wrong }, unread),
			reason,
			JSON.stringify(wrong)
		);
	}
}

function receiptFiles(admitted, folder) {
	const file = path.join(folder, 'receipt.json');
	const read = (content) => {
		fs.writeFileSync(file, content);
		return subject.readAdmission(file);
	};
	assert.deepEqual(read(image(admitted)), admitted);
	assert.throws(() => read(JSON.stringify(admitted)), /canonical bytes/);
	assert.throws(() => read(Buffer.from([0xff, 0x0a])), /encoded data was not valid/);
	assert.throws(() => read(image({ ...admitted, schema_version: 3 })), /unknown admission schema/);
	const padded = (size) => image(admitted).padEnd(size, ' ');
	assert.throws(() => read(padded(RECEIPT_LIMIT)), /canonical bytes/);
	assert.throws(() => read(padded(RECEIPT_LIMIT + 1)), /exceeds/);
	const files = {
		siteDirectory: folder,
		buildReceiptFile: file,
		testbuildReceiptFile: file,
		sourceRoot: folder
	};
	assert.throws(
		() => subject.verifyDownloaded(admitted, { ...files, extra: 1 }),
		/closed deployment admission keys/
	);
	const git = () => OTHER + '\n';
	assert.throws(
		() => subject.verifyDownloaded(admitted, files, { git }),
		/checked-out source differs/
	);
	const planted = {
		fileHash: () => {
			throw new Error('planted reader');
		}
	};
	assert.throws(
		() =>
			subject.verifyDownloaded(admitted, files, {
				git: () => admitted.source_sha,
				artifact: planted
			}),
		/planted reader/
	);
}

/** Without a port, the checkout is read with Git and its own metadata files. */
function checkout(admitted, folder) {
	const root = path.join(folder, 'checkout');
	fs.mkdirSync(root);
	const git = (...args) =>
		execFileSync('git', ['-C', root, ...args], { encoding: 'utf8', env: isolatedGitEnv() });
	git('init', '-q');
	const identity = ['-c', 'user.name=t', '-c', 'user.email=t@t.invalid'];
	git(...identity, '-c', 'commit.gpgsign=false', 'commit', '-q', '--allow-empty', '-m', 'planted');
	const sha = git('rev-parse', 'HEAD').trim();
	fs.writeFileSync(path.join(root, 'package-lock.json'), '{}\n');
	const cname = path.join(root, repoPaths.rel('site.cname'));
	fs.mkdirSync(path.dirname(cname), { recursive: true });
	fs.writeFileSync(cname, 'x'.repeat(CNAME_LIMIT + 1));
	const verify = (source, sourceRoot = root) =>
		subject.verifyDownloaded(
			{ ...admitted, source_sha: source, producer_sha: source },
			{
				siteDirectory: root,
				buildReceiptFile: cname,
				testbuildReceiptFile: cname,
				sourceRoot
			}
		);
	// The refusal carries what Git said of a folder that is no checkout.
	const bare = path.join(folder, 'no-checkout');
	fs.mkdirSync(bare);
	assert.throws(() => verify(sha, bare), /\nfatal: not a git repository/);
	assert.throws(() => verify(admitted.source_sha), /checked-out source differs/);
	assert.throws(() => verify(sha), /exceeds/);
}

/** A verified download, its readers planted, says so; `current` says the branch. */
async function verified(admitted, folder) {
	const real = require('../ci/release/site-artifact.cjs');
	const receipt = path.join(folder, 'admitted.json');
	const artifact = {
		...real,
		fileHash: (file, options) =>
			file === receipt
				? real.fileHash(file, options)
				: { sha256: 'e'.repeat(64), content: Buffer.from('c') },
		readReceipt: () => ({}),
		readTestbuild: () => ({}),
		verify: () => ({}),
		verifyTestbuild: () => ({})
	};
	const readApi = () => ({
		ref: 'refs/heads/main',
		object: { type: 'commit', sha: admitted.producer_sha }
	});
	const said = [];
	const log = console.log;
	console.log = (line) => said.push(line);
	try {
		await subject.main(['verify', receipt, folder, 'a', 'b', folder], ENV, {
			artifact,
			readApi,
			git: () => admitted.source_sha
		});
	} finally {
		console.log = log;
	}
	assert.deepEqual(said, ['Received exact source/run output and browser proof: 123 / main']);
}

async function arguments_() {
	const usage = /^Site deployment admission refused: usage: admit <event-file>/;
	for (const argv of [
		[],
		['admit', 'a', 'b'],
		['admit', 'a', 'b', 'c', 'd'],
		['verify', 'a', 'b', 'c'],
		['current'],
		['current', 'a', 'b'],
		['other', 'a'],
		['other', 'a', 'b', 'c'],
		['other', 'a', 'b', 'c', 'd', 'e']
	]) {
		await assert.rejects(() => subject.main(argv, ENV), { message: usage }, argv.join(' '));
	}
	for (const env of [
		{ ...ENV, GITHUB_ACTIONS: undefined },
		{ ...ENV, GITHUB_REPOSITORY: 'a/b' }
	]) {
		await assert.rejects(
			() => subject.main(['current', 'a'], env),
			/actual repository workflow context/
		);
	}
}

/** The command lines, over a modelled API, in one process so their lines are read. */
async function commands(admitted, folder) {
	const at = (name) => path.join(folder, name);
	const model = fixture();
	const event = {
		repository: { full_name: subject.REPOSITORY },
		inputs: { run_id: '123' }
	};
	fs.writeFileSync(at('event.json'), JSON.stringify(event));
	fs.writeFileSync(at('plan.json'), JSON.stringify(producerPlan(model.selection)) + '\n');
	const output = at('output');
	const said = [];
	const log = console.log;
	console.log = (line) => said.push(line);
	const run = (argv, change = () => {}, env = {}) => {
		const changed = fixture();
		change(changed);
		const { readApi } = reader(changed);
		return subject.main(argv, { ...ENV, GITHUB_OUTPUT: output, ...env }, { readApi });
	};
	const admit = (name) => ['admit', at('event.json'), at('plan.json'), at(name)];
	try {
		await run(admit('admitted.json'));
		assert.equal(fs.readFileSync(at('admitted.json'), 'utf8'), image(admitted));
		const fields = Object.entries(admitted).map(([key, value]) => `${key}=${value}\n`);
		assert.equal(fs.readFileSync(output, 'utf8'), 'superseded=false\n' + fields.join(''));
		assert.equal(said.at(-1), 'Admitted exact source/run site artifacts: 123 / main');
		assert.match(said[0], /^Site publication gated by run 123/);
		// A receipt is never written over another one.
		await assert.rejects(() => run(admit('admitted.json')), { code: 'EEXIST' });

		fs.writeFileSync(output, '');
		said.length = 0;
		const moved = (changed) =>
			(changed.reference = {
				ref: 'refs/heads/main',
				object: { type: 'commit', sha: OTHER }
			});
		await run(admit('superseded.json'), moved);
		assert.equal(fs.readFileSync(output, 'utf8'), 'superseded=true\n');
		assert.equal(fs.existsSync(at('superseded.json')), false);
		assert.deepEqual(said.length, 1);
		assert.match(said[0], /^::notice::.*A newer push deploys instead; nothing to publish\.$/);
		await assert.rejects(() => run(admit('x.json'), (m) => (m.run.id = 124)), /foreign run/);
		await assert.rejects(
			() => run(admit('x.json'), undefined, { GITHUB_OUTPUT: '' }),
			/actual output path is required/
		);
		const event = fs.readFileSync(at('event.json'), 'utf8');
		fs.writeFileSync(at('event.json'), Buffer.from([0xff]));
		await assert.rejects(() => run(admit('x.json')), /encoded data was not valid/);
		// A one-letter output path is a path.
		fs.writeFileSync(at('event.json'), event);
		const cwd = process.cwd();
		process.chdir(folder);
		try {
			await run(admit('short.json'), undefined, { GITHUB_OUTPUT: 'o' });
		} finally {
			process.chdir(cwd);
		}
		assert.match(fs.readFileSync(at('o'), 'utf8'), /^superseded=false\n/);
		fs.writeFileSync(at('event.json'), event.padEnd(EVENT_LIMIT + 1, ' '));
		await assert.rejects(() => run(admit('x.json')), /exceeds/);

		said.length = 0;
		await run(['current', at('admitted.json')]);
		assert.deepEqual(said, ['Target branch still names admitted source: 123 / main']);
		await assert.rejects(
			() => run(['current', at('admitted.json')], moved),
			/no longer names the admitted source/
		);
		// Verify reads the download before the branch: a wrong checkout refuses.
		await assert.rejects(
			() => run(['verify', at('admitted.json'), folder, at('a'), at('b'), folder], moved),
			/Command failed: git rev-parse|checked-out source differs/
		);
	} finally {
		console.log = log;
	}
}

/** The script itself, with a `gh` that answers from the modelled run. */
function commandLine(folder) {
	const preload = path.join(folder, 'gh.cjs');
	const reference = {
		ref: 'refs/heads/main',
		object: { type: 'commit', sha: fixture().run.head_sha }
	};
	fs.writeFileSync(
		preload,
		`const child = require('node:child_process');
const run = child.execFileSync;
child.execFileSync = (command, args, options) => {
	if (command !== 'gh') return run(command, args, options);
	const wanted = '/repos/' + ${JSON.stringify(subject.REPOSITORY)} + '/git/ref/heads/main';
	if (args[1] !== wanted) throw new Error('unexpected read: ' + args[1]);
	return JSON.stringify(${JSON.stringify(reference)});
};
`
	);
	const cli = (...argv) =>
		spawnSync(process.execPath, [SCRIPT, ...argv], {
			encoding: 'utf8',
			env: {
				...process.env,
				...ENV,
				NODE_OPTIONS: `${process.env.NODE_OPTIONS || ''} --require ${JSON.stringify(preload)}`
			}
		});
	const current = cli('current', path.join(folder, 'admitted.json'));
	assert.deepEqual(
		[current.status, current.stdout, current.stderr],
		[0, 'Target branch still names admitted source: 123 / main\n', '']
	);
	const misused = cli('current');
	assert.equal(misused.status, 1);
	assert.match(misused.stderr, /^Site deployment admission refused: usage:/);
}

async function main() {
	const admitted = await admission();
	const folder = fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()), 'admission-'));
	try {
		await receipts(admitted);
		receiptFiles(admitted, folder);
		await arguments_();
		await commands(admitted, folder);
		checkout(admitted, folder);
		await verified(admitted, folder);
		commandLine(folder);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
	console.log('Site deployment admission commands: passed.');
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
