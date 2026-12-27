// tools/dev/ahk/ahk-reload-trace.cjs

/**
 * ==============================================================================
 * MODULE: Reload Benchmark Key Trace
 * DESCRIPTION:
 * What bench-ahk-reload.cjs --slow-keys and --trace add to its private copy of the driver: a line for
 * each key it serves and for each time it gives the keys back or takes them again.
 * Beside the typist's report, it says where a lost press went.
 *
 * FEATURES & RATIONALE:
 * 1. The driver's log names no key, by design, and folds repeated lines. This one only
 *    ever sees the bench's own key.
 * 2. One file for every driver of the run: the system tick orders two processes and
 *    the typist alike.
 * 3. The file stays open. Opening and closing it for each line put a disk access beside
 *    every key sent, where both holds of 2026-12-26 began: the trace could not be told
 *    from the driver.
 * 4. A slow key stands for a PC short of processor: a hosted runner is not, and a key it
 *    serves in 2 ms is hardly ever the one a reload interrupts.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

const TRACE_SUFFIX = '.keys';
// What is shown on each side of a lost press.
const AROUND_MS = 250;

// How far the characters may run behind the presses, or ahead of them.
const MAX_DRIFT = 40;
// A press without a character, or the reverse, is read where it spares the later ones this
// much waiting: more than one long wait, less than a few keys each one press late.
const UNPAIRED_MS = 800;

const KEY_SERVER = 'layouts/engine/layout.ahk';
const KEY_SERVED = '\tif !GameKeys_TryHold(ScanCode, KeyChar)\n';
// Most of the pause between two presses at a typing pace.
const SLOW_KEY_MS = 100;
const KEY_RELEASE = 'core/lifecycle/engine/shutdown/key_release.ahk';
const GAME_KEYS = 'layouts/engine/keylayout/game_keys.ahk';
// The statement each trace goes before.
const TRACED = [
	[KEY_SERVER, KEY_SERVED, '"key taken"'],
	[GAME_KEYS, '\tSendEvent(Keys)\n', '"typed " . Keys'],
	[KEY_RELEASE, '\treturn RemoveFn.Call()\n', '"hooks go"'],
	[KEY_RELEASE, '\tRestoreFn.Call()\n', '"hooks come back"'],
	[KEY_RELEASE, '\tState["waits"] += 1\n', '_ReloadTraceQueued()'],
	[
		'core/lifecycle/engine/reload/handover.ahk',
		'\tSignaled := PLC_SetEventHandle(',
		'"keys released"'
	]
];

/**
 * The functions the traced driver calls.
 * @returns {string}
 */
function traceFunctions() {
	return `_ReloadTrace(What) {
	static Trace := FileOpen(EnvGet("ERGOPTI_RELOAD_BENCH_LEDGER") . "${TRACE_SUFFIX}" . ProcessExist(), "a")
	Trace.Write(A_TickCount . " " . ProcessExist() . " " . What . "\`n")
	; Hands the line to Windows now: a driver that dies keeps none of its own.
	Trace.Read(0)
}
; The hotkey message that waits: its hotkey, its scan code and its tick.
_ReloadTraceQueued() {
	Msg := Buffer(48, 0)
	DllCall("User32\\PeekMessageW", "Ptr", Msg, "Ptr", 0, "UInt", 0x400, "UInt", 0x401, "UInt", 0)
	return Format("waits: message={:x} hotkey={:x} scan={:x} since={}", NumGet(Msg, 8, "UInt"),
		NumGet(Msg, 16, "UPtr"), NumGet(Msg, 24, "UPtr"), NumGet(Msg, 32, "UInt"))
}
`;
}

/**
 * Adds code before the one statement a file holds.
 * @param {string} file
 * @param {string} statement
 * @param {string} code
 */
function addBefore(file, statement, code) {
	const source = fs.readFileSync(file, 'utf8');
	if (source.split(statement).length !== 2)
		throw new Error(`${file} no longer holds « ${statement.trim()} » once; this seam must follow.`);
	fs.writeFileSync(
		file,
		source.replace(statement, () => code + statement)
	);
}

/**
 * Makes a private copy of the driver say what it does with each key.
 * @param {string} windows
 */
function traceKeys(windows) {
	for (const [name, statement, what] of TRACED)
		addBefore(path.join(windows, name), statement, `\t_ReloadTrace(${what})\n`);
}

/**
 * Makes each key of a private copy of the driver slow to serve.
 * @param {string} windows
 */
