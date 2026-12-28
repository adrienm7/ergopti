// tools/test/test-managed-worker-steps.cjs

/**
 * ==============================================================================
 * TEST MODULE: Steps A Managed Network Worker Notes
 * DESCRIPTION:
 * On 2026-12-27 the worker of one AI request did nothing for its 30 seconds on a hosted
 * Windows (run 52097641682). Its parent ended it, and nothing said where it had stopped.
 * The worker now notes each step with its time. The real script runs here in PowerShell
 * over a played transport and a played route, since WinHTTP exists on Windows alone.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawn } = require('node:child_process');
const repoPaths = require('#paths');
const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');

const WORKER = 'ergopti_managed_http_worker.ps1';
const SECRET = 'private-word';
const ROUTE = `
function Get-ErgoptiNetworkPolicy { return @{ selected_proxy_bypass = 'environment'; environment_bypass_precedence = @() } }
function Get-ErgoptiDestination { param($Url) return [Uri]::new($Url) }
function Test-ErgoptiEnvironmentBypass { return $false }
function Resolve-ErgoptiNativeNetworkRoutes {
	return @{ Ok = $true; CleanupDebt = $false; MaxRoutes = 1; MaxRedirects = 0;
		Routes = @(@{ Kind = 'direct'; Endpoint = ''; Authentication = 'none' }) }
}`;
const TRANSPORT = `
function New-ErgoptiWinHttpAttemptEngine {
	return New-Module -AsCustomObject -ScriptBlock {
		function GetRemainingBudget { return 1000 }
		function ChildQuiesced { return $true }
		function ObserveCapability { return @{ sspi = $true; tls_backend = 'schannel' } }
		function InvokeRoute { return @{ completed = $true; proxy_answered = $false; status = 200 } }
	}
}`;

/** Runs the worker in a folder of its own and gives it its request once it asks for it. */
function run(folder, { noted }) {
	const file = (name) => path.join(folder, name);
	fs.copyFileSync(path.join(repoPaths.abs('ergoptia.windows'), 'vendor', WORKER), file(WORKER));
	fs.writeFileSync(file('route.ps1'), ROUTE);
	fs.writeFileSync(file('ergopti_winhttp_transport.ps1'), TRANSPORT);
	const input = {
		schema_version: 1,
		budget_ms: 1000,
		started_tick: 0,
		deadline_ms: 1000,
		url: `http://${SECRET}.invalid/`,
		method: 'POST',
		body: '',
		headers: [],
		request_id: '1_1',
		response_path: file('response'),
		header_path: file('headers'),
		policy_path: file('policy'),
		defaults_path: file('defaults'),
		route_path: file('route.ps1'),
		max_response_bytes: 1,
		max_header_bytes: 1,
		connect_timeout_ms: 1,
		revocation_best_effort: false,
		...(noted && { progress_path: file('progress.txt') })
	};
	fs.writeFileSync(file('request.json'), JSON.stringify(input));
	const args = [
		'-NoProfile',
		'-NonInteractive',
		'-File',
		file(WORKER),
		'-InputPath',
		file('request.json')
	];
	return new Promise((resolve, reject) => {
		const child = spawn('pwsh', args, { timeout: HANG_BOUND_MS });
		let output = '';
		for (const stream of [child.stdout, child.stderr])
			stream.on('data', (chunk) => (output += chunk));
		const asked = setInterval(() => {
			if (!fs.existsSync(file('admission.json'))) return;
			clearInterval(asked);
			const answer = { schema_version: 1, request_id: '1_1', body: SECRET, headers: [] };
			fs.writeFileSync(file('transport.pending'), JSON.stringify(answer));
			fs.renameSync(file('transport.pending'), file('transport.json'));
		}, 10);
		child.on('error', reject);
		child.on('close', () => {
			clearInterval(asked);
			resolve(output);
		});
	});
}

async function main() {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'managed-worker-steps-'));
	try {
		const folders = ['noted', 'silent'].map((name) => path.join(root, name));
		for (const folder of folders) fs.mkdirSync(folder);
		const output = await run(folders[0], { noted: true });
		assert.equal(JSON.parse(output).ok, true, output);
		const text = fs.readFileSync(path.join(folders[0], 'progress.txt'), 'utf8');
		assert.match(text, /^(?:[a-z_]+ \d\d:\d\d:\d\d\.\d{3}\n)+$/, 'fixed words and times only');
		assert.ok(!text.includes(SECRET));
		assert.deepEqual(
			text.match(/^[a-z_]+/gm),
			[
				'started',
				'loaded',
				// The route is asked again after each wait: a setting may have changed.
				'route_found',
				'route_found',
				'waits_for_request',
				'request_read',
				'route_found'
			],
			'the last line is the step that did not end'
		);
		assert.equal(
			JSON.parse(await run(folders[1], { noted: false })).ok,
			true,
			'a caller without the file'
		);
		assert.ok(!fs.existsSync(path.join(folders[1], 'progress.txt')));
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
	console.log('[OK] A managed network worker notes each of its steps.');
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
