// tools/test/test-ahk-home-row-live.cjs

/**
 * ==============================================================================
 * MODULE: The Home Row Of The Real Windows Driver
 * DESCRIPTION:
 * Boots the real driver under Wine with the home row modifiers on, types timed
 * streams into a window of another process and compares the characters that
 * arrive with what each stream means.
 *
 * FEATURES & RATIONALE:
 * 1. The corpus pins what the machine decides. Only the driver says whether a
 *    letter held back and sent again meets the layout emulation, and whether a
 *    modifier pressed after it stays off it: a Shift one thread too early made
 *    « fU » of « Fu ».
 * 2. Both ways a letter is typed: the system's own layout, and the emulation,
 *    whose hotkeys type each letter in a thread of their own.
 * 3. A stream is also typed with the home row off: what is plain typing must come
 *    out the same.
 * 4. The letter struck as a Shift goes up is typed many times over: it met the Shift
 *    once in some tens of tries, and a single try hid it.
 * 5. The driver reads the time each stream is written with (sharedClock): on the
 *    machine's, a loaded host stretched the 60 ms before a repeat past the quick tap,
 *    and « ff » was then the right answer to what was really typed.
 * 6. Each driver has a Windows desktop of its own: one that reloaded itself keeps
 *    the single-owner lock, and the next would refuse to start.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawn } = require('node:child_process');
const { app } = require('../lib/product/identifiers.cjs');
const { createDriver } = require('../dev/ahk/bench-ahk-reload.cjs');
const { benchmarkFixturePaths } = require('../dev/ahk/bench-ahk-startup.cjs');
const {
	interpreterPath,
	launchCommand,
	removeStart
} = require('../dev/ahk/bench-ahk-keystroke.cjs');
const { STARTUP_SCRATCH_REMOVAL } = require('./lib/ahk-startup-fixture.cjs');
const { reportNotExecuted } = require('./lib/host-capabilities.cjs');
const wine = require('./lib/wine-host.cjs');

const LABEL = 'the home row of the real Windows driver';
const TRAY_ICON = '\n\t\tA_IconHidden := false';
// A loaded machine boots the driver in minutes.
const LIFETIME_MS = 420_000;
const SETTLE_MS = 4000;
const LOG_LINES = 30;
const BETWEEN_STREAMS_MS = 700;

const F = 'sc021';
const D = 'sc020';
const S = 'sc01f';
const U = 'sc016';
const J = 'sc024';
const R = 'sc013';
const SPACE = 'sc039';
const down = (key) => ['down', key];
const up = (key) => ['up', key];
const wait = (ms) => ['wait', ms];
const SHIFT_U = 'U';
const CTRL_U = '\x15';

/**
 * Each stream, and the characters it means where the system's layout is US.
 * `typing` marks plain typing, which must come out as without the home row.
 */
const STREAMS = [
	{ id: 'tap', keys: [down(F), wait(60), up(F)], means: 'f', typing: true },
	{
		id: 'nested',
		keys: [down(F), wait(50), down(U), wait(50), up(U), wait(30), up(F)],
		means: SHIFT_U
	},
	{
		id: 'nested-ctrl',
		keys: [down(D), wait(50), down(U), wait(50), up(U), wait(30), up(D)],
		means: CTRL_U
	},
	{
		id: 'roll',
		keys: [down(F), wait(60), down(U), wait(30), up(F), wait(40), up(U)],
		means: 'fu',
		typing: true
	},
	{
		id: 'same-hand',
		keys: [down(F), wait(60), down(R), wait(40), up(R), wait(20), up(F)],
		means: 'fr',
		typing: true
	},
	{
		id: 'word',
		keys: [U, F, J, D, R, S, U].flatMap((key) => [down(key), wait(40), up(key), wait(30)]),
		means: 'ufjdrsu',
		typing: true
	},
	{
		id: 'letter-then-capital',
		keys: [
			...[down(U), wait(40), up(U), wait(300)],
			...[down(F), wait(320), down(U), wait(50), up(U), wait(10), up(F), wait(10)],
			...[down(U), wait(40), up(U)]
		],
		means: 'uUu'
	},
	{
		id: 'space-after-letter',
		keys: [down(F), wait(60), down(SPACE), wait(30), up(F), wait(40), up(SPACE)],
		means: 'f ',
		typing: true
	},
	{
		id: 'repeat',
		keys: [
			...[down(F), wait(40), up(F), wait(60)],
			...[down(F), wait(60), down(F), wait(40), down(F), wait(40), up(F)]
		],
		means: 'ffff',
		typing: true
	}
];

// How much slower than written a run types; 4 plays the loaded host the clock answers.
const SLOWNESS = Number(process.env.ERGOPTI_HOME_ROW_SLOWNESS ?? 1);

/**
 * The clock both scripts share: the time of the last edge as the stream is written,
 * then what went by since, never more than the pause written after it. One number, so
 * that a reader never meets half of a change: 24 bits of time, 12 of pause, 28 of tick.
 */
