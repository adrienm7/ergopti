// tools/test/test-windows-group7-send-bindings.cjs

/**
 * ==============================================================================
 * MODULE: Group 7 Send Probe Source Bindings
 * DESCRIPTION:
 * The manual send probe records a hash of every source its evidence depends on
 * before it starts. It named a native folder that had since moved, so it
 * stopped there on every machine. This runs its own binding function on the
 * repository, on any host with PowerShell.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { REPO_ROOT, rel } = require('../lib/repo-paths.cjs');

const PROBE = `${rel('tools')}/diagnostics/windows/run-windows-group7-send.ps1`;
const NATIVE = `${rel('ergoptia.windows')}/platform/native`;
const SCRIPT = `
$ErrorActionPreference = 'Stop'
$probeFile = $env:PROBE_FILE
$ast = [System.Management.Automation.Language.Parser]::ParseFile($probeFile, [ref]$null, [ref]$null)
$function = $ast.Find({ param($node)
	$node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Get-SourceBindings' }, $true)
# Only a function of a script file has a $PSCommandPath, which this one reads.
$extracted = Join-Path $env:EXTRACT_ROOT 'bindings.ps1'
Set-Content -LiteralPath $extracted -Value $function.Extent.Text
. $extracted
$WindowsRoot = $env:WINDOWS_ROOT
$Probe = $Reader = $Builder = $Dll = $Manifest = $probeFile
Get-SourceBindings | ForEach-Object { $_.path }
`;

const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'group7-bindings-'));
const done = spawnSync('pwsh', ['-NoProfile', '-NonInteractive', '-Command', SCRIPT], {
	encoding: 'utf8',
	env: {
		...process.env,
		EXTRACT_ROOT: scratch,
		PROBE_FILE: path.join(REPO_ROOT, PROBE),
		WINDOWS_ROOT: path.join(REPO_ROOT, rel('ergoptia.windows'))
	},
	timeout: 120000
});
fs.rmSync(scratch, { recursive: true, force: true });
assert.ifError(done.error);
assert.equal(done.status, 0, done.stderr);
const bound = done.stdout.split(/\r?\n/).map((line) => line.replaceAll('\\', '/'));
for (const source of ['nav_event_owner.c', 'nav_event_owner.h', 'nav_event_owner.def'])
	assert.ok(
		bound.some((file) => file.endsWith(`/${NATIVE}/${source}`)),
		`${source} is not bound`
	);
console.log('PASS the group 7 send probe binds the native sources it measures.');
