// tools/test/test-ci-ollama-handoff-command.cjs

/**
 * ==============================================================================
 * MODULE: Managed Ollama Handoff Command Tests
 * DESCRIPTION:
 * Runs the seal and receive commands of the handoff, with GitHub, curl and
 * unzip replaced, and holds the refusals a receiver relies on that no other
 * check reaches.
 *
 * ROOT CAUSE ENCODED:
 * The choices had tests; the download, the commands and several refusals had
 * none, so a handoff could be admitted or lost with every check green.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const Handoff = require('../ci/release/managed-ollama-handoff.cjs');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const { API_PAGE_SIZE } = require('../ci/runner/github-api-page.cjs');
const { assertSilentImport } = require('./lib/silent-import.cjs');
const { CONTRACT, sha256, producerTree } = require('./fixtures/ollama-producer-tree.cjs');

const SCRIPT = require.resolve('../ci/release/managed-ollama-handoff.cjs');
const SHA = 'c'.repeat(40);
const CONTEXT = { sha: SHA, runId: '42', attempt: 2, architecture: 'amd64' };
const work = fs.mkdtempSync(path.join(os.tmpdir(), 'handoff-command-'));
const scratch = () => fs.mkdtempSync(path.join(work, 'case-'));
const NAME = Handoff.artifactName(CONTEXT);

/** A sealed handoff of the planted producer, and where its members were. */
function sealed(context = CONTEXT) {
	const root = scratch();
	const environment = producerTree(root, context);
	const sources = Handoff.producerSources(CONTRACT, context.architecture, environment);
	const directory = path.join(root, 'handoff');
	Handoff.seal(directory, context, sources, REPO_ROOT);
	return { root, environment, sources, directory };
}

function aForeignContextIsRefused() {
	const { directory } = sealed();
	for (const [more, message] of [
		[{ sha: 'dev' }, /Invalid handoff source/],
		[{ sha: `${SHA}c` }, /Invalid handoff source/],
		[{ runId: '0' }, /Invalid handoff run/],
		[{ runId: 'x1' }, /Invalid handoff run/],
		[{ attempt: 0 }, /Invalid handoff attempt/],
		[{ attempt: 1.5 }, /Invalid handoff attempt/],
		[{ architecture: 'riscv' }, /Unknown handoff architecture/]
	]) {
		const context = { ...CONTEXT, ...more };
		assert.throws(() => Handoff.verify(directory, context), message, JSON.stringify(more));
		assert.throws(() => Handoff.select([], [], context), message);
		assert.throws(() => Handoff.seal(path.join(work, 'never'), context, {}), message);
	}
	assert.throws(
		() => Handoff.selectQualified([], [], { ...CONTEXT, sha: 'dev' }),
		/Invalid handoff source/
	);
	for (const named of [Handoff.producerJobSuffix, Handoff.qualifierJobSuffix])
		assert.throws(() => named('riscv'), /Unknown handoff architecture/);
	assert.throws(() => Handoff.qualifiedArtifactName(CONTEXT, 'riscv'), /Unknown handoff/);
	assert.throws(() => Handoff.members(CONTRACT, 'riscv'), /Unknown handoff architecture/);
	for (const filename of [undefined, 'a.zip', 'a b.tgz', 'x/a.tgz', 'a.tgz/x'])
		assert.throws(
			() => Handoff.members({ assets: { 'macos-amd64': { filename } } }, 'amd64'),
			/Unknown asset name/,
			String(filename)
		);
	assert.throws(() => Handoff.members({ assets: {} }, 'amd64'), /Unknown asset name/);
}

function theNamesTellTheArchitectures() {
	assert.deepEqual(Handoff.LABELS, { arm64: 'Apple silicon', amd64: 'Intel' });
	assert.equal(Handoff.EVERY_ARCHITECTURE, '*');
	assert.equal(Handoff.qualifiedArtifactName(CONTEXT, '*'), `managed-ollama-inputs-*-${SHA}-42`);
	assert.equal(Handoff.qualifierJobSuffix('amd64'), 'E2E tests (Managed Ollama (macOS 15, Intel))');
}

