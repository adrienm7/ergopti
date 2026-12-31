// tools/test/test-ci-voiceover-setup.cjs

/**
 * ==============================================================================
 * TEST MODULE: The Setup Of VoiceOver Survives A Stuck Control Center
 * DESCRIPTION:
 * On 2026-12-28 guidepup could not turn « Do not disturb » on for three minutes on one
 * hosted Mac of eight, and hid the reason behind an error of its own. The release run
 * stopped there. The script runs here with programs that only note their call.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('#paths');
const { bashExecutable } = require('../lib/host/git-bash.cjs');
const { readSpelled } = require('./lib/spelled-paths.cjs');

const HELPER = `${repoPaths.rel('tools.ci')}/runner/setup-voiceover.sh`;
const SETUP = 'npx --no-install guidepup setup --ci';
const READER = 'npx --no-install guidepup install voiceover';
const RESTART = 'killall ControlCenter';
// The status of a call that is refused; killall's when nothing runs is 1.
const REFUSED = 3;

const workflow = readSpelled(path.join(repoPaths.abs('github'), 'workflows', 'accessibility.yml'));
const voiceover = workflow.slice(workflow.indexOf('\n  voiceover:'));
assert.ok(voiceover.includes(`run: bash ${HELPER}\n`), 'the workflow prepares VoiceOver with it');
assert.ok(!voiceover.includes('guidepup setup'), 'and with nothing beside it');
const macs = /^ {6}mac:\n[^]*?options: \[(.+)\]\n +default: (\S+)$/m.exec(workflow);
assert.deepEqual(macs[1].split(', '), ['macos-15', 'macos-15-intel'], 'a person picks the Mac');
// On the slower Intel Macs two parts of run 52797245577 lost the first heading of a window.
assert.equal(macs[2], 'macos-15', 'the walk runs where it hears every heading');
assert.ok(
	voiceover.includes(`runs-on: \${{ inputs.mac || '${macs[2]}' }}\n`),
	'and a call from CI takes the same one as a person who picks none'
);

const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'setup-voiceover-'));
try {
	const calls = path.join(scratch, 'calls.txt');
	const program = (name, body) =>
		fs.writeFileSync(
			path.join(scratch, name),
			`#!/usr/bin/env bash\necho "${name} $*" >> "$CALLS"\n${body}\n`,
			{ mode: 0o755 }
		);
	program('killall', 'exit 1');
	program(
		'npx',
		`[ "$(grep -c "setup" "$CALLS")" -gt "$FAILURES" ] || exit ${REFUSED}\n` +
			'case "$*" in *setup*) node -p "Error.isError(new TypeError()) && !Error.isError({})";; esac'
	);
	// The fakes go first in bash's own PATH, which Git for Windows rewrites.
	const FIRST =
		'FAKE="$FAKE_BIN"; if command -v cygpath >/dev/null 2>&1; then FAKE="$(cygpath -u "$FAKE_BIN")"; fi; ' +
		'PATH="$FAKE:$PATH"; exec bash "$0"';
	const run = (failures) => {
		fs.writeFileSync(calls, '');
		const done = spawnSync(
			bashExecutable(),
			['--noprofile', '--norc', '-c', FIRST, path.join(repoPaths.REPO_ROOT, HELPER)],
			{
				encoding: 'utf8',
				env: { ...process.env, FAKE_BIN: scratch, CALLS: calls, FAILURES: String(failures) }
			}
		);
		assert.equal(done.error, undefined);
		return { ...done, calls: fs.readFileSync(calls, 'utf8').trim().split('\n') };
	};

	const once = run(0);
	assert.deepEqual([once.status, once.calls], [0, [SETUP, READER]]);
	assert.equal(once.stdout, 'true\n', 'the report of guidepup can name its reason');

	const second = run(1);
	assert.deepEqual([second.status, second.calls], [0, [SETUP, RESTART, SETUP, READER]]);
	assert.match(second.stderr, /::warning::guidepup setup failed/);

	const never = run(9);
	assert.deepEqual([never.status, never.calls], [REFUSED, [SETUP, RESTART, SETUP]]);
} finally {
	fs.rmSync(scratch, { recursive: true, force: true });
}

console.log('[OK] the setup of VoiceOver survives a stuck Control Center.');
