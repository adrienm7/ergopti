// tools/test/test-stress-conditions.cjs

/**
 * A stress round without network runs its suite behind sudo, which may drop the
 * whole environment: sudo of newer Ubuntu images ignores --preserve-env, so the
 * Windows round looked for AutoHotkey in root's home and never started. The part
 * of the wrapper that runs after sudo gives the round's environment back here,
 * started with nothing but a search path, as such a sudo leaves it.
 */
'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { openConditions } = require('./lib/stress-conditions.cjs');

const JOURNAL = '/tmp/journal-of-this-round';
const PRINT = 'process.stdout.write(JSON.stringify(process.env))';

if (process.platform !== 'linux') {
	console.log('[SKIP] Stress conditions: network namespaces are Linux only.');
	process.exit(0);
}

// The namespace comes first: what later conditions set must reach the suite too.
const round = openConditions(['no-network', 'time-zone-east', 'language-c', 'no-runtime-folder']);
try {
	// The JS round names the folder of its journal once the conditions are open.
	const suite = round.with({ RUNNER_TEMP: JOURNAL });
	const restore = suite.wrap.slice(suite.wrap.indexOf('--init-groups') + 1);
	assert.equal(restore[0], 'env', 'the wrapper restores the environment last');
	const run = spawnSync(restore[0], [...restore.slice(1), process.execPath, '-e', PRINT], {
		encoding: 'utf8',
		env: { PATH: process.env.PATH, HOME: '/root', USER: 'root', LANG: 'POSIX' }
	});
	assert.equal(run.status, 0, run.stderr);
	const seen = JSON.parse(run.stdout);
	for (const name of ['HOME', 'PATH', 'TZ', 'LANG', 'LC_ALL'])
		assert.equal(seen[name], round.env[name], `${name} reaches the suite`);
	assert.equal(seen.TZ, 'Pacific/Kiritimati');
	assert.equal(seen.RUNNER_TEMP, JOURNAL, 'a variable of the suite itself passes sudo too');
	assert.equal(suite.env.RUNNER_TEMP, JOURNAL);
	assert.equal('XDG_RUNTIME_DIR' in seen, false, 'a removed variable stays removed');
	assert.ok(seen.USER && seen.LOGNAME, 'the user has a name');
} finally {
	round.close();
}

const plain = openConditions(['time-zone-east']);
assert.deepEqual(plain.wrap, [], 'a round with the network has no wrapper');
plain.close();

console.log('[OK] Stress conditions: the round environment survives sudo.');
