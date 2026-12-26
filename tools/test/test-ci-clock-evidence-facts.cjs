// tools/test/test-ci-clock-evidence-facts.cjs

/**
 * ==============================================================================
 * MODULE: CI Clock Evidence Observation Test
 * DESCRIPTION:
 * Judges planted command, owner, private cache, Python loader and official run
 * observations, one spoiled fact at a time, with the reason of each refusal.
 *
 * ROOT CAUSE ENCODED:
 * Owner signals, the private cache and most single facts were never spoiled, so
 * the receiver could stop looking at them without turning anything red.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const evidence = require('../ci/verdicts/native_http_clock_evidence.cjs');
const {
	commandFact,
	loaderFact,
	refuses,
	scratch,
	sha
} = require('./fixtures/planted-clock-evidence.cjs');

if (process.platform === 'win32') {
	console.log('SKIP ci-clock-evidence-facts: the receiver reads POSIX file modes.');
	process.exit(0);
}

const root = scratch('clock-facts-');
/** The fact as the receiver reads it: parsed from bytes, integer tokens kept. */
const parsed = (value) =>
	evidence.uniqueJSON(Buffer.from(typeof value === 'string' ? value : JSON.stringify(value)));
const command = (change) => () => {
	const fact = commandFact();
	change(fact);
	return evidence.commandFact(parsed(fact));
};

function commands() {
	const fact = parsed(commandFact());
	assert.equal(evidence.commandFact(fact), fact);
	const reordered = { status: 0, phase: 'complete' };
	assert.doesNotThrow(command((f) => (f.command = reordered)));
	for (const signals of [[15], [9], [15, 9]])
		assert.doesNotThrow(
			command((f) => (f.owner.signals = signals)),
			String(signals)
		);
	assert.doesNotThrow(command((f) => Object.assign(f.owner, { worker_pid: 1, group_id: 1 })));
	const shape = 'Command observation shape refused';
	refuses(() => evidence.commandFact(null), shape);
	refuses(
		command((f) => (f.extra = 1)),
		shape
	);
	refuses(
		command((f) => (f.command.status = 1)),
		'Original command failed'
	);
	const retired = 'Command retirement/capture facts refused';
	for (const [field, value] of Object.entries({
		version: 2,
		exit_status: 1,
		original_failed: true,
		literal_true_settlement: false,
		stdin_closed: false,
		stderr_closed: false,
		stdout_closed: false,
		command_group_debt: true,
		command_file_debt: true
	}))
		refuses(
			command((f) => (f[field] = value)),
			retired,
			field
		);
}

function owners() {
	refuses(
		command((f) => (f.owner.extra = 1)),
		'Original owner receipt shape refused'
	);
	refuses(
		command((f) => (f.owner = null)),
		'Original owner receipt shape refused'
	);
	const owner = 'Original owner receipt refused';
	for (const [label, change] of Object.entries({
		'process zero': (o) => Object.assign(o, { worker_pid: 0, group_id: 0 }),
		'another group': (o) => (o.group_id = 322),
		'still open': (o) => (o.closed = false),
		'lost reservation': (o) => (o.reservation_lost = true),
		'escaped sessions': (o) => (o.escaped_sessions_managed = true),
		'signals not a list': (o) => (o.signals = 'none'),
		'three signals': (o) => (o.signals = [15, 9, 9]),
		'another signal': (o) => (o.signals = [2])
	}))
		refuses(
			command((f) => change(f.owner)),
			owner,
			label
		);
	const fraction = JSON.stringify(commandFact()).replace('"signals":[]', '"signals":[15.0]');
	refuses(() => evidence.commandFact(parsed(fraction)), owner);
	const live = 'Original owner group remains live';
	refuses(
		command((f) => (f.owner.live_group_members = [321])),
		live
	);
	refuses(
		command((f) => (f.owner.live_group_members = {})),
		live
	);
}

/** A directory the receiver admits, unless the caller spoils it. */
function cache(name, mode = 0o700) {
	const directory = path.join(root, name);
	fs.mkdirSync(directory);
	fs.chmodSync(directory, mode);
	return directory;
}

