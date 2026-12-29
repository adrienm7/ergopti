// tools/test/fixtures/windows-replay-runtime.cjs

/**
 * ==============================================================================
 * MODULE: Windows Replay Stand-In Runtime
 * DESCRIPTION:
 * Loads the replay tool with its child processes answered by a planted runtime,
 * for the tests of the replay. Require it before the tool.
 * ==============================================================================
 */

'use strict';

const childProcess = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');

const spawn = childProcess.spawnSync;
let runtime = null;
/** Answers the planted runtime's path, or nothing but real processes when null. */
const setRuntime = (planted) => (runtime = planted);
childProcess.spawnSync = (command, args, options) =>
	runtime && command === runtime.path
		? runtime.answer(args, options)
		: spawn(command, args, options);
const { main } = require('../../ci/windows/windows-test-replay.cjs');
childProcess.spawnSync = spawn;

const tap = (names) =>
	`1..${names.length}\n${names.map((name, index) => `RUNNING ${index + 1}/${names.length} - ${name}\nok ${index + 1} - ${name}\n# duration_ms ${index + 1} 0.125\n`).join('')}# ${names.length} passed, 0 failed.\n`;
/** Runs an action and returns the lines it printed. */
async function printed(action) {
	const lines = [];
	const log = console.log;
	console.log = (line) => lines.push(line);
	try {
		await action();
	} finally {
		console.log = log;
	}
	return lines;
}

/** A runtime that answers the plan of the tracked selection, one name per match. */
function plantedRuntime(
	directory,
	{
		fail = () => false,
		plan = (rows) => rows,
		answered,
		discovery,
		receipt,
		tracked = repoPaths.rel('github', 'ci/ahk-replay/windows-fixes.json')
	} = {}
) {
	const selection = JSON.parse(fs.readFileSync(path.join(repoPaths.REPO_ROOT, tracked), 'utf8'));
	const names = selection.filters.flatMap(({ contains, expected_count }) =>
		Array.from({ length: expected_count }, (_, index) => `${contains} #${index}`)
	);
	const calls = [];
	const file = path.join(directory, 'ahk.exe');
	fs.writeFileSync(file, 'runtime');
	setRuntime({
		path: file,
		answer(args, options) {
			calls.push({ args, options });
			const extra = args.slice(2);
			const results = options.env.ERGOPTI_AHK_RESULTS_FILE;
			if (extra[0] === '--dry-run') {
				const rows = names.map((name) => `core\ta.ahk\t${name}`);
				fs.writeFileSync(extra[1].slice('--dump-plan='.length), `${plan(rows).join('\n')}\n`);
				const listed = `1..${names.length}\n# dry-run - skipping execution.\n`;
				fs.writeFileSync(results, discovery ? discovery(listed) : listed);
			} else {
				const list = fs.readFileSync(extra[0].slice('--list='.length), 'utf8').trim().split('\n');
				if (extra[1] === '--reverse') list.reverse();
				const text = `# OBSERVATION sample units=${list.length}\n${tap(list)}`;
				fs.writeFileSync(results, receipt ? receipt(text, list) : text);
			}
			answered?.(calls.length);
			return { status: fail(extra, calls.length) ? 1 : 0, signal: null, pid: 1 };
		}
	});
	return { file, names, calls, tracked, selection };
}

/** Runs the command; returns its printed lines, its summary and its failure. */
async function replayed(directory, ahk, more = []) {
	const output = fs.mkdtempSync(path.join(directory, 'out-')) + '-evidence';
	let error = null;
	const lines = await printed(async () => {
		try {
			await main(['--ahk', ahk, '--output', output, ...more]);
		} catch (caught) {
			error = caught;
		}
	});
	const file = path.join(output, 'summary.json');
	const summary = fs.existsSync(file) ? JSON.parse(fs.readFileSync(file, 'utf8')) : null;
	return { lines, summary, error, output };
}

module.exports = { plantedRuntime, printed, replayed, setRuntime, tap };
