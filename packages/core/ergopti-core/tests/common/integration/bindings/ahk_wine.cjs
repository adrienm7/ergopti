// packages/core/ergopti-core/tests/common/integration/bindings/ahk_wine.cjs

/**
 * ==============================================================================
 * MODULE: Sums core under Wine (Windows driver path on a Linux host)
 * DESCRIPTION:
 * Runs ahk_dllcall.ahk with the pinned AutoHotkey in a disposable Wine desktop
 * of the repository's wine-host, behind a wrapper that includes the driver's
 * JSON codec and the core's Windows adapter, and fails when the script fails.
 *
 * USAGE: node ahk_wine.cjs <ahk_dllcall.ahk> <ergopti_core.dll> <sum_vectors.json> <report file>
 *          <the repository's wine-host.cjs> <the Windows driver's json.ahk>
 * (run-bindings.sh passes the last two from the paths manifest).
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const ADAPTER = path.join(__dirname, '..', '..', '..', '..', 'src', 'windows', 'index.ahk');
const TIMEOUT_MS = 120000;
/** AutoHotkey source keeps its UTF-8 byte order mark. */
const BOM = '\uFEFF';

const [script, dll, vectors, report, wineHost, JSON_CODEC] = process.argv
	.slice(2)
	.map((file) => path.resolve(file));
const wine = require(wineHost);
const session = wine.openSession(1);
try {
	const wrapper = path.join(session.root, 'sums_wrapper.ahk');
	fs.writeFileSync(
		wrapper,
		`${BOM}#Requires AutoHotkey v2.0\n#Include ${wine.windowsPath(JSON_CODEC)}\n#Include ${wine.windowsPath(ADAPTER)}\n#Include ${wine.windowsPath(script)}\n`
	);
	const run = spawnSync(
		'wine',
		[
			session.ahk,
			'/ErrorStdOut',
			wine.windowsPath(wrapper),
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