/** Admits a cache while its Nth lstat answers with other fields. */
function admitWith(directory, nth, change) {
	const original = fs.lstatSync;
	let seen = 0;
	fs.lstatSync = (target, options) => {
		const stat = original(target, options);
		if (target !== directory || ++seen !== nth) return stat;
		return Object.assign(Object.create(Object.getPrototypeOf(stat)), stat, change(stat));
	};
	try {
		return evidence.privateCache(directory);
	} finally {
		fs.lstatSync = original;
	}
}

function privateCaches() {
	const good = cache('good');
	const stat = fs.lstatSync(good);
	assert.deepEqual(evidence.privateCache(good), {
		device: stat.dev,
		inode: stat.ino,
		empty: true
	});
	const refused = 'Private cache admission refused';
	refuses(() => evidence.privateCache(cache('open', 0o755)), refused);
	const filled = cache('filled');
	fs.writeFileSync(path.join(filled, 'module.pyc'), '');
	refuses(() => evidence.privateCache(filled), refused);
	fs.symlinkSync('good', path.join(root, 'linked'));
	refuses(
		() => evidence.privateCache(path.join(root, 'linked')),
		'Private cache directory alias refused'
	);
	const gone = () => ({ isDirectory: () => false });
	refuses(() => admitWith(good, 1, gone), refused, 'first look');
	refuses(() => admitWith(good, 2, gone), refused, 'second look');
	for (const field of ['dev', 'ino'])
		refuses(() => admitWith(good, 2, (s) => ({ [field]: s[field] + 1 })), refused, field);
	for (const field of ['dev', 'ino']) {
		const huge = () => ({ [field]: 2 ** 53 });
		const original = fs.lstatSync;
		fs.lstatSync = (target, options) => {
			const now = original(target, options);
			return target === good
				? Object.assign(Object.create(Object.getPrototypeOf(now)), now, huge())
				: now;
		};
		try {
			refuses(() => evidence.privateCache(good), 'Private cache identity range refused', field);
		} finally {
			fs.lstatSync = original;
		}
	}
}

function loaders() {
	const admitted = { device: 7, inode: 29, empty: true };
	const fact = parsed(loaderFact());
	assert.equal(evidence.pythonLoader(fact, admitted), fact);
	const changed = 'Python private loader context changed';
	refuses(() => evidence.pythonLoader(fact, undefined), changed);
	refuses(() => evidence.pythonLoader(fact, { ...admitted, empty: false }), changed);
	for (const [field, value] of Object.entries({
		version: 2,
		isolated: 0,
		ignore_environment: 0,
		no_user_site: 0,
		dont_write_bytecode: false,
		safe_path: false,
		cache_empty: false,
		cache_device: 8,
		cache_inode: 30
	}))
		refuses(
			() => evidence.pythonLoader(parsed({ ...loaderFact(), [field]: value }), admitted),
			changed,
			field
		);
	refuses(
		() => evidence.pythonLoader(parsed({ ...loaderFact(), extra: 1 }), admitted),
		'Python loader observation refused'
	);
	const fraction = JSON.stringify(loaderFact()).replace('"isolated":1', '"isolated":1.0');
	refuses(
		() => evidence.pythonLoader(parsed(fraction), admitted),
		'Python loader integer-token refused'
	);
}

const LOT = 'Managed Ollama (macOS 15, Apple silicon)';
const WRITER = 'Record actual stage role outcome — ' + LOT;
const ARCHIVE = Buffer.from('artifact bytes');

