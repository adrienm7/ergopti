// tools/maintainer/windows-live-checks.cjs

/**
 * ==============================================================================
 * MODULE: Windows Live Checks
 * DESCRIPTION:
 * Runs the "To confirm on the Windows PC" lines of TODO-tests-windows.md
 * that need a real driver, against a real Ergoptia.ahk booted from the
 * working tree in an isolated profile (the startup smoke's: LOCALAPPDATA and
 * ERGOPTI_STARTUP_SMOKE_DIR name a scratch folder). The driver serves the
 * commands of apps/ergoptia/src/windows/tests/live/ (see live_harness.ahk);
 * this tool writes them, judges what comes back, reads the configuration and
 * logs the driver wrote, and prints one verdict per check: pass, fail, or not
 * executed with the reason. Run it on the maintainer's PC:
 *
 *   node tools/maintainer/windows-live-checks.cjs [--list] [--only a,b] [--keep] [--strict]
 *
 * FEATURES & RATIONALE:
 * 1. Never touches the maintainer's driver or profile. It starts a private
 *    driver under a wrapper of its own, and every process it started, the
 *    successor of a reload included, is stopped before it returns.
 * 2. Says which other AutoHotkey scripts were running: AutoHotkey's SendInput
 *    falls back to SendEvent while another script holds a keyboard hook, so a
 *    measurement is only meaningful next to that list.
 * 3. Not a test-*.cjs gate: it needs a desktop session. The complete CI runs it
 *    on a hosted one with --strict, where a check that could not judge is red:
 *    nobody reads « not executed » there.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const {
	LiveSession,
	otherDriverPids,
	removeScratch
} = require('./windows-live-checks-session.cjs');
const { CHECKS } = require('./windows-live-checks-list.cjs');

const AHK_CANDIDATES = [
	'C:\\Program Files\\AutoHotkey\\v2\\AutoHotkey64.exe',
	'C:\\Program Files\\AutoHotkey\\v2\\AutoHotkey.exe',
	'C:\\Program Files (x86)\\AutoHotkey\\v2\\AutoHotkey.exe'
];

/**
 * Names the AutoHotkey scripts running on this PC, for the report.
 * @returns {string[]} One "pid script" entry per process.
 */