const sharedClock = () => `
_HomeRowLiveClock() {
	static PAGE_READWRITE := 4, FILE_MAP_ALL_ACCESS := 0xF001F, SIZE := 8
	static Mapping := DllCall("CreateFileMappingW", "Ptr", -1, "Ptr", 0, "UInt", PAGE_READWRITE, "UInt", 0,
		"UInt", SIZE, "Str", "Local\\ErgoptiHomeRowLiveClock", "Ptr")
	static View := DllCall("MapViewOfFile", "Ptr", Mapping, "UInt", FILE_MAP_ALL_ACCESS, "UInt", 0, "UInt", 0, "UPtr", SIZE, "Ptr")
	return View
}
_HomeRowLivePause(Ms) {
	static Written := 0, Pause := 0
	Written += Pause, Pause := Ms
	NumPut("Int64", Written << 40 | Ms << 28 | A_TickCount & 0xFFFFFFF, _HomeRowLiveClock())
	Sleep(Ms * ${SLOWNESS})
}
_HomeRowLiveNow() {
	Shared := NumGet(_HomeRowLiveClock(), "Int64")
	return (Shared >> 40) + Min(Shared >> 28 & 0xFFF, (A_TickCount - Shared) & 0xFFFFFFF)
}
`;

const HOME_ROW = '[home_row]\nenabled = true\nhold_ms = 250\n';
/** One edge of a key, by its scan code. */
const LINE_OF = {
	down: (key) => `Strike(0x${key.slice('sc'.length)}, false)`,
	up: (key) => `Strike(0x${key.slice('sc'.length)}, true)`
};

const CAPITAL = STREAMS.find(({ id }) => id === 'letter-then-capital');
const REPEATS = Array.from({ length: 30 }, (_, index) => `${CAPITAL.id}-${index + 1}`);
STREAMS.push(...REPEATS.map((id) => ({ ...CAPITAL, id })));

/** The script that runs the driver and says when it serves the keys. */
const driverScript = () => `\uFEFF#Requires AutoHotkey v2.0+
SetTimer(_HomeRowLiveReady, 100)
SetTimer(_HomeRowLiveEnd, 200)
SetTimer(() => ProcessClose(ProcessExist()), -${LIFETIME_MS})
#Include ${app.ahk}
${sharedClock()}
_HomeRowLiveReady() {
	static ReadySince := 0
	if !(IsSet(_DriverReady) && _DriverReady)
		return
	if !ReadySince
		ReadySince := A_TickCount
	if A_TickCount - ReadySince < ${SETTLE_MS}
		return
	SetTimer(_HomeRowLiveReady, 0)
	global _HomeRowTickNow := _HomeRowLiveNow
	FileAppend("ready", EnvGet("ERGOPTI_HOME_ROW_LEDGER") . ".ready")
}
_HomeRowLiveEnd() {
	if FileExist(EnvGet("ERGOPTI_HOME_ROW_LEDGER") . ".end")
		ExitApp()
}
`;

/** The script that types the streams and writes the characters of each. */
const typistScript = () => `\uFEFF#Requires AutoHotkey v2.0+
#SingleInstance Off
; One edge as a keyboard gives it, unmarked, so the driver's hook takes it for the
; hand's. Never Send: around its own keys it sets back the modifiers it saw when it
; began, and pressed again a Shift the driver let go meanwhile.
Strike(Sc, IsUp) {
	static KEYEVENTF_KEYUP := 2, MAPVK_VSC_TO_VK := 1
	DllCall("keybd_event", "UChar", DllCall("MapVirtualKey", "UInt", Sc, "UInt", MAPVK_VSC_TO_VK, "UInt"),
		"UChar", Sc, "UInt", IsUp ? KEYEVENTF_KEYUP : 0, "UPtr", 0)
}
${sharedClock()}
ProcessSetPriority("High")
SetTimer(() => ProcessClose(ProcessExist()), -${LIFETIME_MS})
Ledger := EnvGet("ERGOPTI_HOME_ROW_LEDGER")
Received := []
Panel := Gui("+AlwaysOnTop")
Field := Panel.AddEdit("w300 h60")
OnMessage(0x102, (Char, *) => Received.Push(Char))
Panel.Show()
WinActivate(Panel)
WinWaitActive(Panel, , 5)
Field.Focus()
while !FileExist(Ledger . ".ready")
	Sleep(100)
${STREAMS.map(
	({ id, keys }) => `if !WinActive(Panel)
	WinActivate(Panel), Sleep(200)
Received := []
${keys
	.map(([kind, value]) => (kind === 'wait' ? `_HomeRowLivePause(${value})` : LINE_OF[kind](value)))
	.join('\n')}
_HomeRowLivePause(${BETWEEN_STREAMS_MS})
Text := "${id}"
for Char in Received
	Text .= " " . Char
for Name in ["LShift", "LCtrl", "LAlt", "LWin"]
	Text .= GetKeyState(Name) ? " stuck-" . Name : ""
