// tools/test/outside_lots/releases/records/update_proof_steps.test.cjs

/**
 * ==============================================================================
 * MODULE: Update Proof Steps Test
 * DESCRIPTION:
 * The update proofs count only when a workflow runs them for real: this feeds
 * the shared checks a step that is missing, doubled, allowed to fail or given a
 * secret, and Python tests that fail or do not exist. It also splits the launch
 * records of the two kinds of Mac.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const childProcess = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const repoPaths = require('../../../../lib/repo-paths.cjs');
const { partitionRecords, readRecords } = require('../../../lib/macos-launch-records.cjs');

const PROOF = require.resolve('../../../lib/update-proof.cjs');

const diagnostic = (name) => repoPaths.abs('tools', 'diagnostics', name);

/** Loads the shared checks with this answer in place of Python. */
function checksWith(answer) {
	const { spawnSync } = childProcess;
	const kept = require.cache[PROOF];
	const started = [];
	childProcess.spawnSync = (...call) => {
		started.push(call);
		assert.deepEqual(call[2], { encoding: 'utf8' });
		return answer;
	};
	delete require.cache[PROOF];
	try {
		return { ...require(PROOF), started };
	} finally {
		childProcess.spawnSync = spawnSync;
		require.cache[PROOF] = kept;
		if (!kept) delete require.cache[PROOF];
	}
}

test('a proof is run by one step, whose failure counts and that holds no secret', () => {
	const { proofStep } = require(PROOF);
	const { readFileSync } = fs;
	const step = (...lines) => `      - name: Prove\n        run: ${lines.join('\n        ')}`;
	const read = (...steps) => {
		const text = ['jobs:', '  one:', '    steps:', ...steps].join('\n');
		fs.readFileSync = (_name, encoding) => (encoding === 'utf8' ? text : Buffer.from(text));
		try {
			return proofStep('ci.yml', 'proof.py');
		} finally {
			fs.readFileSync = readFileSync;
		}
	};
	const other = step('python3 other.py run');
	const good = step('python3 proof.py run');
	assert.equal(read(other, good, other), good);
	assert.throws(() => read(other), /one step of ci\.yml runs proof\.py/);
	assert.throws(() => read(good, good), /one step of ci\.yml runs proof\.py/);
	for (const line of ['continue-on-error: true', 'env: ${{ secrets.TOKEN }}'])
		assert.throws(() => read(step('python3 proof.py run', line)), assert.AssertionError);
});

test('the decisions hold when their tests ran and passed', () => {
	const { platform } = process;
	const on = (system, answer) => {
		const checks = checksWith(answer);
		Object.defineProperty(process, 'platform', { value: system });
		const { log } = console;
		const said = [];
		console.log = (...words) => said.push(words.join(' '));
		try {
			checks.runDecisions('The subject', ['a_test.py', 'b_test.py']);
		} finally {
			console.log = log;
			Object.defineProperty(process, 'platform', { value: platform });
		}
		return { said: said.join('\n'), started: checks.started };
	};
	const ran = { status: 0, stdout: '', stderr: 'Ran 12 tests in 1s\n\nOK\n' };
	const { said, started } = on('linux', ran);
	assert.equal(said, '');
	assert.deepEqual(
		started.map(([command, args]) => [command, args[0], args[1]]),
		[
			['python3', '-B', diagnostic('a_test.py')],
			['python3', '-B', diagnostic('b_test.py')]
		]
	);
	assert.throws(() => on('linux', { ...ran, status: 1, stdout: 'why' }), /why/);
	assert.throws(() => on('linux', { ...ran, stderr: 'OK\n' }), /a_test\.py ran/);
	const deferred = on('darwin', ran);
	assert.equal(deferred.started.length, 0);
	assert.match(deferred.said, /The subject/);
	assert.match(deferred.said, /the decisions are checked on a Linux host/);
});

test('each kind of Mac judges the records its own cells left', () => {
	const cells = [{ role: 'launch', runner: 'mac-a', scenario: 'fresh' }];
	const own = { runner: 'mac-a', scenario: 'fresh', lot: 'fresh' };
	const other = { ...own, runner: 'mac-b' };
	const split = partitionRecords(cells, {
		evidence: [other, own],
		coldBootstrap: [other],
		guardian: [own, other, null]
	});
	assert.deepEqual(split, {
		own: { evidence: [own], coldBootstrap: [], guardian: [own] },
		others: { evidence: [other], coldBootstrap: [other], guardian: [other, null] }
	});
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-records-'));
	try {
		for (const name of ['a', 'b/c']) {
			fs.mkdirSync(path.join(folder, name), { recursive: true });
			fs.writeFileSync(path.join(folder, name, 'record.json'), JSON.stringify({ name }));
		}
		fs.writeFileSync(path.join(folder, 'other.json'), 'text');
		assert.deepEqual(readRecords(folder, 'record.json'), [{ name: 'a' }, { name: 'b/c' }]);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
});

test('the engine of the installed application is the one users start', () => {
	const { INSTALLED_ENGINE } = require('../../../lib/installed-macos-engine.cjs');
	assert.match(
		INSTALLED_ENGINE,
		/^\/Applications\/[^/]+\.app\/Contents\/Frameworks\/[^/]+\.app\/Contents\/MacOS\/[^/]+$/
	);
});

test('a proof is read as the text it is', () => {
	const name = fs.readdirSync(diagnostic('.')).find((one) => one.endsWith('.py'));
	assert.equal(require(PROOF).readProof(name), fs.readFileSync(diagnostic(name), 'utf8'));
});