/** Changes a sealed handoff and says what must refuse it. */
function refuses(mutate, message, context = CONTEXT) {
	const { directory } = sealed();
	const read = (name) => JSON.parse(fs.readFileSync(path.join(directory, name), 'utf8'));
	const write = (name, value) =>
		fs.writeFileSync(path.join(directory, name), JSON.stringify(value));
	/** Rewrites one member and reseals it, so only its binding can refuse. */
	const edit = (name, change) => {
		const value = read(name);
		change(value);
		write(name, value);
		const bytes = fs.readFileSync(path.join(directory, name));
		const manifest = read(Handoff.MANIFEST);
		manifest.members[name] = { sha256: sha256(bytes), bytes: bytes.length };
		write(Handoff.MANIFEST, manifest);
	};
	const manifest = (change) => {
		const value = read(Handoff.MANIFEST);
		change(value);
		write(Handoff.MANIFEST, value);
	};
	mutate({ directory, edit, manifest });
	assert.throws(() => Handoff.verify(directory, context, REPO_ROOT), message, String(mutate));
}

function everyBindingIsChecked() {
	const [, provenance, , , receipt, catalogue] = Handoff.members(CONTRACT, 'amd64');
	refuses(({ manifest }) => manifest((m) => (m.schema = 2)), /Expected values|schema/);
	for (const attempt of [0, 3, 1.5])
		refuses(
			({ manifest }) => manifest((m) => (m.run_attempt = attempt)),
			/future or invalid attempt/
		);
	refuses(({ manifest }) => manifest((m) => (m.architecture = 'arm64')), /targets another host/);
	refuses(({ manifest }) => manifest((m) => (m.members.extra = {})), /Expected values|extra/);
	refuses(
		({ edit }) => edit(receipt, (r) => (r.repository_source_sha256 = {})),
		/Native Go tests ran other sources/
	);
	refuses(
		({ edit }) => edit(catalogue, (c) => (c.runtime_contract_sha256 = 'x')),
		/names another contract/
	);
	refuses(
		({ edit }) => edit(catalogue, (c) => (c.repository_source_sha256 = {})),
		/names other sources/
	);
	for (const [field, message] of [
		['filename', /Expected values/],
		['bytes', /Expected values/],
		['provenance_sha256', /Expected values/]
	])
		refuses(
			({ edit }) => edit(catalogue, (c) => (Object.values(c.assets)[0][field] = 'x')),
			message
		);
	assert.ok(provenance);
	refuses(({ directory }) => {
		const [asset] = Handoff.members(CONTRACT, 'amd64');
		fs.rmSync(path.join(directory, asset));
		fs.mkdirSync(path.join(directory, asset));
	}, /Foreign handoff member/);
}

function sealingRefusesWhatItCannotOwn() {
	const { directory, sources } = sealed();
	assert.throws(
		() => Handoff.seal(directory, CONTEXT, sources),
		/The handoff directory is already owned/
	);
	const { [Object.keys(sources)[0]]: _, ...rest } = sources;
	assert.throws(
		() => Handoff.seal(path.join(scratch(), 'h'), CONTEXT, rest),
		/No producer output for /
	);
	const link = path.join(scratch(), 'link');
	fs.symlinkSync(sources[Object.keys(sources)[0]], link);
	assert.throws(() => Handoff.regular(link), /Not a regular handoff file/);
	assert.throws(() => Handoff.regular(work), /Not a regular handoff file/);
	const root = scratch();
	const environment = producerTree(root, CONTEXT);
	const nested = path.join(root, 'nested');
	const out = path.join(nested, 'h');
	const manifest = Handoff.seal(
		out,
		CONTEXT,
		Handoff.producerSources(CONTRACT, 'amd64', environment)
	);
	assert.deepEqual(
		fs.readFileSync(path.join(out, Handoff.MANIFEST), 'utf8'),
		`${JSON.stringify(manifest, null, 2)}\n`
	);
	assert.throws(
		() =>
			Handoff.producerSources(CONTRACT, 'amd64', {
				...environment,
				ERGOPTI_OLLAMA_ASSET: path.join(root, 'other.tgz')
			}),
		/Unexpected asset path/
	);
	assert.throws(
		() => Handoff.install(new Map([['foreign', Buffer.from('')]]), CONTRACT, 'amd64', environment),
		/No destination for foreign/
	);
}

const producer = (more = {}) => ({
	name: `macOS / ${Handoff.producerJobSuffix('amd64')}`,
	status: 'completed',
	conclusion: 'success',
	run_attempt: 2,
	...more
});
const artifact = (attempt, more = {}) => ({
	id: 100 + attempt,
	name: Handoff.artifactName({ ...CONTEXT, attempt }),
	expired: false,
	...more
});

