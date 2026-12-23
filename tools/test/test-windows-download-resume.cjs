// tools/test/test-windows-download-resume.cjs

/**
 * ==============================================================================
 * MODULE: Windows Download Resumption
 * DESCRIPTION:
 * Runs the Windows artifact download (the app's update and the Ollama archive)
 * in PowerShell over a scripted transfer engine that breaks its streams.
 *
 * FEATURES & RATIONALE:
 * 1. The script holds its own copy of the shared retry policy, because the
 *    staging worker reads no shared file: the values and every case of the
 *    shared corpus are compared here.
 * 2. The engine is the only double. The offsets asked for, the bytes kept, the
 *    receipts and the final file are the shipped function's own.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { abs } = require('#paths');

const CONTROLS = path.join(__dirname, 'fixtures', 'windows-download-resume.ps1');
const POWERSHELL = process.platform === 'win32' ? 'powershell.exe' : 'pwsh';

const work = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-windows-resume-'));
try {
	const run = spawnSync(
		POWERSHELL,
		[
			'-NoProfile',
			'-NonInteractive',
			...(process.platform === 'win32' ? ['-ExecutionPolicy', 'Bypass'] : []),
			'-File',
			CONTROLS,
			'-Vendor',
			abs('ergoptia.windows', 'vendor'),
			'-Work',
			work,
			'-Network',
			abs('ergoptia.shared', 'core/network/data'),
			'-Vectors',
			abs('ergoptia.shared', 'tests/corpus/network/download_retry_vectors.json'),
			'-Defaults',
			abs('updater', 'data/defaults.json')
		],
		{ encoding: 'utf8', timeout: 120_000 }
	);
	assert.equal(run.status, 0, `${run.stdout}\n${run.stderr}\n${run.error ?? ''}`);
	assert.match(run.stdout, /^WINDOWS_DOWNLOAD_RESUME:\d+$/m, run.stdout);
	console.log(run.stdout.trim());
} finally {
	fs.rmSync(work, { recursive: true, force: true });
}
