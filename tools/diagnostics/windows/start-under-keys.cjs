// tools/diagnostics/windows/start-under-keys.cjs

/**
 * ==============================================================================
 * MODULE: A Driver Started Under The Keys
 * DESCRIPTION:
 * Starts a Windows keyboard driver again and again while keys are struck during
 * the whole start, and says for each start whether the driver still lives, serves
 * a hotkey, a tap-hold and its own clock, and leaves no key down.
 *
 * FEATURES & RATIONALE:
 * 1. A black box. The driver is a command line and what comes out of the keyboard,
 *    so the engine that replaces today's one takes the same test unchanged.
 * 2. A start that dies now and then needs many starts. oddsOfMissing says how likely
 *    a run is to have missed a fault that hits a start with a given rate.
 * 3. The instrument is AutoHotkey, whatever the driver is made of
 *    (start-under-keys.ahk, which also says how it aims at the moment that kills).
 * 4. Windows ends a program that reads memory it does not own while it answers a
 *    message (0xC000041D). Wine goes on, and tells it: such a start counts as dead.
 * 5. It takes the keyboard of its session: quit the installed driver first, and run
 *    it on a machine nobody types on.
 *
 * Usage: node start-under-keys.cjs --probes=<file.json> [--starts=20] [--wine] -- <command line of the driver>
 *   The file names the keys to strike and what each must give:
 *   {"hotkey": {"key": "sc01f", "means": 101},
 *    "tapHold": {"key": "sc03a", "tap": 8, "held": 5, "holdMs": 600}}
 *   `means`, `tap` and `held` are character codes: of the hotkey's key, of a lone tap
 *   (which must wait for a second one), and of the hotkey's key under the hold.
 *   ERGOPTI_AHK_EXE names AutoHotkey64.exe when it is not installed by default.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const readline = require('node:readline');
const { spawn } = require('node:child_process');
const {
	DEFAULT_AHK,
	interpreterPath,
	launchCommand
} = require('../../dev/ahk/bench-ahk-keystroke.cjs');

const SCRIPT = path.join(__dirname, 'start-under-keys.ahk');
const DEFAULT_STARTS = 20;
// A loaded machine boots the driver in tens of seconds.
const READY_MS = 60_000;
// What a start may take besides: the answers, the settling and the close.
const AFTER_MS = 30_000;
// Starts the instrument may add before the counted ones.
const WARMUPS = 5;
// What separates the starts in the error output.
const MARK = 'start-under-keys: next start';
const WINE_TELLS_CRASHES = { WINEDEBUG: 'err+all,fixme-all,+seh' };
const CRASH = /code=c0000005/;
const TRACE = /:(?:trace|warn):seh:/;
const TAIL = 2000;

/** How likely `starts` starts are to all miss a fault that hits a start with odds `rate`. */
const oddsOfMissing = (rate, starts) => (1 - rate) ** starts;

/**
 * What a start got wrong.
 * @param {{served_ms: number|null, exit_code: number|null, crashed: boolean, last: number,
 *   answers: {hotkey: boolean, hold: boolean, clock: boolean, down: string[]}|null}} start
 * @returns {string[]} Nothing for a good start.
 */
function faultsOf({ served_ms: servedMs, exit_code: exitCode, crashed, answers, last }) {
	if (crashed) return ['the driver read memory it does not own, which ends a program on Windows'];
	if (exitCode !== null) return [`the driver ended by itself with code ${exitCode}`];
	if (servedMs === null) return [`the driver never served a key; the last character was ${last}`];
	if (!answers) return [];
	return [
		!answers.hotkey && 'its hotkey does not answer',
		!answers.hold && 'its hold does not answer',
		!answers.clock && 'its clock never ended a tap',
		answers.down.length > 0 && `keys stay down: ${answers.down.join(', ')}`
	].filter(Boolean);
}

/**
 * Writes what the instrument reads.
 * @param {string} file
 * @param {Record<string, string|number>} values
 */
function writeRun(file, values) {
	// IniRead drops one pair of quotes around a value, and a command line has its own.
	const lines = Object.entries(values).map(([name, value]) => `${name}='${value}'`);
	fs.writeFileSync(file, ['[run]', ...lines, ''].join('\r\n'));
}

/**
 * Follows the error output: which start crashed, and the last words of the instrument.
 * A crashed driver may repeat its crash for ever, so nothing else is kept.
 * @param {NodeJS.ReadableStream} stream
 * @param {string} crashed The file that tells the instrument to end the start.
 * @returns {{starts: boolean[], tail: string}} Filled as the output comes.
 */
function followErrors(stream, crashed) {
	const said = { starts: [], tail: '' };
	readline.createInterface({ input: stream }).on('line', (line) => {
		const last = said.starts.length - 1;
		if (line === MARK) said.starts.push(false);
		else if (CRASH.test(line) && last >= 0 && !said.starts[last]) {
			said.starts[last] = true;
			fs.writeFileSync(crashed, '');
		} else if (!TRACE.test(line)) said.tail = `${said.tail}${line}\n`.slice(-TAIL);
	});
	return said;
}

