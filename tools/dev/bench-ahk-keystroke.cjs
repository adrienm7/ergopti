// tools/dev/bench-ahk-keystroke.cjs

/**
 * ==============================================================================
 * MODULE: Isolated AutoHotkey Keystroke Benchmark
 * DESCRIPTION:
 * Boots the real Windows driver in a private copy, with every hotstring family
 * and the metrics on, then feeds a French and English text to the production
 * callbacks of a keystroke and prints the median, p95, p99 and maximum of each.
 *
 * FEATURES & RATIONALE:
 * 1. Real driver, no stub: the registry, the buffers, the metrics capture and
 *    the window in front are the ones a user types with. The keyboard hook's own
 *    round trip is not in the figures: the callbacks are called directly.
 * 2. Nothing of the user's: the configuration is the shipped template with its
 *    switches turned on, in a temporary folder that is deleted afterwards.
 * 3. Report only: a hosted runner's load moves these times by a factor of two,
 *    so no threshold fails here. The gates are operation counts, in the suites.
 * 4. Runs under Wine too (--wine), where native calls are far slower than on
 *    Windows: those figures compare only with other Wine figures.
 *
 * Usage: npm run bench:ahk-keystroke -- [--rounds=4] [--wine]
 *   Quit the installed driver first: its own keyboard hook would answer the expansions.
 *   ERGOPTI_AHK_EXE names AutoHotkey64.exe when it is not installed by default.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');
const { app } = require('../lib/identifiers.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const ConfigKeys = require('../lib/_generated/config_keys.cjs');
const { benchmarkFixturePaths } = require('./bench-ahk-startup.cjs');
const {
	createStartupCodeFixture,
	prepareStartupPersonalInclude,
	STARTUP_SCRATCH_REMOVAL
} = require('../test/lib/ahk-startup-fixture.cjs');

const WINDOWS = repoPaths.abs('ergoptia.windows');
const BODY = path.join(WINDOWS, 'tests/fixtures/core/keystroke_benchmark_body.ahk');
const DEFAULT_AHK = 'C:/Program Files/AutoHotkey/v2/AutoHotkey64.exe';
const DEFAULT_ROUNDS = 4;
const MAX_ROUNDS = 50;
// The smoke deadline of the driver ends a stuck boot before this does.
const CHILD_TIMEOUT_MS = 180_000;

// Wine has no Windows PowerShell: the start check waits for it forever, in a timer
// that interrupts the boot. No keystroke crosses it.
const POWERSHELL_CHECK = 'SetTimer(ShellRunner_CheckWinPsAtStart, -1)';

// The switches a benchmark turns on: what a keystroke crosses. The AI stays off,
// since it would start a model server.
const CATEGORIES = ConfigKeys.KEY.CATEGORY_ENABLED;
const BENCHED_SECTIONS = new RegExp(`^(${CATEGORIES}|hotstrings|metrics)(\\.|$)`);

/**
 * Reads the command line.
 * @param {string[]} args The arguments after the script name.
 * @returns {{rounds: number, wine: boolean}}
 */
function parseArgs(args) {
	const roundsArg = args.find((arg) => arg.startsWith('--rounds='));
	if (args.some((arg) => arg !== roundsArg && arg !== '--wine'))
		throw new Error(`Usage: [--rounds=${DEFAULT_ROUNDS}] [--wine]`);
	const rounds = roundsArg ? Number(roundsArg.slice('--rounds='.length)) : DEFAULT_ROUNDS;
	if (!Number.isInteger(rounds) || rounds < 1 || rounds > MAX_ROUNDS)
		throw new Error(`--rounds must be an integer from 1 to ${MAX_ROUNDS}.`);
	return { rounds, wine: args.includes('--wine') };
}

/**
 * The shipped configuration with every switch a keystroke crosses turned on.
 * @param {string} template The text of _generated/config_template.toml.
 * @returns {string}
 */
function benchmarkConfig(template) {
	let section = '';
	return template
		.replace(/^\uFEFF/, '')
		.split('\n')
		.map((line) => {
			const header = /^\[([^\]]+)\]/.exec(line);
			if (header) section = header[1];
			const isSwitch = section === CATEGORIES ? /^\w+ = false/ : /^(enabled|\w+_enabled) = false/;
			return BENCHED_SECTIONS.test(section) && isSwitch.test(line)
				? line.replace('= false', '= true')
				: line;
		})
		.join('\n');
}

/**
 * How the interpreter sees a path of this machine.
 * @param {string} file An absolute path.
 * @param {boolean} wine Whether AutoHotkey runs under Wine.
 * @returns {string}
 */
function interpreterPath(file, wine) {
	return wine ? `Z:${file.replace(/\//g, '\\')}` : file;
}

/**
 * Writes the private configuration the driver boots with, and the file that
 * names its folder.
 * @param {string} fixture The driver's private application-data folder.
 * @param {boolean} wine Whether AutoHotkey runs under Wine.
 * @returns {string} The configuration folder as the interpreter sees it.
 */
function writeConfiguration(fixture, wine) {
	const config = path.join(fixture, 'config');
	fs.mkdirSync(path.join(config, 'autohotkey'), { recursive: true });
	const template = path.join(WINDOWS, '_generated', 'config_template.toml');
	fs.writeFileSync(
		path.join(config, 'autohotkey', 'config.toml'),
		benchmarkConfig(fs.readFileSync(template, 'utf8'))
	);
	const { pathsFile } = benchmarkFixturePaths(fixture);
	fs.mkdirSync(path.dirname(pathsFile), { recursive: true });
	const configSeen = interpreterPath(config, wine).replace(/\\/g, '/');
	fs.writeFileSync(pathsFile, `ConfigDirPath = "${configSeen}"\n`);
	return configSeen;
}