FileAppend(Text . "\`n", Ledger . ".report", "UTF-8-RAW")`
).join('\n')}
FileAppend("end", Ledger . ".end")
ExitApp()
`;

/** The last warnings and life-cycle lines of the driver. */
function driverLog(fixture) {
	const { logDir } = benchmarkFixturePaths(fixture);
	if (!fs.existsSync(logDir)) return '(no log)';
	return fs
		.readdirSync(logDir)
		.flatMap((name) => fs.readFileSync(path.join(logDir, name), 'utf8').split(/\r?\n/))
		.filter((line) => /\[(?:ERROR|WARNING)\]|\[Lifecycle\]|\[HomeRow\]/.test(line))
		.slice(-LOG_LINES)
		.join('\n');
}

/**
 * Types every stream into a driver of its own.
 * @param {{homeRow: boolean, emulation: boolean, ahk: string, desktop: NodeJS.ProcessEnv}} options
 * @returns {Promise<Map<string, string>>} The characters of each stream.
 */
async function typed({ homeRow, emulation, ahk, desktop }) {
	const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-home-row-'));
	const { code, fixture } = createDriver(scratch, { wine: true });
	try {
		removeStart(code.windows, TRAY_ICON);
		const config = path.join(fixture, 'config', 'autohotkey');
		if (!emulation) {
			const file = path.join(config, 'config.toml');
			const text = fs.readFileSync(file, 'utf8');
			fs.writeFileSync(
				file,
				text.replace('ergopti_variant = "ergopti"', 'ergopti_variant = "none"')
			);
		}
		if (homeRow) fs.writeFileSync(path.join(config, 'tap_hold.toml'), HOME_ROW);
		const driver = path.join(code.windows, '.ergopti_home_row_live.ahk');
		const typist = path.join(scratch, 'typist.ahk');
		fs.writeFileSync(driver, driverScript());
		fs.writeFileSync(typist, typistScript());
		const ledger = path.join(scratch, 'ledger');
		const variables = {
			LOCALAPPDATA: interpreterPath(fixture, true),
			ERGOPTI_HOME_ROW_LEDGER: interpreterPath(ledger, true)
		};
		const run = (wrapper) => {
			const folder = fs.mkdtempSync(path.join(scratch, 'run-'));
			const { command, args } = launchCommand(
				{ ahk, wrapper, scratch: folder, wine: true },
				variables
			);
			const child = spawn(command, args, {
				cwd: code.windows,
				env: { ...process.env, ...desktop, ...variables },
				stdio: 'inherit'
			});
			return new Promise((resolve, reject) => child.once('exit', resolve).once('error', reject));
		};
		await Promise.all([run(driver), run(typist)]);
		assert(
			fs.existsSync(`${ledger}.report`),
			`the typist wrote no report; the driver ${fs.existsSync(`${ledger}.ready`) ? 'served' : 'never served'} the keys:\n${driverLog(fixture)}`
		);
		return new Map(
			fs
				.readFileSync(`${ledger}.report`, 'utf8')
				.trim()
				.split('\n')
				.map((line) => {
					const [id, ...codes] = line.trim().split(' ');
					const text = codes.map((code) =>
						/^\d+$/.test(code) ? String.fromCharCode(Number(code)) : `<${code}>`
					);
					return [id, text.join('')];
				})
		);
	} finally {
		code.close();
		// Delete only the exact fresh mkdtemp tree owned by this invocation.
		await fs.promises.rm(scratch, STARTUP_SCRATCH_REMOVAL);
	}
}

async function main() {
	const runs = [
		{ homeRow: true, emulation: false },
		{ homeRow: false, emulation: true },
		{ homeRow: true, emulation: true }
	];
	const session = wine.openSession(runs.length);
	const failures = [];
	const expect = (where, got, wanted) => {
		if (got !== wanted)
			failures.push(`${where}: ${JSON.stringify(got)}, not ${JSON.stringify(wanted)}`);
	};
	try {
		const [native, plain, emulated] = await Promise.all(
			runs.map((run, index) =>
				typed({ ...run, ahk: session.ahk, desktop: session.desktops[index].env })
			)
		);
		for (const { id, means } of STREAMS) expect(`system layout, ${id}`, native.get(id), means);
		for (const { id, typing } of STREAMS)
			if (typing) expect(`emulated layout, ${id}`, emulated.get(id), plain.get(id));
		const letter = plain.get('letter-then-capital');
		for (const id of [CAPITAL.id, ...REPEATS])
			expect(
				`emulated layout, ${id}`,
				emulated.get(id),
				`${letter[0]}${letter[0].toUpperCase()}${letter[0]}`
			);
		expect('emulated layout, nested', emulated.get('nested'), letter[0].toUpperCase());
	} finally {
		session.dispose();
	}
	assert(failures.length === 0, `\n  ${failures.join('\n  ')}`);
	console.log(`[OK] ${LABEL}: ${STREAMS.length} streams, on two layouts.`);
}

const missing = wine.unavailable();
if (missing) reportNotExecuted(LABEL, missing);
else
	main().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
