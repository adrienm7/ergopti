// tools/test/test-shared-lua-gate-coverage.cjs

/**
 * ==============================================================================
 * MODULE: Shared Lua Consumer Gate Coverage
 * DESCRIPTION:
 * Exercises the real gate selector for every shared Lua source. Shared runtime
 * changes must select both Lua drivers and their behavior suites, even when no
 * driver-local test file accompanies the change.
 * ==============================================================================
 */

'use strict';

const { REPO_ROOT: ROOT, expand: repoPath, abs: repoAbs } = require('#paths');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { GATE_COMMANDS, selectGates } = require('./verify-change.cjs');
const { filesUnder } = require('../lib/drivers/driver-files.cjs');

const PREFIX = repoPath('{ergoptia.shared}/');
const CONSUMER_GATES = ['hs', 'linux', 'hs-e2e', 'linux-e2e'];
const files = [];
const missing = [];

// The shared test tree holds cross-driver contracts, which every suite verifies on
// purpose: not a Lua implementation.
const SHARED_TESTS = repoAbs('ergoptia.shared', 'tests');
for (const file of filesUnder(path.join(ROOT, PREFIX), (_name, full) => full === SHARED_TESTS))
	if (file.endsWith('.lua')) files.push(path.relative(ROOT, file).split(path.sep).join('/'));
assert(files.length > 0, 'shared Lua source discovery must not be empty');
for (const gate of CONSUMER_GATES) {
	assert(
		Object.hasOwn(GATE_COMMANDS, gate),
		`consumer gate ${gate} must have an executable command`
	);
}

for (const file of [...files, PREFIX + 'removed_module.lua']) {
	const gates = selectGates([file]);
	for (const gate of CONSUMER_GATES) {
		if (!gates.has(gate)) missing.push(`${file}: missing ${gate}`);
	}
	assert(gates.has('js'), `${file}: retain shared parity checks`);
	for (const gate of gates.keys()) {
		assert(!gate.startsWith('ahk'), `${file}: Lua implementations do not execute in AHK`);
	}
}

for (const file of [
	PREFIX + 'README.md',
	PREFIX + 'codec.json',
	PREFIX + 'codec.lua.bak',
	// A neighbour of the shared Lua root, whatever that root is.
	PREFIX.replace(/\/$/, '_backup/') + 'codec.lua'
]) {
	const gates = selectGates([file]);
	for (const gate of CONSUMER_GATES) {
		assert(
			!gates.has(gate),
			`${file}: documentation and neighboring paths are not runtime changes`
		);
	}
}

for (const tree of ['core/ports', 'tests']) {
	const gates = selectGates([`${repoPath('{ergoptia.shared}')}/${tree}/contract.json`]);
	for (const gate of ['ahk-suite', 'hs', 'linux']) {
		assert(gates.has(gate), 'shared contracts retain every driver unit gate');
	}
	assert(
		!gates.has('hs-e2e') && !gates.has('linux-e2e'),
		'contract changes retain unit-only policy'
	);
}

console.log(
	`Shared Lua coverage: ${files.length} real sources; ${missing.length} missing selections.`
);
assert.equal(missing.length, 0, missing.slice(0, 4).join('\n'));