/** One consistent set of the metadata a parent run hands over. */
function official() {
	const candidate = 'a'.repeat(40);
	return {
		verdict: {
			source_consistent: true,
			scope: 'native-http-clock-consistency',
			kernel_executable_identity: 'unknown',
			source: { candidate, run_id: '123', run_attempt: '2', architecture: 'arm64' }
		},
		run: {
			id: 123,
			run_attempt: 2,
			head_sha: candidate,
			event: 'workflow_dispatch',
			path: repoPaths.rel('github.workflows', 'ci.yml'),
			head_branch: 'codex/ci-validation',
			repository: { full_name: 'adrienm7/ergopti' },
			status: 'completed'
		},
		artifact: {
			name: 'native-http-clock-arm64-123-2',
			expired: false,
			digest: 'sha256:' + sha(ARCHIVE),
			workflow_run: { id: 123, head_sha: candidate }
		},
		job: {
			run_id: 123,
			run_attempt: 2,
			head_sha: candidate,
			status: 'completed',
			name: `macOS / E2E tests (${LOT})`,
			conclusion: 'success',
			steps: [null, { name: 5 }, { name: WRITER, status: 'completed', conclusion: 'success' }]
		},
		receiving: { job_api_path: '/repos/adrienm7/ergopti/actions/runs/123/attempts/2/jobs' }
	};
}

function judged(change) {
	const facts = official();
	change(facts);
	return evidence.officialConsistency(
		facts.verdict,
		facts.run,
		facts.artifact,
		facts.job,
		ARCHIVE,
		facts.receiving
	);
}

/** The stage writer step and the attempt-scoped path of the job listing. */
function officialJob() {
	const intel = 'Managed Ollama (macOS 15, Intel)';
	assert.doesNotThrow(() =>
		judged((f) => {
			f.verdict.source.architecture = 'amd64';
			f.artifact.name = 'native-http-clock-amd64-123-2';
			f.job.name = `macOS / E2E tests (${intel})`;
			f.job.steps.at(-1).name = 'Record actual stage role outcome — ' + intel;
		})
	);
	const writer = 'Official stage writer consistency refused';
	for (const [label, change] of Object.entries({
		'no step list': (job) => delete job.steps,
		'two writers': (job) => job.steps.push(job.steps.at(-1)),
		'another lot': (job) => (job.steps.at(-1).name += ' copy'),
		'still running': (job) => (job.steps.at(-1).status = 'in_progress'),
		'failed writer': (job) => (job.steps.at(-1).conclusion = 'failure')
	}))
		refuses(() => judged((f) => change(f.job)), writer, label);
	const attempt = 'Attempt-scoped job receiving path refused';
	refuses(() => judged((f) => delete f.receiving), attempt);
	refuses(() => judged((f) => (f.receiving.job_api_path += '/latest')), attempt);
}

/** A receipt refuses a listed input that does not exist, so each one must. */
function listedInputsExist() {
	for (const relative of [...evidence.INPUTS, ...evidence.LOADERS])
		assert.ok(fs.statSync(path.join(repoPaths.REPO_ROOT, relative)).isFile(), relative);
	const [umbrella] = evidence.HEADERS;
	assert.match(String(evidence.MODULE_MAP), new RegExp(path.posix.basename(umbrella)));
}

function officialMetadata() {
	const result = judged(() => {});
	assert.equal(result.schema, 1);
	assert.equal(result.official_metadata_consistent, true);
	assert.equal(result.authentication, 'NOT_ESTABLISHED_BY_CALLER_SUPPLIED_JSON');
	assert.equal(result.swift_factory_activation, 'HELD');
	const unavailable = 'Clock verdict unavailable';
	refuses(() => judged((f) => (f.verdict.source_consistent = false)), unavailable);
	refuses(() => judged((f) => (f.verdict.scope = 'other')), unavailable);
	refuses(() => judged((f) => (f.run.status = 'queued')), 'Official run consistency refused');
	refuses(
		() => judged((f) => (f.artifact.expired = true)),
		'Official artifact consistency refused'
	);
	const job = 'Official job consistency refused';
	for (const conclusion of ['skipped', 'cancelled'])
		refuses(() => judged((f) => (f.job.conclusion = conclusion)), job, conclusion);
	refuses(
		() =>
			judged((f) => {
				f.verdict.source.architecture = 'riscv';
				f.artifact.name = 'native-http-clock-riscv-123-2';
			}),
		job
	);
}

try {
	commands();
	owners();
	privateCaches();
	loaders();
	officialMetadata();
	officialJob();
	listedInputsExist();
} finally {
	fs.rmSync(root, { recursive: true, force: true });
}
console.log('OK ci-clock-evidence-facts');