function runningAutoHotkeyScripts() {
	const script =
		'Get-CimInstance Win32_Process -Filter "Name like \'AutoHotkey%\'" | ForEach-Object { "$($_.ProcessId)`t$($_.CommandLine)" }';
	const out = spawnSync('powershell.exe', ['-NoProfile', '-Command', script], {
		encoding: 'utf8',
		windowsHide: true
	});
	return out.stdout
		.split(/\r?\n/)
		.filter(Boolean)
		.map((line) => {
			const [pid, command] = line.split('\t');
			const match = /([^\\"\s]+\.ahk)/i.exec(command || '');
			return `${pid} ${match ? match[1] : command}`;
		});
}

/**
 * The driver sources some commits changed, as they were before the earliest of
 * them to touch each file: the way to show that a check fails without the fixes
 * it guards. Tests are not part of the driver.
 * @param {string} commits Comma-separated commits that changed driver files.
 * @returns {Object<string, string|null>} Path under windows/ to old content (null when new).
 */
function driverSourcesBefore(commits) {
	const prefix = `${repoPaths.rel('ergoptia.windows')}/`;
	const git = (...gitArgs) => {
		const answer = spawnSync('git', gitArgs, {
			cwd: repoPaths.REPO_ROOT,
			encoding: 'utf8',
			maxBuffer: 1 << 28
		});
		// A cut answer can still read as status 0, and a source left out would boot with its fix.
		if (answer.error || answer.status !== 0)
			throw new Error(`git ${gitArgs.join(' ')} failed: ${answer.error?.message ?? answer.stderr}`);
		return answer.stdout;
	};
	const lines = (text) => text.split(/\r?\n/).filter(Boolean);
	const sources = {};
	for (const commit of lines(
		git('log', '--no-walk', '--reverse', '--format=%H', ...commits.split(','))
	)) {
		const changes = lines(git('diff-tree', '--no-commit-id', '--name-status', '-r', commit));
		for (const [state, name] of changes.map((line) => line.split('\t'))) {
			if (!name.startsWith(prefix) || name.startsWith(prefix + 'tests/')) continue;
			const key = name.slice(prefix.length);
			if (key in sources) continue;
			sources[key] = state === 'A' ? null : git('show', `${commit}^:${name}`);
		}
	}
	if (Object.keys(sources).length === 0) throw new Error(`${commits} changed no driver source`);
	return sources;
}

/**
 * Formats the verdict table.
 * @param {{id: string, state: string, detail: string}[]} results Verdicts.
 * @returns {string}
 */
function table(results) {
	const width = Math.max(...results.map((r) => r.id.length));
	return results.map((r) => `${r.state.padEnd(12)} ${r.id.padEnd(width)}  ${r.detail}`).join('\n');
}

/**
 * Entry point: runs the selected checks.
 * @returns {Promise<number>} Exit code: 0 all pass, 1 a check failed, 2 not runnable.
 */
async function main() {
	if (process.platform !== 'win32') {
		console.log('Windows live checks: not executed, this is not Windows.');
		return 2;
	}
	const args = process.argv.slice(2);
	if (args.includes('--list')) {
		for (const check of CHECKS) console.log(`${check.id}  ${check.title}`);
		return 0;
	}
	const revertIndex = args.indexOf('--without-fix-of');
	const overlay = revertIndex >= 0 ? driverSourcesBefore(args[revertIndex + 1]) : {};
	const onlyIndex = args.indexOf('--only');
	const only = onlyIndex >= 0 ? args[onlyIndex + 1].split(',') : null;
	const ahk = process.env.ERGOPTI_AHK_EXE || AHK_CANDIDATES.find((c) => fs.existsSync(c));
	if (!ahk) {
		console.log('Windows live checks: not executed, AutoHotkey v2 is not installed.');
		return 2;
	}
	const selected = CHECKS.filter((check) => !only || only.includes(check.id));
	if (selected.length === 0) {
		console.error('No check matches --only.');
		return 2;
	}
	// The long spelling of a TEMP given as a short one (RUNNER~1): the driver writes
	// long paths in its logs, with the user's folder as « ~ ».
	const scratch = fs.realpathSync.native(fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-live-')));
	const others = runningAutoHotkeyScripts();
	console.log(`Other AutoHotkey processes during this run (${others.length}):`);
	for (const line of others) console.log(`  ${line}`);
	const results = [];
	const sessions = [];
	try {
		for (const check of selected) {
			const started = Date.now();
			const context = {
				ahk,
				scratch,
				/**
				 * A check that types real keys asks whether another driver
				 * shares the desktop: its hooks see the same keys and expand or remap
				 * them too, so the screen would hold the work of two drivers.
				 * @returns {string|null} The reason to skip, or null when the desktop is quiet.
				 */
				otherDriverReason: () => {
					const drivers = otherDriverPids(scratch);
					return drivers.length === 0
						? null
						: `another driver runs on this desktop (pid ${drivers.join(', ')}) and a session beside it stays paused; close it to run this check`;
				},
				/** The pids of the other drivers. */
				otherDriverPids: () => otherDriverPids(scratch),
				newSession: (name) => {
					const session = new LiveSession(ahk, scratch, `${check.id}-${name}`, overlay);
					sessions.push(session);
					return session;
				}
			};
			let verdict;
			try {
				verdict = await check.run(context);
			} catch (error) {
				verdict = { state: 'FAIL', detail: String(error.message || error).split('\n')[0] };
			}
			results.push({
				id: check.id,
				...verdict,
				seconds: ((Date.now() - started) / 1000).toFixed(1)
			});
			console.log(`${verdict.state.padEnd(12)} ${check.id}  ${verdict.detail}`);
			for (const session of sessions.splice(0)) {
				await session.stop();
				session.release();
			}
		}
	} finally {
		for (const session of sessions) {
			await session.stop();
			session.release();
		}
		if (!args.includes('--keep')) {
			removeScratch(scratch);
		} else console.log(`Scratch kept at ${scratch}`);
	}
	console.log(`\n${table(results)}`);
	fs.writeFileSync(
		path.join(os.tmpdir(), 'ergopti-live-checks-report.json'),
		JSON.stringify({ others, results }, null, 2)
	);
	const red = args.includes('--strict') ? (r) => r.state !== 'PASS' : (r) => r.state === 'FAIL';
	return results.some(red) ? 1 : 0;
}

if (require.main === module) {
	main().then(
		(code) => {
			process.exitCode = code;
		},
		(error) => {
			console.error(error);
			process.exitCode = 2;
		}
	);
}
