// tools/test/test-ci-clock-evidence-payload.cjs

/**
 * ==============================================================================
 * MODULE: CI Clock Evidence Payload Test
 * DESCRIPTION:
 * Receives a planted payload folder and reads its whole verdict, then spoils
 * each fact of the build and clock receipts and reads the refusal.
 *
 * ROOT CAUSE ENCODED:
 * A spoiled payload only had to throw, so a removed check stayed green as long
 * as a later one failed on the same bytes.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const evidence = require('../ci/verdicts/native_http_clock_evidence.cjs');
const planted = require('./fixtures/planted-clock-evidence.cjs');

const { refuses, sha } = planted;

if (process.platform === 'win32') {
	console.log('SKIP ci-clock-evidence-payload: the receiver reads POSIX file facts.');
	process.exit(0);
}

const root = planted.scratch('clock-payload-');
const receive = (payload) => evidence.payloadReceipt(payload.directory, payload.source);

/** Receives a payload after one of its files was changed. */
function spoiled(change, shape) {
	const payload = planted.plantedPayload(root, shape);
	change(payload);
	return () => receive(payload);
}

function wholeVerdict() {
	const payload = planted.plantedPayload(root);
	payload.source.original_source = { sources: { one: 'x', two: 'y' } };
	const { command_observations, python_loader_observation, source, payload_sha256, ...verdict } =
		receive(payload);
	assert.equal(source, payload.source);
	assert.deepEqual(Object.keys(command_observations), [
		'compile',
		'sign',
		'strict_verify',
		'clock'
	]);
	assert.deepEqual(python_loader_observation, planted.loaderFact());
	assert.deepEqual(
		payload_sha256,
		Object.fromEntries(
			evidence.PAYLOAD.map((name) => [
				name,
				sha(fs.readFileSync(path.join(payload.directory, name)))
			])
		)
	);
	assert.deepEqual(verdict, {
		schema: 1,
		scope: 'native-http-clock-consistency',
		source_consistent: true,
		original_source_input_count: 2,
		calibration_samples_observed: 16,
		python_interpreter_identity: 'UNKNOWN_EXTERNAL_INTERPRETER_NOT_ATTESTED',
		default_cache_execution:
			'NOT_ESTABLISHED_BY_IDENTIFIED_DEFAULT_CACHE_HASHES; PRIVATE_PREFIX_OBSERVATIONS_RECEIVED',
		original_image: {
			sha256: sha(payload.image),
			device: 7,
			inode: 23,
			architecture: 'arm64'
		},
		signature_evidence: 'SOURCE_PINNED_SIGN_AND_STRICT_VERIFY_COMMAND_STATUS_OBSERVATIONS',
		compiler_identity: 'UNKNOWN_EXTERNAL_TOOLCHAIN_NOT_ATTESTED',
		native_acceptance: 'PENDING_AUTHENTICATED_OFFICIAL_RUN_ARTIFACT_RECEIVING',
		kernel_executable_identity: 'UNKNOWN_NOT_ESTABLISHED_BY_PATH_HASH_OR_PROCESS_RECEIPT',
		swift_factory_activation: 'HELD'
	});
	assert.equal(receive(planted.plantedPayload(root)).original_source_input_count, 0);
	const intel = planted.plantedPayload(root, { architecture: 'amd64' });
	assert.equal(receive(intel).original_image.architecture, 'amd64');
	const zeroDevice = planted.plantedPayload(root, { build: (b) => (b.device = 0) });
	assert.equal(receive(zeroDevice).original_image.device, 0);
	const firstFile = planted.plantedPayload(root, { build: (b) => (b.inode = 1) });
	assert.equal(receive(firstFile).original_image.inode, 1);
}

function inventory() {
	const refused = 'Payload inventory refused';
	refuses(
		spoiled((p) => fs.writeFileSync(path.join(p.directory, 'extra'), '')),
		refused
	);
}

function buildReceipt() {
	const build = (change) => spoiled(() => {}, { build: change });
	refuses(
		build((b) => (b.extra = 1)),
		'Original build receipt shape refused'
	);
	const identity = 'Original image identity refused';
	for (const [label, change] of Object.entries({
		'another version': (b) => (b.version = 2),
		'negative device': (b) => (b.device = -1),
		'device beyond integers': (b) => (b.device = 2 ** 53),
		'file number zero': (b) => (b.inode = 0),
		'file number beyond integers': (b) => (b.inode = 2 ** 53),
		'device as text': (b) => (b.device = '7')
	}))
		refuses(build(change), identity, label);
	for (const field of ['version', 'device', 'inode']) {
		const fraction = (payload) => {
			const text = JSON.stringify(payload.build);
			const number = payload.build[field];
			payload.write(
				'source-receipt.json',
				Buffer.from(text.replace(`"${field}":${number}`, `"${field}":${number}.0`))
			);
		};
		refuses(spoiled(fraction), identity, field + ' fraction');
	}
	refuses(
		build((b) => (b.source_hashes = {})),
		'Original eighteen source recipe refused'
	);
	refuses(
		build((b) => (b.staged_hashes = {})),
		'Original staged sixteen mapping refused'
	);
}

function image() {
	const refused = 'Original image hash/architecture refused';
	const shape = (change) => {
		const binary = change(planted.image('arm64'));
		return spoiled(() => {}, { binary });
	};
	refuses(
		shape((b) => b.subarray(0, 31)),
		refused,
		'short'
	);
	refuses(
		shape((b) => (b.writeUInt32LE(0xfeedface, 0), b)),
		refused,
		'magic'
	);
	refuses(
		shape(() => planted.image('amd64')),
		refused,
		'architecture'
	);
	refuses(
		spoiled((p) => p.write('image.bin', Buffer.concat([p.image, p.image]))),
		refused
	);
}

/** Changes one field of the clock receipt. */
const clock = (field, value) =>
	spoiled((payload) => payload.write('clock-receipt.json', { ...payload.clock, [field]: value }));

function clockReceipt() {
	refuses(clock('extra', 1), 'Clock receipt shape refused');
	const provenance = 'Clock receipt provenance refused';
	for (const [field, value] of Object.entries({
		version: 2,
		state: 'guessed',
		context_bound: false,
		native_acceptance: 'QUALIFIED',
		git_head: 'a',
		tracked_clean_sources: true
	}))
		refuses(clock(field, value), provenance, field);
	for (const field of ['version', 'device', 'inode'])
		refuses(clock(field, '1'), provenance, field + ' as text');
	refuses(clock('epoch', null), 'Clock original run epoch refused');
	refuses(clock('system_uptime', Array(16).fill(50.5)), 'Clock original samples changed');
	for (const [field, value] of Object.entries({
		source_hashes: {},
		staged_hashes: {},
		binary_sha256: 'b',
		device: 8,
		inode: 24
	}))
		refuses(clock(field, value), 'Original clock/build identity diverged', field);
	for (const [field, value] of Object.entries({
		source_receipt_sha256: 'b',
		receiver_sha256: 'b',
		architecture: 'amd64',
		signature: 'unsigned'
	}))
		refuses(clock(field, value), 'Clock original source/image receipt diverged', field);
}

try {
	wholeVerdict();
	inventory();
	buildReceipt();
	image();
	clockReceipt();
} finally {
	fs.rmSync(root, { recursive: true, force: true });
}
console.log('OK ci-clock-evidence-payload');
