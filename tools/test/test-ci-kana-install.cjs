// tools/test/test-ci-kana-install.cjs

/**
 * ==============================================================================
 * MODULE: CI Kana Installer Safety Gate
 * DESCRIPTION:
 * Runs the actual installer entry point with each runner prerequisite missing.
 * Add-Type is replaced by a throwing boundary, so even a broken guard cannot
 * install a layout on the developer's machine. Separately compiles the native
 * owner without constructing it, catching C# errors before spending a CI run.
 * ==============================================================================
 */

'use strict';

const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const helper = path.resolve(__dirname, 'install-ci-kana-layout.ps1');
const source = fs.readFileSync(helper, 'utf8');
const native = source.match(/Add-Type -TypeDefinition @'\r?\n([\s\S]*?)\r?\n'@/);
assert.ok(native, 'the installer must declare its native job owner');
// A result dialog read before its message is set shows only "OK": CI once
// failed with "Unexpected installer result: OK | " on a successful install.
const resultLoop = source.slice(source.indexOf('$texts = [KanaInstallerJob]::ChildTexts($window)'));
const waitsForMessage = resultLoop.indexOf("$_ -ne '' -and $_ -ne 'OK'");
const judges = resultLoop.indexOf('Unexpected installer result');
assert.ok(
	waitsForMessage > 0 && waitsForMessage < judges,
	'the installer must wait for the result message before judging it'
);
if (process.platform !== 'win32') {
	console.log('[SKIP] native Kana installer guard execution requires Windows.');
	process.exit(0);
}