/**
 * Starts the driver under the keys.
 * @param {{command: string, folder: string, probes: object, starts: number, probeEvery?: number,
 *   ahk: string, wine: boolean, env?: NodeJS.ProcessEnv, variables?: Record<string, string>}} options
 *   The command line and the folder as Windows reads them, how many starts pass between two
 *   that ask for every answer, and the variables of the driver.
 * @returns {Promise<object[]>} One entry a start, as faultsOf reads it.
 */
async function startUnderKeys({
	command,
	folder,
	probes: { hotkey, tapHold },
	starts,
	probeEvery = 1,
	ahk,
	wine,
	env = {},
	variables = {}
}) {
	const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'start-under-keys-'));
	try {
		const [report, crashed, settings] = ['report.jsonl', 'crashed', 'run.ini'].map((name) =>
			path.join(scratch, name)
		);
		writeRun(settings, {
			...{ command, folder, starts, mark: MARK, probe_every: probeEvery },
			report: interpreterPath(report, wine),
			crashed: interpreterPath(crashed, wine),
			ready_ms: READY_MS,
			lifetime_ms: (WARMUPS + starts) * (READY_MS + AFTER_MS),
			...{ key: scanCode(hotkey.key), means: hotkey.means, hold_key: scanCode(tapHold.key) },
			...{ tap: tapHold.tap, held: tapHold.held, hold_ms: tapHold.holdMs }
		});
		const all = { ...variables, START_UNDER_KEYS_RUN: interpreterPath(settings, wine) };
		const run = launchCommand({ ahk, wrapper: SCRIPT, scratch, wine }, all);
		const child = spawn(run.command, run.args, {
			env: { ...process.env, ...env, ...all, ...(wine ? WINE_TELLS_CRASHES : {}) },
			stdio: ['ignore', 'inherit', 'pipe']
		});
		const said = followErrors(child.stderr, crashed);
		const status = await new Promise((resolve, reject) =>
			child.once('close', resolve).once('error', reject)
		);
		const lines = fs.existsSync(report) ? fs.readFileSync(report, 'utf8').trim().split('\n') : [];
		if (status !== 0 || lines.length !== starts)
			throw new Error(
				`the instrument ended with ${status} after ${lines.length} of ${starts} starts:\n${said.tail}`
			);
		return lines.map((line, index) => ({ ...JSON.parse(line), crashed: said.starts[index] }));
	} finally {
		// Delete only the exact fresh mkdtemp tree owned by this invocation.
		fs.rmSync(scratch, { recursive: true, force: true });
	}
}

/** The number of a scan code written as AutoHotkey does, sc01f. */
const scanCode = (key) => Number.parseInt(key.slice('sc'.length), 16);

/**
 * Reads the command line.
 * @param {string[]} args The arguments after the script name.
 * @returns {{probes: string, starts: number, wine: boolean, command: string}}
 */
function parseArgs(args) {
	const split = args.indexOf('--');
	const options = { starts: DEFAULT_STARTS, wine: false, probes: '' };
	for (const arg of split < 0 ? args : args.slice(0, split)) {
		const [, name, value] = /^--(probes|starts)=(.+)$/.exec(arg) || [];
		if (name) options[name] = name === 'starts' ? Number(value) : value;
		else if (arg === '--wine') options.wine = true;
		else throw new Error(`unknown argument: ${arg}`);
	}
	const command = split < 0 ? '' : args.slice(split + 1).join(' ');
	if (!command || !options.probes || !Number.isInteger(options.starts) || options.starts < 1)
		throw new Error(
			`Usage: --probes=<file.json> [--starts=${DEFAULT_STARTS}] [--wine] -- <command line of the driver>`
		);
	return { ...options, command };
}

async function main() {
	const { probes, starts, wine, command } = parseArgs(process.argv.slice(2));
	if (!wine && process.platform !== 'win32')
		throw new Error('This check requires Windows, or Wine with --wine.');
	const results = await startUnderKeys({
		...{ command, starts, wine },
		folder: interpreterPath(process.cwd(), wine),
		probes: JSON.parse(fs.readFileSync(probes, 'utf8')),
		ahk: process.env.ERGOPTI_AHK_EXE || DEFAULT_AHK
	});
	const bad = results.map(faultsOf).filter((faults) => faults.length > 0);
	bad.forEach((faults) => console.log(faults.join('; ')));
	console.log(`${bad.length} of ${starts} starts went wrong.`);
	if (bad.length > 0) process.exitCode = 1;
}

// What to ask the Ergopti driver from outside. The key of S gives I under the emulation,
// and Ctrl+I under the hold of CapsLock.
const PROBES = require('./start-under-keys-ergopti.json');

module.exports = { PROBES, faultsOf, oddsOfMissing, parseArgs, startUnderKeys };

if (require.main === module) {
	main().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
}
