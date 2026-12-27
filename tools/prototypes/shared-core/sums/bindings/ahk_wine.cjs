// tools/prototypes/shared-core/sums/bindings/ahk_wine.cjs

/**
 * ==============================================================================
 * MODULE: Sums core under Wine (Windows driver path on a Linux host)
 * DESCRIPTION:
 * Runs ahk_dllcall.ahk with the pinned AutoHotkey in a disposable Wine desktop
 * of the repository's wine-host, and fails when the script fails.
 *
 * USAGE: node ahk_wine.cjs <ahk_dllcall.ahk> <ergopti_core.dll> <sum_vectors.json> <report file>
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const wine = require(path.join(__dirname, '..', '..', '..', '..', 'test', 'lib', 'wine-host.cjs'));

const TIMEOUT_MS = 120000;
const [script, dll, vectors, report] = process.argv.slice(2).map((file) => path.resolve(file));
const session = wine.openSession(1);
try {
	const run = spawnSync(
		'wine',
		[
			session.ahk,
			'/ErrorStdOut',
			wine.windowsPath(script),
			...[dll, vectors, report].map(wine.windowsPath)
		],
		{ env: session.desktops[0].env, encoding: 'utf8', timeout: TIMEOUT_MS }
	);
	if (run.status !== 0 || !fs.existsSync(report)) {
		process.stderr.write(run.stdout || '');
		throw new Error(`AutoHotkey ended with ${run.status ?? run.signal}`);
	}
} finally {
	session.dispose();
}