/**
 * Leaves out of the private copy a start that Wine cannot answer.
 * @param {string} windows The private copy of the driver.
 * @param {string} statement The statement, once in its file.
 * @param {string} [file] The file, below the driver; its entry by default.
 */
function removeStart(windows, statement, file = app.ahk) {
	const entry = path.join(windows, file);
	const source = fs.readFileSync(entry, 'utf8');
	if (source.split(statement).length !== 2)
		throw new Error(`« ${statement} » starts elsewhere now; this seam must follow.`);
	fs.writeFileSync(entry, source.replace(statement, ''));
}

/**
 * Writes the script that boots the driver and runs the benchmark in it.
 * @param {string} windows The private copy of the driver.
 * @returns {string} The script's path.
 */
function writeWrapper(windows) {
	const wrapper = path.join(windows, `.ergopti_keystroke_benchmark_${process.pid}.ahk`);
	fs.writeFileSync(
		wrapper,
		`\uFEFF#Requires AutoHotkey v2.0+\n_DriverStartupSmokeInspect := _KeystrokeBenchmark\n#Include ${app.ahk}\n` +
			fs.readFileSync(BODY, 'utf8').replace(/^\uFEFF/, '')
	);
	return wrapper;
}

/**
 * The command that starts the interpreter on the benchmark.
 * @param {{ahk: string, wrapper?: string, scratch: string, wine: boolean}} run A compiled
 *   script is its own interpreter and has no wrapper.
 * @param {Record<string, string>} variables The environment of the driver.
 * @returns {{command: string, args: string[]}}
 */
function launchCommand({ ahk, wrapper, scratch, wine }, variables) {
	if (!wine) return { command: ahk, args: ['/ErrorStdOut', wrapper].filter(Boolean) };
	// Wine sets LOCALAPPDATA itself in every process it starts from Unix, so a
	// command file inside Windows overrides it.
	const batch = path.join(scratch, 'run.bat');
	const lines = Object.entries(variables).map(([name, value]) => `set ${name}=${value}`);
	const script = wrapper ? ` "${interpreterPath(wrapper, wine)}"` : '';
	lines.push(`"${interpreterPath(path.resolve(ahk), wine)}" /ErrorStdOut${script}`);
	fs.writeFileSync(batch, ['@echo off', ...lines, 'exit %ERRORLEVEL%', ''].join('\r\n'));
	return { command: 'wine', args: ['cmd', '/c', interpreterPath(batch, wine)] };
}

/**
 * Boots the private driver, waits for the benchmark and returns its report.
 * @param {{ahk: string, windows: string, scratch: string, rounds: number, wine: boolean}} run
 * @returns {string} One JSON object per line.
 */
function runBenchmark({ ahk, windows, scratch, rounds, wine }) {
	const fixture = path.join(scratch, 'fixture');
	prepareStartupPersonalInclude(windows, writeConfiguration(fixture, wine));
	const wrapper = writeWrapper(windows);
	if (wine) removeStart(windows, POWERSHELL_CHECK);
	const report = path.join(fixture, 'keystrokes.jsonl');
	const root = interpreterPath(fixture, wine);
	const variables = {
		LOCALAPPDATA: root,
		ERGOPTI_STARTUP_SMOKE_DIR: root,
		// A quarantined boot is suspended, and a suspended driver answers no key.
		// The driver itself still refuses to start beside a resident one.
		ERGOPTI_STARTUP_SMOKE_LIVE_INPUT: '1',
		ERGOPTI_KEYSTROKE_REPORT: interpreterPath(report, wine),
		ERGOPTI_KEYSTROKE_ROUNDS: String(rounds)
	};
	const { command, args } = launchCommand({ ahk, wrapper, scratch, wine }, variables);
	const child = spawnSync(command, args, {
		cwd: windows,
		windowsHide: true,
		encoding: 'utf8',
		timeout: CHILD_TIMEOUT_MS,
		env: { ...process.env, ...variables }
	});
	if (child.error || child.status !== 0 || !fs.existsSync(report))
		throw new Error(
			`The driver did not finish the benchmark (exit=${child.status}): ` +
				`${child.error?.message || child.stderr || child.stdout || 'no report was written'}`
		);
	return fs.readFileSync(report, 'utf8');
}

async function main() {
	const { rounds, wine } = parseArgs(process.argv.slice(2));
	if (!wine && process.platform !== 'win32')
		throw new Error('This benchmark requires Windows, or Wine with --wine.');
	const ahk = process.env.ERGOPTI_AHK_EXE || DEFAULT_AHK;
	if (!fs.existsSync(ahk)) throw new Error('AutoHotkey v2 is missing; set ERGOPTI_AHK_EXE.');
	const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-keystroke-benchmark-'));
	const code = createStartupCodeFixture(path.join(scratch, 'code'), WINDOWS);
	try {
		process.stdout.write(runBenchmark({ ahk, windows: code.windows, scratch, rounds, wine }));
	} finally {
		code.close();
		// Delete only the exact fresh mkdtemp tree owned by this invocation.
		// The driver's UIA worker leaves up to 250 ms after it and holds its folder until
		// then. Only the asynchronous removal retries a busy nested folder.
		await fs.promises.rm(scratch, STARTUP_SCRATCH_REMOVAL);
	}
}

if (require.main === module) {
	main().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
}

module.exports = {
	DEFAULT_AHK,
	benchmarkConfig,
	interpreterPath,
	launchCommand,
	parseArgs,
	POWERSHELL_CHECK,
	removeStart,
	writeConfiguration
};
