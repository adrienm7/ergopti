// tools/test/lib/windows-collector-copy.cjs

/**
 * ==============================================================================
 * MODULE: Windows Collector Copy
 * DESCRIPTION:
 * What lets the Windows field report collector run on another OS in its check:
 * a private copy without the platform guard and blind to the host's processes.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawn } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const GUARD =
	"if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) { Fail 'This collector runs on Windows only.' }\n";
// The candidates of a phase. A driver that Wine runs on this host is one of
// them, and the collector then asks WMI, which only Windows has.
const HOST_INSTANCES =
	"@(Get-Process -Name $Identifiers.app.name, 'AutoHotkey*' -ErrorAction SilentlyContinue)\n";

/** The private copy another OS runs: no platform guard, none of the host's processes. */
function offWindows(script) {
	assert.equal(script.split(HOST_INSTANCES).length, 2, 'the candidates are read in one place');
	return script.replace(GUARD, '').replace(HOST_INSTANCES, '@()\n');
}

/**
 * Keeps a process of AutoHotkey's name alive, as a Wine run beside this check does.
 * @returns {() => void} Ends it.
 */
function startNamesake() {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-namesake-'));
	const program = path.join(folder, 'AutoHotkey64');
	fs.copyFileSync(process.execPath, program);
	fs.chmodSync(program, 0o755);
	const child = spawn(program, ['-e', 'setInterval(() => {}, 1000)'], { stdio: 'ignore' });
	return () => {
		child.kill();
		fs.rmSync(folder, { recursive: true, force: true });
	};
}

module.exports = { GUARD, offWindows, startNamesake };
