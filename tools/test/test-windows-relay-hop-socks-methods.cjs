// tools/test/test-windows-relay-hop-socks-methods.cjs

/**
 * ==============================================================================
 * MODULE: Relay Hop SOCKS Method Negotiation Test
 * DESCRIPTION:
 * Builds the real ergopti_relay_hop.cs and replays RFC 1928 method negotiation
 * against it ({tools.test}/fixtures/relay-hop-socks-methods.ps1): the hop offers
 * "no authentication", plus the RFC 1929 username method only when it holds
 * credentials, and goes on only with a method it offered. A proxy that picks
 * the username method of a hop without credentials, an unoffered method or
 * 0xFF gets no further frame, and the client gets 502.
 * The hop is a .NET Framework assembly of the Windows driver: macOS and Linux
 * have no hop to run, so the check runs on Windows only.
 * ==============================================================================
 */

'use strict';

const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const ScriptAssembly = require('./lib/script-assembly.cjs');

const FIXTURE = path.join(__dirname, 'fixtures', 'relay-hop-socks-methods.ps1');
const ESTABLISHED = 'HTTP/1.1 200 Connection established';
const REFUSED = 'HTTP/1.1 502 Bad Gateway';

// answer, credentials, offered methods, what the peer received next, status.
const EXPECTED = [
	[0, false, '5:0', 'request', ESTABLISHED],
	[2, false, '5:0', 'closed', REFUSED],
	[255, false, '5:0', 'closed', REFUSED],
	[0, true, '5:0,2', 'request', ESTABLISHED],
	[1, true, '5:0,2', 'closed', REFUSED],
	[2, true, '5:0,2', 'username,request', ESTABLISHED],
	[3, true, '5:0,2', 'closed', REFUSED],
	[255, true, '5:0,2', 'closed', REFUSED],
	[2, true, '5:0,2', 'closed', REFUSED]
];

if (process.platform !== 'win32') {
	console.log('SKIP: the relay hop is a Windows .NET Framework assembly; no other OS runs it.');
	process.exit(0);
}

const work = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-relay-hop-methods-'));
try {
	const hop = ScriptAssembly.buildAssembly('ergopti_relay_hop.dll', work);
	const run = spawnSync(
		path.join(process.env.SystemRoot, 'System32/WindowsPowerShell/v1.0/powershell.exe'),
		[
			'-NoProfile',
			'-NonInteractive',
			'-ExecutionPolicy',
			'Bypass',
			'-File',
			FIXTURE,
			'-HopPath',
			hop
		],
		{ encoding: 'utf8', timeout: HANG_BOUND_MS, windowsHide: true }
	);
	assert.ifError(run.error);
	assert.equal(run.status, 0, `${run.stdout}${run.stderr}`);
	const cases = run.stdout
		.split(/\r?\n/)
		.filter((line) => line.startsWith('{'))
		.map((line) => JSON.parse(line));
	assert.deepEqual(
		cases.map((item) => [item.answer, item.credentials, item.offered, item.next, item.status]),
		EXPECTED,
		run.stdout
	);
} finally {
	fs.rmSync(work, { recursive: true, force: true });
}

console.log('[OK] the relay hop goes on only with a SOCKS method it offered.');
