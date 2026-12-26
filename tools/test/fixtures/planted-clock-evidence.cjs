// tools/test/fixtures/planted-clock-evidence.cjs

/**
 * ==============================================================================
 * MODULE: Planted Clock Evidence
 * DESCRIPTION:
 * Writes the nine payload files of one native clock calibration into a temporary
 * folder, consistent with a planted source receipt, so a test can spoil one fact
 * at a time and read the refusal. No compiler, signing or Mac call runs.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const evidence = require('../../ci/verdicts/native_http_clock_evidence.cjs');

const CPU = Object.freeze({ arm64: 0x0100000c, amd64: 0x01000007 });
const sha = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');

/** A temporary folder under its real path, so no directory alias is refused. */
const scratch = (label) => fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()), label));

/** Asserts that a call refuses for exactly this reason. */
function refuses(call, reason, label) {
	assert.throws(call, { name: 'Error', message: reason }, label || reason);
}

function image(architecture) {
	const bytes = Buffer.alloc(32);
	bytes.writeUInt32LE(0xfeedfacf, 0);
	bytes.writeUInt32LE(CPU[architecture], 4);
	return bytes;
}

/** A command observation the receiver accepts. */
const commandFact = () => ({
	version: 1,
	command: { phase: 'complete', status: 0 },
	exit_status: 0,
	original_failed: false,
	literal_true_settlement: true,
	stdin_closed: true,
	stderr_closed: true,
	stdout_closed: true,
	command_group_debt: false,
	command_file_debt: false,
	owner: {
		worker_pid: 321,
		group_id: 321,
		closed: true,
		reservation_lost: false,
		signals: [],
		live_group_members: [],
		escaped_sessions_managed: false
	}
});

const loaderFact = (cache = { device: 7, inode: 29 }) => ({
	version: 1,
	isolated: 1,
	ignore_environment: 1,
	no_user_site: 1,
	dont_write_bytecode: true,
	safe_path: true,
	cache_empty: true,
	cache_device: cache.device,
	cache_inode: cache.inode
});

function plantedSource(architecture) {
	const sources = Object.fromEntries(
		evidence.INPUTS.map((relative, index) => [relative, sha(Buffer.from('vector ' + index))])
	);
	return {
		candidate: 'a'.repeat(40),
		run_id: '123',
		run_attempt: '2',
		architecture,
		sources,
		private_cache: { device: 7, inode: 29, empty: true }
	};
}

/** The build receipt the receiver rebuilds from the source receipt. */
function plantedBuild(source, binary) {
	const of = (relative) => source.sources[relative];
	const compiled = [
		...evidence.SWIFT,
		...evidence.HEADERS,
		...evidence.RUNTIME,
		...evidence.OWNERS
	];
	return {
		version: 1,
		source_hashes: Object.fromEntries(compiled.map((relative) => [relative, of(relative)])),
		staged_hashes: Object.fromEntries([
			...evidence.SWIFT.map((relative) => [path.posix.basename(relative), of(relative)]),
			...evidence.HEADERS.map((relative) => [
				'CPOSIXCompatibility/' + path.posix.basename(relative),
				of(relative)
			]),
			...evidence.RUNTIME.map((relative) => [
				'OwnedNativeHTTPFixture.app/Contents/Resources/' + relative,
				of(relative)
			]),
			['CPOSIXCompatibility/module.modulemap', sha(evidence.MODULE_MAP)]
		]),
		binary_sha256: sha(binary),
		device: 7,
		inode: 23
	};
}

function plantedClock(source, build, buildBytes, samples) {
	return {
		version: 1,
		state: 'observed',
		native_acceptance: 'UNQUALIFIED_GIT_HEAD_CLEANLINESS_NOT_RECEIVED',
		git_head: null,
		tracked_clean_sources: null,
		epoch: {
			candidate: source.candidate,
			run_id: source.run_id,
			run_attempt: source.run_attempt,
			architecture: source.architecture,
			provenance: 'github_environment'
		},
		context_bound: true,
		python_before: 50,
		python_after: 51,
		system_uptime: samples,
		source_receipt_sha256: sha(buildBytes),
		source_hashes: build.source_hashes,
		staged_hashes: build.staged_hashes,
		receiver_sha256: source.sources[evidence.RECEIVER],
		binary_sha256: build.binary_sha256,
		device: build.device,
		inode: build.inode,
		architecture: source.architecture,
		signature: 'existing_build_codesign_strict_verified_same_image'
	};
}

/**
 * Plants one complete payload folder.
 * @param {string} root Temporary folder that receives the payload.
 * @param {object} [shape] `architecture`, `source` (a receipt to bind instead of
 *   a planted one), `binary` (image bytes) and `build` (a change to the build
 *   receipt, applied before the clock binds it).
 * @returns {object} The folder, its source receipt, each planted fact and `write`.
 */
function plantedPayload(root, shape = {}) {
	const { architecture = 'arm64', binary, build: change } = shape;
	const directory = fs.mkdtempSync(path.join(root, 'payload-'));
	const source = shape.source || plantedSource(architecture);
	const bytes = binary || image(architecture);
	const build = plantedBuild(source, bytes);
	if (change) change(build);
	const buildBytes = Buffer.from(JSON.stringify(build));
	const samples = Array.from({ length: 16 }, (_, index) => 50.125 + index / 128);
	const clock = plantedClock(source, build, buildBytes, samples);
	const write = (name, value) =>
		fs.writeFileSync(
			path.join(directory, name),
			Buffer.isBuffer(value) ? value : JSON.stringify(value)
		);
	for (const role of ['compile', 'sign', 'strict_verify', 'clock'])
		write(role + '.json', commandFact());
	write(
		'clock-frame.bin',
		Buffer.from(JSON.stringify({ version: 1, system_uptime: samples }) + '\n')
	);
	write('image.bin', bytes);
	write('source-receipt.json', buildBytes);
	write('clock-receipt.json', clock);
	write('python-loader.json', loaderFact(source.private_cache));
	return { directory, source, build, clock, samples, image: bytes, write };
}

module.exports = { commandFact, image, loaderFact, plantedPayload, refuses, scratch, sha };
