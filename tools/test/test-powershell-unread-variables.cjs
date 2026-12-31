// tools/test/test-powershell-unread-variables.cjs

/**
 * ==============================================================================
 * MODULE: Shipped PowerShell Scripts Read What They Assign
 * DESCRIPTION:
 * A variable a shipped script assigns and never reads is work done for nothing,
 * or a check somebody forgot: three of them stood in the updater and in the
 * files of Ollama. PowerShell's own parser finds them, on every host with pwsh.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT, abs } = require('../lib/repo-paths.cjs');
const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');

const SCANNER = path.join(__dirname, '../lint/unread_powershell_variables.ps1');
const SAMPLE = path.join(__dirname, 'fixtures/powershell_unread_variables.ps1');

/** The variables some scripts assign and never read. */
function unread(files) {
	const args = ['-NoProfile', '-NonInteractive', '-File', SCANNER];
	const run = spawnSync('pwsh', args, {
		input: JSON.stringify(files),
		encoding: 'utf8',
		timeout: HANG_BOUND_MS
	});
	assert.ifError(run.error);
	assert.equal(run.status, 0, run.stderr);
	return JSON.parse(run.stdout);
}

/** Every PowerShell script below a folder. */
const scripts = (folder) =>
	fs
		.readdirSync(folder, { recursive: true })
		.filter((name) => name.endsWith('.ps1'))
		.map((name) => path.join(folder, name));

// The scanner finds what it looks for, and leaves alone what only seems unread.
const found = [...new Set(unread([SAMPLE]).map(({ name }) => name))];
assert.deepEqual(found, ['OnlyInText', 'ReadElsewhere', 'Rewritten']);

const shipped = [
	...scripts(abs('ergoptia.windows', 'vendor')),
	...scripts(abs('ai.package', 'src', 'windows')),
	...scripts(abs('video', 'src', 'windows'))
];
assert.ok(shipped.length > 20, `only ${shipped.length} shipped scripts were found`);
const wrong = unread(shipped).map(
	({ file, line, name }) =>
		`${path.relative(REPO_ROOT, file)}:${line}: $${name} is assigned and never read; write « $null = » to throw a value away`
);
assert.deepEqual(wrong, [], wrong.join('\n'));
console.log(`[OK] ${shipped.length} shipped PowerShell scripts read every variable they assign.`);
