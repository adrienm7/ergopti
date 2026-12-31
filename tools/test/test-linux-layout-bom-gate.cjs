// tools/test/test-linux-layout-bom-gate.cjs

/**
 * The « Encoding hygiene » job of linux-layout.yml refuses a UTF-8 BOM in any
 * tracked file but AutoHotkey sources and a few declared exceptions. The
 * tap-hold shared-file corpus pins the bytes the Windows writers produce, BOM
 * included, so the job stayed red on dev from the structure move on. The job's
 * own script runs here in a scratch repository: every corpus file the
 * repository keeps with its BOM passes, so a new Windows-written fixture is
 * refused here and not in the complete run, while a BOM in a Lua module or in a
 * sibling corpus file still fails.
 */
'use strict';

// A hook's GIT_DIR / GIT_INDEX_FILE must not reach a fixture repository's git calls.
require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();
const assert = require('node:assert/strict');
const fs = require('node:fs');
const { expand: repoPath } = require('#paths');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const pipeline = require('./ci-pipeline.cjs');
const { readSpelled } = require('./lib/spelled-paths.cjs');

const REL = repoPath('{github.workflows}/linux-layout.yml');
const CORPUS = repoPath('{ergoptia.shared}/tests/corpus/tap_hold_shared_file');
const BOM = Buffer.from([0xef, 0xbb, 0xbf]);

const job = pipeline
	.jobsOfText(readSpelled(path.join(pipeline.ROOT, REL)), REL)
	.find((candidate) => candidate.id === 'hygiene');
assert.ok(job, `${REL} has no hygiene job`);
const script = pipeline.runOf(
	pipeline.step(job.body, 'Reject UTF-8 BOM in tracked non-AHK text files')
);
assert.ok(script && script.length > 0, 'the BOM gate has a script');

/**
 * Every tracked file but the AutoHotkey ones that starts with a BOM. The whole
 * repository is read: a fixture moved into its package kept its BOM and lost its
 * exception, and only the complete run saw it (2026-12-25).
 * @returns {Object<string, Buffer>} Repository path to content.
 */
function trackedFilesWithBom() {
	const found = {};
	const head = Buffer.alloc(BOM.length);
	for (const file of gitPaths(pipeline.ROOT, ['ls-files', '-z'])) {
		if (file.endsWith('.ahk')) continue;
		const at = path.join(pipeline.ROOT, file);
		const descriptor = fs.openSync(at, 'r');
		const read = fs.readSync(descriptor, head, 0, head.length, 0);
		fs.closeSync(descriptor);
		if (read === head.length && head.equals(BOM)) found[file] = fs.readFileSync(at);
	}
	return found;
}

const real = fs.readFileSync(path.join(pipeline.ROOT, CORPUS, 'windows_written.toml'));
assert.ok(real.subarray(0, 3).equals(BOM), 'the Windows-written corpus file keeps its BOM');

/**
 * Runs the gate over a scratch repository holding the given files.
 * @param {Object<string, Buffer>} files Repository path to content.
 * @returns {{status: number, stdout: string}}
 */
function gate(files) {
	const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-bom-gate-'));
	try {
		const git = (...args) => {
			const run = spawnSync('git', args, { cwd: scratch, encoding: 'utf8' });
			assert.equal(run.status, 0, run.stderr);
		};
		git('init', '-q');
		for (const [rel, content] of Object.entries(files)) {
			fs.mkdirSync(path.dirname(path.join(scratch, rel)), { recursive: true });
			fs.writeFileSync(path.join(scratch, rel), content);
		}
		git('add', '--', ...Object.keys(files));
		const run = spawnSync('/bin/bash', ['-c', script.join('\n')], {
			cwd: scratch,
			encoding: 'utf8'
		});
		return { status: run.status, stdout: run.stdout };
	} finally {
		fs.rmSync(scratch, { recursive: true, force: true });
	}
}

const clean = { 'README.md': Buffer.from('# fixture\n') };
const corpus = { [`${CORPUS}/windows_written.toml`]: real };

assert.equal(gate({ ...clean, ...corpus }).status, 0, 'the Windows-written corpus file passes');

const kept = trackedFilesWithBom();
assert.ok(`${CORPUS}/windows_written.toml` in kept, 'the corpus walk finds the BOM files');
const keptRun = gate({ ...clean, ...kept });
assert.equal(
	keptRun.status,
	0,
	`the gate refuses a corpus file kept with its BOM: ${keptRun.stdout}`
);

const lua = gate({
	...clean,
	...corpus,
	'mod.lua': Buffer.concat([BOM, Buffer.from('return 1\n')])
});
assert.equal(lua.status, 1, 'a BOM in a Lua module still fails');
assert.match(lua.stdout, /mod\.lua/);

const sibling = gate({
	...corpus,
	[`${CORPUS}/linux_written.toml`]: Buffer.concat([BOM, Buffer.from('[_meta]\n')])
});
assert.equal(sibling.status, 1, 'the exception names one file, not its folder');
assert.match(sibling.stdout, /linux_written\.toml/);

console.log('[OK] Linux layout BOM gate: 4 checks passed.');