function theProducerAndItsCarriedHandoff() {
	const select = (artifacts, context = CONTEXT) => Handoff.select([producer()], artifacts, context);
	const context = { ...CONTEXT, attempt: 3 };
	const carried = (artifacts) => Handoff.select([producer({ run_attempt: 3 })], artifacts, context);
	assert.equal(select([artifact(1)]).attempt, 1);
	assert.equal(carried([artifact(1), artifact(2), artifact(4)]).attempt, 2);
	assert.equal(carried([artifact(2), artifact(1)]).attempt, 2);
	assert.throws(() => carried([artifact(4)]), /uploaded no handoff/);
	assert.throws(
		() => carried([artifact(2), artifact(2)]),
		/Duplicate managed Ollama build artifacts/
	);
	assert.throws(() => carried([artifact(2, { expired: true })]), /artifact expired/);
	assert.throws(() => carried([artifact(1, { name: `${artifact(1).name}x` })]), /Invalid .* name/);
	assert.equal(carried([artifact(1), { name: 'another', id: 1 }]).attempt, 1);
	for (const run_attempt of [0, 3])
		assert.throws(
			() => Handoff.select([producer({ run_attempt })], [], CONTEXT),
			/Invalid managed Ollama build attempt/
		);
	const cell = { name: Handoff.qualifierJobSuffix('arm64'), status: 'completed' };
	for (const run_attempt of [0, 3])
		assert.throws(
			() => Handoff.selectQualified([{ ...cell, run_attempt }], [], CONTEXT, ['arm64']),
			/Invalid managed Ollama qualifying attempt/
		);
}

/** The first attempt is one, and only the whole visible name is a cell. */
function theFirstAttemptAndTheWholeName() {
	const first = { ...CONTEXT, attempt: 1 };
	const { directory } = sealed(first);
	assert.equal(Handoff.verify(directory, first, REPO_ROOT).manifest.run_attempt, 1);
	const joined = producer({ name: `old${Handoff.producerJobSuffix('amd64')}` });
	assert.deepEqual(Handoff.select([joined], [], CONTEXT), { state: 'wait' });
	const cell = { name: `old${Handoff.qualifierJobSuffix('arm64')}`, status: 'completed' };
	assert.equal(Handoff.qualifierCell([cell], 'arm64'), undefined);
}

/** A listing is read page by page, and again when it moved under the reader. */
async function aListingIsReadWhole() {
	const routes = [];
	const pages = (rows) => async (route) => {
		routes.push(route);
		const page = Number(route.match(/&?page=(\d+)$/)[1]);
		return { jobs: rows.slice((page - 1) * 30, page * 30) };
	};
	const rows = Array.from({ length: 31 }, (_, id) => ({ id }));
	assert.equal((await Handoff.listAll('/r', 'jobs', pages(rows))).length, 31);
	assert.deepEqual(routes, ['/r?per_page=30&page=1', '/r?per_page=30&page=2']);
	routes.length = 0;
	await Handoff.listAll('/r?filter=latest', 'jobs', pages([]));
	assert.deepEqual(routes, ['/r?filter=latest&per_page=30&page=1']);
	routes.length = 0;
	await assert.rejects(
		Handoff.listAll('/r', 'jobs', pages([{ id: 1 }, { id: 1 }])),
		/The jobs listing kept shifting while it was read/
	);
	assert.equal(routes.length, 5);
}

/** The preload that stands for GitHub, curl, unzip and the clock. */
function world(source, listings, log, more) {
	return `const fs = require('node:fs');
const path = require('node:path');
const note = (line) => fs.appendFileSync(${JSON.stringify(log)}, JSON.stringify(line) + '\\n');
const listings = ${JSON.stringify(listings)};
global.fetch = async (url) => {
	const key = url.includes('/jobs') ? 'jobs' : 'artifacts';
	const answer = listings.length > 1 ? listings.shift() : listings[0];
	note(['fetch', url]);
	return { ok: true, json: async () => ({ [key]: answer[key] ?? [] }) };
};
require('node:child_process').spawnSync = (command, args, options) => {
	note(['spawn', command, args, options]);
	if (${JSON.stringify(more.failing ?? '')} === command) return { status: 22 };
	if (command === 'curl') fs.writeFileSync(args[args.indexOf('--output') + 1], 'zip');
	if (command === 'unzip') fs.cpSync(${JSON.stringify(source)}, args[3], { recursive: true });
	return { status: 0 };
};
const realTimeout = global.setTimeout;
global.setTimeout = (resolve, ms) => { note(['pause', ms]); return realTimeout(resolve, 0); };
let now = 0;
Date.now = () => (now += ${more.step ?? 0});
`;
}

