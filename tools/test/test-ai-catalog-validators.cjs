// tools/test/test-ai-catalog-validators.cjs

/**
 * ==============================================================================
 * MODULE: AI Catalogue Validators
 * DESCRIPTION:
 * Runs the two validators kept beside the AI catalogue JSON, which no command
 * ran: after the drivers moved, one failed on paths that no longer exist and
 * the other skipped both of its driver checks and reported success.
 *
 * FEATURES & RATIONALE:
 * 1. Each validator must accept the repository as it is.
 * 2. Each must refuse a tree that lacks the driver sources it reads, so a move
 *    can never turn a check into a silent pass again.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { pythonExecutable } = require('../lib/host/python.cjs');
const { REPO_ROOT, rel } = require('../lib/repo-paths.cjs');

const DATA = `${rel('packages')}/services/ai/catalog/common`;
const VALIDATORS = [
	{ script: 'validate_api_providers.py', data: 'api_providers.json' },
	{ script: 'validate_menu_persistence_contract.py', data: 'menu_persistence_contract.json' }
];

/** Runs one validator of the tree rooted at root. */
function run(root, script) {
	return spawnSync(pythonExecutable(), [path.join(root, DATA, script)], {
		encoding: 'utf8',
		env: { ...process.env, PYTHONDONTWRITEBYTECODE: '1', PYTHONUTF8: '1' }
	});
}

/** Copies what a validator needs, without any driver source. */
function bareTree(folder, { script, data }) {
	const helpers = rel('tools.lib');
	for (const file of [
		'manifest/paths.json',
		`${helpers}/_generated/repo_paths.py`,
		`${DATA}/${script}`,
		`${DATA}/${data}`
	]) {
		fs.mkdirSync(path.dirname(path.join(folder, file)), { recursive: true });
		fs.copyFileSync(path.join(REPO_ROOT, file), path.join(folder, file));
	}
}

for (const validator of VALIDATORS) {
	const real = run(REPO_ROOT, validator.script);
	assert.equal(real.status, 0, `${validator.script}: ${real.stderr}`);
	const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-ai-validator-'));
	try {
		bareTree(scratch, validator);
		const bare = run(scratch, validator.script);
		assert.equal(bare.status, 1, `${validator.script} passed without any driver source`);
		assert.match(bare.stderr, /driver file missing/);
	} finally {
		fs.rmSync(scratch, { recursive: true, force: true });
	}
}
console.log(`PASS AI catalogue validators: ${VALIDATORS.length} read the current drivers.`);