function slowKeys(windows) {
	addBefore(
		path.join(windows, KEY_SERVER),
		KEY_SERVED,
		`\tSlowKeyFrom := A_TickCount\n\twhile A_TickCount - SlowKeyFrom < ${SLOW_KEY_MS}\n\t\tcontinue\n`
	);
}

/**
 * The presses that never came out. A plain count goes wrong here: a press that gave two
 * characters makes up for one that gave none. The presses and the characters are paired
 * in order instead, by the pairing that waits least: past a lost press, every later
 * character would seem to come one press late.
 * @param {string} report As readGaps reads it.
 * @returns {number[]} Their ticks.
 */
function lostPresses(report) {
	const ticks = (kind) =>
		linesOf(report)
			.map((line) => line.trim().split(' '))
			.filter(([found]) => found === kind)
			.map(([, tick]) => Number(tick));
	const presses = ticks('p');
	const characters = ticks('c');
	// best[drift]: the cheapest pairing so far that has given `drift` characters too many.
	let best = new Map([[0, { cost: 0, lost: null }]]);
	const keep = (row, drift, cost, lost) => {
		if (Math.abs(drift) <= MAX_DRIFT && !(row.get(drift)?.cost <= cost))
			row.set(drift, { cost, lost });
	};
	const addCharacters = (row) => {
		for (let drift = -MAX_DRIFT; drift < MAX_DRIFT; drift += 1)
			if (row.has(drift))
				keep(row, drift + 1, row.get(drift).cost + UNPAIRED_MS, row.get(drift).lost);
	};
	presses.forEach((press, index) => {
		addCharacters(best);
		const next = new Map();
		for (const [drift, { cost, lost }] of best) {
			keep(next, drift - 1, cost + UNPAIRED_MS, { press, before: lost });
			const wait = characters[index + drift] - press;
			if (wait >= 0) keep(next, drift, cost + wait, lost);
		}
		best = next;
	});
	addCharacters(best);
	const lost = [];
	const end = best.get(characters.length - presses.length);
	if (!end) throw new Error('The presses and the characters of this report do not match.');
	for (let link = end.lost; link; link = link.before) lost.unshift(link.press);
	return lost;
}

const linesOf = (text) => text.split('\n').filter((line) => line.trim());

/**
 * What the typist saw and what the drivers did around each lost press.
 * @param {string} report As readGaps reads it.
 * @param {string} trace What the traced drivers wrote.
 * @returns {string[]} One text per lost press, its lines counted in ms from it. The last
 *   one is the driver's next line, however late: a key held for seconds came out late.
 */
function describeLosses(report, trace) {
	const seen = linesOf(report).map((line) => {
		const [kind, tick, ...rest] = line.trim().split(' ');
		return { tick: Number(tick), text: [`typist ${kind}`, ...rest].join(' ') };
	});
	const done = linesOf(trace).map((line) => {
		const [tick, process, ...rest] = line.trim().split(' ');
		return { tick: Number(tick), text: `driver ${process} ${rest.join(' ')}` };
	});
	const inOrder = (events) => events.sort((one, other) => one.tick - other.tick);
	return lostPresses(report).map((lost) => {
		const around = [...seen, ...done].filter(({ tick }) => Math.abs(tick - lost) <= AROUND_MS);
		const later = done.filter(({ tick }) => tick - lost > AROUND_MS);
		return [...inOrder(around), ...inOrder(later).slice(0, 1)]
			.map(({ tick, text }) => `${tick - lost} ms  ${text}`)
			.join('\n');
	});
}

/**
 * What every driver of a run traced. Each writes a file of its own: the one that leaves and
 * the one that comes trace the same keys at once, and Windows refuses the second a file the
 * first is writing, which ended its start (2026-12-24).
 * @param {string} ledger The run's ledger, whose name the traces extend.
 * @returns {string} Their lines, one driver after the other; describeLosses sorts them.
 */
function readTrace(ledger) {
	const folder = path.dirname(ledger);
	const prefix = `${path.basename(ledger)}${TRACE_SUFFIX}`;
	return fs
		.readdirSync(folder)
		.filter((name) => name.startsWith(prefix))
		.map((name) => fs.readFileSync(path.join(folder, name), 'utf8'))
		.join('');
}

module.exports = {
	SLOW_KEY_MS,
	describeLosses,
	lostPresses,
	readTrace,
	slowKeys,
	traceFunctions,
	traceKeys
};