/** Runs one command of the handoff over a planted world. */
function command(args, { listings = [{}], source = '', env = {}, ...more } = {}) {
	const root = scratch();
	const log = path.join(root, 'log');
	const stub = path.join(root, 'stub.cjs');
	const output = path.join(root, 'output');
	fs.writeFileSync(log, '');
	fs.writeFileSync(output, '');
	fs.writeFileSync(stub, world(source, listings, log, more));
	const done = spawnSync(process.execPath, ['--require', stub, SCRIPT, ...args], {
		encoding: 'utf8',
		env: {
			...process.env,
			GITHUB_SHA: SHA,
			GITHUB_RUN_ID: '42',
			GITHUB_RUN_ATTEMPT: '2',
			ERGOPTI_OLLAMA_EXPECTED_ARCHITECTURE: 'amd64',
			GITHUB_REPOSITORY: 'o/r',
			GITHUB_API_URL: 'https://api.invalid',
			GITHUB_TOKEN: 'planted',
			GITHUB_OUTPUT: output,
			...env
		}
	});
	const calls = fs.readFileSync(log, 'utf8').split('\n').filter(Boolean).map(JSON.parse);
	return { ...done, calls, output: fs.readFileSync(output, 'utf8') };
}

function theProducerSeals() {
	const root = scratch();
	const environment = producerTree(root, CONTEXT);
	const directory = path.join(root, 'handoff');
	const done = command(['seal', directory], { env: environment });
	assert.equal(done.status, 0, done.stderr);
	const manifest = JSON.parse(fs.readFileSync(path.join(directory, Handoff.MANIFEST), 'utf8'));
	assert.equal(
		done.stdout,
		`Sealed managed Ollama handoff ${NAME}\n${JSON.stringify(manifest.members)}\n`
	);
	assert.equal(done.output, `name=${NAME}\n`);
}

function theReceiverDownloadsAndInstalls() {
	const producerRun = sealed();
	const root = scratch();
	const environment = producerTree(root, CONTEXT);
	for (const file of Object.values(Handoff.producerSources(CONTRACT, 'amd64', environment)))
		fs.rmSync(file);
	const directory = path.join(root, 'download', 'handoff');
	const ready = { jobs: [producer()], artifacts: [artifact(2, { id: 9 })] };
	const done = command(['receive', directory], {
		listings: [{}, {}, ready, ready],
		source: producerRun.directory,
		env: environment
	});
	assert.equal(done.status, 0, done.stderr);
	assert.equal(
		done.stdout,
		`Received managed Ollama handoff ${NAME}\n` +
			`Admitted the clean managed Ollama build of ${SHA} (build attempt 2)\n`
	);
	const fetched = done.calls.filter(([kind]) => kind === 'fetch').map(([, url]) => url);
	const run = 'https://api.invalid/repos/o/r/actions/runs/42';
	assert.deepEqual(fetched.slice(0, 2), [
		`${run}/jobs?filter=latest&per_page=30&page=1`,
		`${run}/artifacts?per_page=30&page=1`
	]);
	assert.deepEqual(
		done.calls.filter(([kind]) => kind === 'pause'),
		[['pause', 15000]]
	);
	const [curl, unzip] = done.calls.filter(([kind]) => kind === 'spawn');
	const archive = `${directory}.zip`;
	assert.deepEqual(curl.slice(1), [
		'curl',
		[
			...['--fail', '--location', '--silent', '--show-error', '--retry', '3'],
			...['--proto', '=https', '--header', 'Authorization: Bearer planted'],
			...['--output', archive, 'https://api.invalid/repos/o/r/actions/artifacts/9/zip']
		],
		{ stdio: 'inherit' }
	]);
	assert.deepEqual(unzip.slice(1), [
		'unzip',
		['-q', archive, '-d', directory],
		{ stdio: 'inherit' }
	]);
	assert.ok(!fs.existsSync(archive), 'the archive is removed once unpacked');
	for (const file of Object.values(Handoff.producerSources(CONTRACT, 'amd64', environment)))
		assert.ok(fs.existsSync(file), file);
}