const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-kana-guard-'));
try {
	const script = path.join(scratch, 'guard.ps1');
	fs.writeFileSync(
		script,
		`$ErrorActionPreference = 'Stop'
function Add-Type { throw 'UNSAFE_NATIVE_BOUNDARY' }
try {
	& '${helper.replace(/'/g, "''")}'
	throw 'UNSAFE_RETURN'
} catch {
	if ($_.Exception.Message -cne 'Kana installation is restricted to an ephemeral GitHub Actions runner.') { throw }
}
`
	);
	for (const missing of ['GITHUB_ACTIONS', 'RUNNER_TEMP', 'GITHUB_ENV', 'wrong-case']) {
		const env = {
			...process.env,
			GITHUB_ACTIONS: 'true',
			RUNNER_TEMP: scratch,
			GITHUB_ENV: path.join(scratch, 'env')
		};
		if (missing === 'wrong-case') env.GITHUB_ACTIONS = 'True';
		else delete env[missing];
		const result = spawnSync('powershell.exe', ['-NoProfile', '-NonInteractive', '-File', script], {
			env,
			encoding: 'utf8',
			timeout: HANG_BOUND_MS
		});
		assert.equal(result.error, undefined, `${missing}: ${result.error}`);
		assert.equal(result.status, 0, `${missing}: ${result.stdout}\n${result.stderr}`);
	}
	fs.writeFileSync(
		script,
		`$ErrorActionPreference = 'Stop'\nAdd-Type -TypeDefinition @'\n${native[1]}\n'@\n`
	);
	const compiled = spawnSync('powershell.exe', ['-NoProfile', '-NonInteractive', '-File', script], {
		encoding: 'utf8',
		timeout: HANG_BOUND_MS
	});
	assert.equal(compiled.error, undefined, String(compiled.error));
	assert.equal(compiled.status, 0, `${compiled.stdout}\n${compiled.stderr}`);
	// Use hidden, inert native controls: no installer, activation or keyboard
	// input. The real success dialog does not use the standard IDOK value 1.
	const controls = `
public static class KanaButtonFixture {
    [System.Runtime.InteropServices.DllImport("user32", CharSet = System.Runtime.InteropServices.CharSet.Unicode)]
    static extern System.IntPtr CreateWindowEx(uint extra, string type, string title, uint style,
        int x, int y, int width, int height, System.IntPtr parent, System.IntPtr id, System.IntPtr module, System.IntPtr data);
    [System.Runtime.InteropServices.DllImport("user32")] static extern bool DestroyWindow(System.IntPtr window);
    [System.Runtime.InteropServices.DllImport("user32")] static extern bool EnableWindow(System.IntPtr window, bool enabled);
    static System.IntPtr Create(string type, System.IntPtr parent, int id) {
        var window = CreateWindowEx(0, type, "OK", parent == System.IntPtr.Zero ? 0u : 0x40000000u,
            0, 0, 1, 1, parent, (System.IntPtr)id, System.IntPtr.Zero, System.IntPtr.Zero);
        if (window == System.IntPtr.Zero) throw new System.Exception("Hidden fixture creation failed");
        return window;
    }
    public static void Run() {
        var parent = Create("STATIC", System.IntPtr.Zero, 0);
        try {
            if (KanaInstallerJob.IsResultPending(parent)) throw new System.Exception("Enabled main is not modal");
            EnableWindow(parent, false);
            if (!KanaInstallerJob.IsResultPending(parent)) throw new System.Exception("Disabled live main still has a modal result");
            EnableWindow(parent, true);
            Create("BUTTON", parent, 7042);
            Create("STATIC", parent, 7043);
            if (KanaInstallerJob.ButtonId(parent, "OK") != 7042) throw new System.Exception("Private button ID was not discovered");
            Create("BUTTON", parent, 7044);
            bool refused = false;
            try { KanaInstallerJob.ButtonId(parent, "OK"); }
            catch (System.InvalidOperationException) { refused = true; }
            if (!refused) throw new System.Exception("Ambiguous confirmation was accepted");
        } finally { DestroyWindow(parent); }
        if (KanaInstallerJob.IsWindowEnabled(parent)) throw new System.Exception("Destroyed fixture unexpectedly enabled");
        if (KanaInstallerJob.IsResultPending(parent)) throw new System.Exception("Closed installer was mistaken for a pending result");
    }
}
`;
	fs.writeFileSync(
		script,
		`$ErrorActionPreference = 'Stop'\nAdd-Type -TypeDefinition @'\n${native[1]}\n${controls}\n'@\n[KanaButtonFixture]::Run()\n`
	);
	const buttons = spawnSync('powershell.exe', ['-NoProfile', '-NonInteractive', '-File', script], {
		encoding: 'utf8',
		timeout: HANG_BOUND_MS
	});
	assert.equal(buttons.error, undefined, String(buttons.error));
	assert.equal(buttons.status, 0, `${buttons.stdout}\n${buttons.stderr}`);
	// Replay the old predicate against the same destroyed HWND. This must fail
	// for the reported defect, not for a compilation or fixture setup error.
	const stalePredicate = native[1].replace(
		'return IsWindow(main) && !IsWindowEnabled(main);',
		'return !IsWindowEnabled(main);'
	);
	assert.notEqual(
		stalePredicate,
		native[1],
		'the old-predicate mutation must change the native helper'
	);
	fs.writeFileSync(
		script,
		`$ErrorActionPreference = 'Stop'\nAdd-Type -TypeDefinition @'\n${stalePredicate}\n${controls}\n'@\n[KanaButtonFixture]::Run()\n`
	);
	const staleWindow = spawnSync(
		'powershell.exe',
		['-NoProfile', '-NonInteractive', '-File', script],
		{
			encoding: 'utf8',
			timeout: HANG_BOUND_MS
		}
	);
	assert.equal(staleWindow.error, undefined, String(staleWindow.error));
	assert.equal(staleWindow.status, 1, `${staleWindow.stdout}\n${staleWindow.stderr}`);
	assert.match(staleWindow.stderr, /Closed installer was mistaken for a pending result/);
} finally {
	fs.rmSync(scratch, { recursive: true, force: true });
}
console.log(
	'[OK] Kana installation refuses every missing CI prerequisite; native ownership code compiles.'
);
