// tools/test/test-macos-update-proof.cjs

/**
 * ==============================================================================
 * MODULE: macOS Update Proof Wiring
 * DESCRIPTION:
 * The update of the published macOS applications runs on a real Mac, where a
 * mistake costs a night. This runs the proof's own decisions on any host and
 * checks what makes its verdict count: Publish waits for it, it starts from
 * published bytes, and no secret of the real releases reaches it.
 *
 * FEATURES & RATIONALE:
 * 1. The Python tests run for real: they hold the choice of releases, the
 *    throwaway identity and each way the verdict turns red.
 * 2. The names the proof reads in the sources are checked here: a rename of
 *    the update window's class or of a log line would leave it waiting for
 *    something that never comes.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const { matching } = require('../lib/path_pattern.cjs');
const { appPath } = require('../lib/paths.cjs');
const { reportNotExecuted } = require('./lib/host-capabilities.cjs');

const DIAGNOSTICS = repoPaths.abs('tools', 'diagnostics');
const WORKFLOW = repoPaths.abs('github.workflows', 'macos-update-proof.yml');
const RELEASE = repoPaths.abs('github.workflows', 'ci-release.yml');
const PANEL = 'UpdatePromptPanel.swift';
const SOURCES = appPath('macos', 'launcher/Sources');
const LAUNCHER = fs
	.readdirSync(SOURCES)
	.map((target) => path.join(SOURCES, target))
	.find((target) => fs.existsSync(path.join(target, PANEL)));

const read = (file) => fs.readFileSync(file, 'utf8');

const proof = read(path.join(DIAGNOSTICS, 'macos/update/macos_update_proof.py'));
const buttons = read(path.join(DIAGNOSTICS, 'macos/update/macos_update_proof_buttons.m'));

// The window whose default button is pressed, and the log line that is awaited.
const windowClass = /kUpdateWindowClass = @"(\w+)"/.exec(buttons)[1];
assert.match(read(path.join(LAUNCHER, PANEL)), new RegExp(`class ${windowClass}: `));
assert.match(proof, /retired = f"moved \{previous\} to the Trash"/);
assert.match(
	read(path.join(LAUNCHER, 'PreviousCopyRetirement.swift')),
	/previous copy retirement moved \\\(path\) to the Trash/
);
// The proof waits longer than the launcher does before it looks at the copy.
const delay = Number(
	/previousCopyRetireDelay = .*milliseconds: (\d+)/.exec(
		read(path.join(LAUNCHER, '_generated/LauncherTimings.generated.swift'))
	)[1]
);
assert.ok(Number(/RETIREMENT_SECONDS = (\d+)/.exec(proof)[1]) * 1000 >= 2 * delay);

const workflow = read(WORKFLOW);
assert.doesNotMatch(workflow, /secrets\./, 'the proof signs with a throwaway identity only');
assert.match(workflow, /macos-update-identity\.cjs archives "\$published"/);
assert.match(workflow, /macos-update-identity\.cjs app "\$RUNNER_TEMP\/unpacked/);
const release = read(RELEASE);
assert.match(release, matching`uses: \./{github.workflows}/macos-update-proof\.yml`);
assert.match(release, /needs: \[[^\]]*macos-update\]/, 'Publish waits for the proof');
const complete = read(repoPaths.abs('github.workflows', 'ci-complete.yml'));
assert.match(
	complete,
	matching`if: \$\{\{ !inputs\.release \}\}\n\s+uses: \./{github.workflows}/macos-update-proof\.yml`,
	'a complete run that publishes nothing makes the proof too'
);

if (process.platform === 'win32') {
	reportNotExecuted('macOS update proof decisions', 'the proof runs on a POSIX host');
	process.exit(0);
}
const run = spawnSync(
	'python3',
	[path.join(DIAGNOSTICS, 'macos/update/tests/macos_update_proof_test.py')],
	{
		encoding: 'utf8'
	}
);
assert.equal(run.status, 0, `${run.stdout}${run.stderr}`);
assert.match(run.stderr, /Ran \d+ tests/, 'the decisions ran');
console.log('test-macos-update-proof: Publish waits for a proof whose decisions hold.');