function theReceiverRefuses() {
	const failed = (done, message) => {
		assert.equal(done.status, 1, done.stdout);
		assert.match(done.stderr, message);
	};
	const ready = { jobs: [producer()], artifacts: [artifact(2)] };
	const directory = path.join(scratch(), 'h');
	// The paths of the toolchain step, which a receiver needs before anything else.
	const env = producerTree(scratch(), CONTEXT);
	failed(
		command(['receive', directory], { listings: [ready], failing: 'curl', env }),
		/^\[FAIL\] managed Ollama handoff: curl failed with 22\n$/
	);
	failed(
		command(['receive', directory], { listings: [ready], env }),
		/The handoff download directory is already owned/
	);
	const late = command(['receive', path.join(scratch(), 'h')], { step: 46 * 60000, env });
	failed(late, /The managed Ollama build handoff never arrived/);
	// A cell whose toolchain step never ran asks GitHub what stopped it, and downloads nothing.
	const cell = { name: Handoff.qualifierJobSuffix('amd64'), id: 1 };
	const stopped = { ...cell, steps: [{ name: 'Keep the evidence', conclusion: 'failure' }] };
	for (const [jobs, cause] of [
		[[stopped], /ERGOPTI_OLLAMA_ASSET not set: .*first step that failed is « Keep the evidence »/],
		[[cell], /ERGOPTI_OLLAMA_ASSET not set: .*GitHub lists no failed step before this one\./],
		[[], /ERGOPTI_OLLAMA_ASSET not set: .*GitHub lists no failed step before this one\./]
	]) {
		const unset = { ...env, ERGOPTI_OLLAMA_ASSET: '' };
		const done = command(['receive', path.join(scratch(), 'h')], {
			listings: [{ jobs }],
			env: unset
		});
		failed(done, cause);
		assert.deepEqual(
			done.calls.map(([kind, url]) => [kind, url.split('?')[0]]),
			[['fetch', 'https://api.invalid/repos/o/r/actions/runs/42/jobs']]
		);
	}
	assert.deepEqual(
		late.calls.filter(([kind]) => kind === 'pause'),
		[]
	);
	// Forty-five minutes of waiting are allowed, and no more.
	const waited = command(['receive', path.join(scratch(), 'h')], { step: 15 * 60000, env });
	const past = command(['receive', path.join(scratch(), 'h')], { step: 15 * 60000 + 1, env });
	assert.equal(past.calls.filter(([kind]) => kind === 'pause').length, 2);
	assert.equal(waited.calls.filter(([kind]) => kind === 'pause').length, 3);
	const root = scratch();
	const environment = producerTree(root, CONTEXT);
	const extra = command(['seal', path.join(root, 'handoff'), 'more'], { env: environment });
	failed(extra, /^\[FAIL\] managed Ollama handoff: /);
	assert.ok(!fs.existsSync(path.join(root, 'handoff')), 'nothing is sealed');
	failed(command(['seal']), /^\[FAIL\] managed Ollama handoff: /);
	// The command line itself is refused, on a cell that holds every path.
	failed(command(['receive', 'a', 'b'], { env }), /3 !== 2/);
	failed(command(['other', 'a'], { env }), /'other' !== 'receive'/);
	assertSilentImport(SCRIPT);
}

/** A cell whose toolchain step never ran is named before any handoff is looked for. */
function aCellWithoutItsToolchainIsNamed() {
	const directory = path.join(scratch(), 'h');
	const env = { ...producerTree(scratch(), CONTEXT), ERGOPTI_OLLAMA_ASSET: '' };
	const jobs = [producer()];
	const done = command(['receive', directory], {
		listings: [{ jobs, artifacts: [artifact(2)] }],
		env
	});
	assert.equal(done.status, 1, done.stdout);
	assert.match(done.stderr, /ERGOPTI_OLLAMA_ASSET not set: the toolchain step of this cell/);
	// It asks for the cells of its own run, and downloads nothing.
	const listing = `/repos/o/r/actions/runs/42/jobs?filter=latest&per_page=${API_PAGE_SIZE}&page=1`;
	assert.deepEqual(done.calls, [['fetch', 'https://api.invalid' + listing]]);
	// The step that failed in the cell of its own processor is the one named.
	const qualifier = { status: 'completed', conclusion: 'failure', run_attempt: 2 };
	const cell = (architecture, name) => ({
		...qualifier,
		id: architecture,
		name: `x / ${Handoff.qualifierJobSuffix(architecture)}`,
		steps: [{ name, conclusion: 'failure' }]
	});
	const named = command(['receive', directory], {
		listings: [{ jobs: [cell('arm64', 'the other'), cell('amd64', 'the upload')] }],
		env
	});
	assert.match(named.stderr, /The first step that failed is « the upload »/);
}

process.exitCode = 1;
(async () => {
	aForeignContextIsRefused();
	theNamesTellTheArchitectures();
	everyBindingIsChecked();
	sealingRefusesWhatItCannotOwn();
	theProducerAndItsCarriedHandoff();
	theFirstAttemptAndTheWholeName();
	await aListingIsReadWhole();
	theProducerSeals();
	theReceiverDownloadsAndInstalls();
	theReceiverRefuses();
	aCellWithoutItsToolchainIsNamed();
	console.log('PASS managed Ollama handoff: its commands, its download and its refusals');
	process.exitCode = 0;
})()
	.catch((error) => console.error(error))
	.finally(() => fs.rmSync(work, { recursive: true, force: true }));
