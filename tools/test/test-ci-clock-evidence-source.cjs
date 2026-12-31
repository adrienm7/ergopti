// tools/test/test-ci-clock-evidence-source.cjs

/**
 * ==============================================================================
 * MODULE: CI Clock Evidence Source Receipt Test
 * DESCRIPTION:
 * Takes the source receipt of a planted checkout, then spoils its tracking, its
 * bytes, its shadow caches and what Git answers, one at a time.
 *
 * ROOT CAUSE ENCODED:
 * The receipt was only tried on a copy of the whole repository, too slow to
 * spoil each check: an untracked input or a damaged Git answer went untried.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const planted = require('./fixtures/planted-clock-evidence.cjs');
const repo = require('./fixtures/planted-clock-repository.cjs');

const { refuses, sha } = planted;
const { ORIGINAL, base, evidence, git, put, run } = repo;

if (process.platform === 'win32') {
	console.log('SKIP ci-clock-evidence-source: the receiver reads POSIX file facts.');
	process.exit(0);
}

const MAX_FILE = 8388608;
const root = planted.scratch('clock-source-');
const plant = (extra) => repo.plantedRepository(root, extra);
const receive = (fixture) => evidence.sourceReceipt(fixture.repository, fixture.epoch);

function wholeReceipt() {
	const fixture = plant();
	const receipt = receive(fixture);
	assert.equal(receipt.schema, 1);
	assert.equal(receipt.scope, 'native-http-clock-inputs');
	assert.deepEqual(receipt.original_source, fixture.inventory);
	assert.deepEqual(receipt.identified_unused_default_cache, {});
	for (const [field, list] of [
		['sources', evidence.INPUTS],
		['loaders', evidence.LOADERS]
	])
		assert.deepEqual(
			receipt[field],
			Object.fromEntries(
				list.map((relative) => [relative, sha(Buffer.from('planted ' + relative + '\n'))])
			)
		);
	fixture.inventory.sources[evidence.INPUTS[0]] = receipt.sources[evidence.INPUTS[0]];
	assert.doesNotThrow(() => receive(fixture), 'an input both inventories list');
}

/** A cache beside a tracked module is noted; any other untracked file refuses. */
function shadowInputs() {
	const [adapter] = evidence.RUNTIME;
	const folders = [
		path.posix.dirname(evidence.RECEIVER),
		path.posix.dirname(evidence.OWNERS[2]),
		path.posix.dirname(adapter),
		evidence.RUNTIME[2].split('/').slice(0, 4).join('/')
	];
	const unbound = 'Unbound Python shadow input refused';
	for (const folder of folders) {
		const fixture = plant();
		put(fixture.repository, folder + '/stray.py');
		refuses(() => receive(fixture), unbound, folder);
	}
	const outside = plant();
	put(outside.repository, 'elsewhere/stray.py');
	// Beside the four folders, inside the same macOS tree, nothing is imported from.
	const macos = path.posix.dirname(evidence.LOADERS.at(-1));
	put(outside.repository, macos + '/elsewhere/stray.py');
	assert.doesNotThrow(() => receive(outside));
	const module_ = evidence.OWNERS[2];
	const cacheOf = (name) =>
		`${path.posix.dirname(module_)}/__pycache__/${name}.cpython-312.opt-1.pyc`;
	const cached = plant();
	const compiled = cacheOf(path.posix.basename(module_, '.py'));
	put(cached.repository, compiled, 'bytecode');
	assert.deepEqual(receive(cached).identified_unused_default_cache, {
		[compiled]: sha(Buffer.from('bytecode'))
	});
	const ghost = plant();
	put(ghost.repository, cacheOf('ghost'), 'bytecode');
	assert.throws(() => receive(ghost), /Command failed: git ls-files/);
}

function trackingAndBytes() {
	for (const relative of [evidence.INPUTS[0], evidence.LOADERS[0]]) {
		const fixture = plant();
		run(fixture.repository, 'rm', '-q', '--cached', relative);
		// An untracked input is refused before any byte of it is compared.
		assert.throws(() => receive(fixture), /Command failed: git ls-files|shadow input/, relative);
	}
	const moved = plant();
	put(moved.repository, evidence.INPUTS[0], 'edited\n');
	refuses(() => receive(moved), 'Candidate source bytes diverged');
	const disagreeing = plant();
	disagreeing.inventory.sources[evidence.INPUTS[0]] = sha(Buffer.from('other'));
	refuses(() => receive(disagreeing), 'Original source bytes changed');
	const unsteady = plant();
	let calls = 0;
	base.sourceReceipt = () => ({ ...unsteady.inventory, call: ++calls });
	refuses(() => receive(unsteady), 'Original source acquisition changed');
}

function committedPaths() {
	const none = plant();
	none.inventory.sources = {};
	refuses(() => receive(none), 'Committed input path refused');
	const broken = plant({ 'original/two\nlines': 'x' });
	broken.inventory.sources['original/two\nlines'] = sha(Buffer.from('x'));
	refuses(() => receive(broken), 'Committed input path refused');
	const staged = plant();
	put(staged.repository, 'original/late.txt', 'late');
	run(staged.repository, 'add', 'original/late.txt');
	staged.inventory.sources['original/late.txt'] = sha(Buffer.from('late'));
	refuses(() => receive(staged), 'Committed input unavailable');
}

function committedSizes() {
	for (const [size, accepted] of [
		[MAX_FILE, true],
		[MAX_FILE + 1, false]
	]) {
		const content = Buffer.alloc(size, 97);
		const fixture = plant({ 'original/big.bin': content });
		fixture.inventory.sources['original/big.bin'] = sha(content);
		if (accepted) assert.doesNotThrow(() => receive(fixture));
		else refuses(() => receive(fixture), 'Committed input frame refused');
	}
}

function damagedAnswers() {
	const fixture = plant();
	const damaged = {
		'Committed input unavailable': [() => Buffer.alloc(0), (out) => out.subarray(0, 20)],
		'Committed input frame refused': [
			(out) => out.subarray(0, out.length - 1),
			(out) => Buffer.concat([out.subarray(0, out.length - 1), Buffer.from('x')])
		],
		'Committed input corrupt': [(out) => Buffer.from(out.toString().replace('one\n', 'two\n'))],
		'Unrequested committed input refused': [(out) => Buffer.concat([out, Buffer.from('\n')])]
	};
	try {
		for (const [reason, answers] of Object.entries(damaged))
			for (const answer of answers) {
				git.answer = answer;
				refuses(() => receive(fixture), reason);
			}
	} finally {
		git.answer = null;
	}
	assert.doesNotThrow(() => receive(fixture));
}

try {
	wholeReceipt();
	shadowInputs();
	trackingAndBytes();
	committedPaths();
	committedSizes();
	damagedAnswers();
} finally {
	fs.rmSync(root, { recursive: true, force: true });
}
console.log('OK ci-clock-evidence-source');
