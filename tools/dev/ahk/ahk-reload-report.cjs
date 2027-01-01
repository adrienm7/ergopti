// tools/dev/ahk/ahk-reload-report.cjs

/**
 * ==============================================================================
 * MODULE: Reload Benchmark Report
 * DESCRIPTION:
 * Reads what bench-ahk-reload.cjs measured: the typist's report, key by key, and the
 * driver's own log.
 * ==============================================================================
 */

'use strict';

// A press waits until a character comes.
const WAITING_BY = { p: 1, c: -1 };
// How many events are shown on each side of a wait.
const TIMELINE_EVENTS = 24;
// The log lines around a wait that may explain it.
const AROUND_MS = 30;
// A driver that logs nothing for this long is worth a look.
const SILENT_MS = 100;
// The alarm comes when the thread is free again: what held it was logged before.
const BEFORE_STALL_MS = 1000;

/**
 * When a line of the driver's log was written.
 * @param {string} line
 * @returns {number} The time of day as if in UTC, NaN for a line that carries none.
 */
function loggedAt(line) {
	const [, day, time, ms] = /^\uFEFF?(\S+) (\d\d:\d\d:\d\d):(\d{3})/.exec(line) || [];
	return Date.parse(`${day}T${time}.${ms}Z`);
}
const LAST_KEYS = 5;

/**
 * How many presses were lost by each line of the report. One is lost when the number of
 * those waiting never comes back down: a letter on its way when a reload is asked is not,
 * and must not make up for one that is.
 * @param {string[]} kinds The first word of each line.
 * @returns {number[]}
 */
function lostSoFar(kinds) {
	let waiting = 0;
	const lost = kinds.map((kind) => (waiting += WAITING_BY[kind] ?? 0));
	for (let at = lost.length - 2; at >= 0; at--) lost[at] = Math.min(lost[at], lost[at + 1]);
	return lost;
}

/**
 * Reads the typist's report: for each reload, the longest time without a served
 * key, how many presses came out untransformed, how many never came out, how often
 * another window had the focus, and whether AutoHotkey asked about the previous
 * instance.
 * @param {string} report Lines « r tick » (a reload was asked), « p tick » (a
 *   press), « c tick code » (a character), « d tick » (AutoHotkey asked whether to
 *   keep waiting), « x tick text » (another dialog), « b tick » (another window had
 *   the focus).
 * @returns {{unserved_ms: number, raw: number, lost: number, unfocused: number, asked: boolean}[]}
 *   What a window that takes the focus receives counts as lost: read `lost` only
 *   where `unfocused` is 0.
 */
function readGaps(report) {
	const reloads = [];
	// The typist starts before the driver: its first character is the plain one.
	const plain = /^c \d+ (\d+)$/m.exec(report)?.[1];
	let served = 0;
	const lines = report.split('\n').filter((text) => text.trim());
	const lost = lostSoFar(lines.map((line) => line.trim().split(' ')[0]));
	for (const [at, line] of lines.entries()) {
		const [kind, text, code] = line.trim().split(' ');
		const tick = Number(text);
		if (kind === 'r') reloads.push({ unserved_ms: 0, raw: 0, lost: 0, unfocused: 0, asked: false });
		const isServed = kind === 'c' && code !== plain;
		const reload = reloads.at(-1);
		if (reload) {
			reload.lost += lost[at] - (lost[at - 1] ?? 0);
			reload.raw += Number(kind === 'c' && !isServed);
			reload.unfocused += Number(kind === 'b');
			reload.asked ||= kind === 'd';
			if (isServed) reload.unserved_ms = Math.max(reload.unserved_ms, tick - served);
		}
		if (isServed) served = tick;
	}
	return reloads;
}

/**
 * Whether the driver still transformed the key when the typist stopped.
 * @param {string} report As readGaps reads it.
 * @returns {boolean}
 */
function servesAtTheEnd(report) {
	const codes = [...report.matchAll(/^c \d+ (\d+)$/gm)].map((found) => found[1]);
	// The driver ends as the typist does: its very last key may come out plain.
	return codes.slice(-LAST_KEYS).some((code) => code !== codes[0]);
}

/**
 * What became of the keys of an unfinished run. A driver whose log fell silent is frozen
 * when it transforms no key any more, and only kept from its timers when it still does.
 * @param {string} report As readGaps reads it.
 * @returns {string}
 */
function describeKeys(report) {
	const ticks = [...report.matchAll(/^p (\d+)$/gm)].map((found) => Number(found[1]));
	const received = [...report.matchAll(/^c (\d+) (\d+)$/gm)];
	const served = received.filter((found) => found[2] !== received[0][2]).at(-1);
	const last = served
		? `the driver transformed its last one ${ticks.at(-1) - Number(served[1])} ms before the last press`
		: 'the driver transformed none';
	return `Keys: ${ticks.length} pressed, ${received.length} received; ${last}.`;
}

/**
 * Splits each reload with the driver's own log: how long the previous driver took
 * to end once asked, and the next one to install its hooks.
 * @param {string} log The driver's log.
 * @returns {{exit_ms: number, boot_ms: number}[]} One per reload.
 */
function readPhases(log) {
	const phases = [];
	let asked = null;
	for (const line of log.split(/\r?\n/)) {
		if (/\] Exit requested: reason=(?:Reload|Single)\b/.test(line)) asked = loggedAt(line);
		const served = /\] Keys served again .* (\d+) ms after the previous driver ended\.$/.exec(line);
		if (!served || asked === null) continue;
		const boot = Number(served[1]);
		phases.push({ exit_ms: loggedAt(line) - boot - asked, boot_ms: boot });
		asked = null;
	}
	return phases;
}

/**
 * What the drivers logged around each reload the bench did not ask for, or every request
 * and hand-off when it asked for all of them.
 * @param {string} log The driver's log.
 * @returns {string[]}
 */
function unexpectedReloads(log) {
	const lines = log.split(/\r?\n/).filter((line) => !Number.isNaN(loggedAt(line)));
	const foreign = lines.filter(
		(line) => /\] Reload requested by /.test(line) && !line.includes('by _ReloadBenchTick')
	);
	if (foreign.length === 0)
		return lines.filter((line) => /\] (?:Reload|Exit) requested|\] Keys served again/.test(line));
	return lines.filter((line) =>
		foreign.some((request) => Math.abs(loggedAt(line) - loggedAt(request)) <= BEFORE_STALL_MS)
	);
}

/**
 * What the typist saw around the longest wait of one reload, for a count that does not
 * match: « p120 c131 » is a press 120 ms after the request and its character, « C » a
 * transformed one.
 * @param {string} report As readGaps reads it.
 * @param {number} index Which reload, from 0.
 * @returns {string}
 */
function describeReload(report, index) {
	const plain = /^c \d+ (\d+)$/m.exec(report)?.[1];
	const [, ...reloads] = report.split(/^r /m);
	const events = reloads[index]
		.split('\n')
		.map((line) => line.trim().split(' '))
		.filter(([kind]) => kind);
	const asked = Number(events.shift()[0]);
	const seen = events.map(([kind, tick, code]) => ({
		tick: Number(tick) - asked,
		name: kind === 'c' && code !== plain ? 'C' : kind
	}));
	const waits = seen.map(({ tick }, at) => tick - (seen[at - 1]?.tick ?? tick));
	const longest = waits.indexOf(Math.max(...waits));
	return seen
		.slice(Math.max(0, longest - TIMELINE_EVENTS), longest + TIMELINE_EVENTS)
		.map(({ name, tick }) => `${name}${tick}`)
		.join(' ');
}

/**
 * The press of one reload whose character took longest, and what the driver logged
 * meanwhile: Windows lets a key through once the hook has held it too long.
 * @param {string} report As readGaps reads it, its « r » lines ending with the time of day.
 * @param {string} log The driver's log.
 * @param {number} index Which reload, from 0.
 * @returns {{wait_ms: number, at_ms: number, lines: string[]}} `at_ms` counts from the
 *   request.
 */
function slowestPress(report, log, index) {
	const [head, ...rest] = report.split(/^r /m)[index + 1].split('\n');
	const [asked, wall] = head.trim().split(' ');
	const waiting = [];
	let slowest = { wait: 0, tick: Number(asked) };
	for (const [kind, text] of rest.map((line) => line.trim().split(' '))) {
		if (kind === 'p') waiting.push(Number(text));
		if (kind !== 'c' || waiting.length === 0) continue;
		const tick = waiting.shift();
		if (Number(text) - tick > slowest.wait) slowest = { wait: Number(text) - tick, tick };
	}
	const from = Date.parse(wall) + slowest.tick - Number(asked);
	const lines = log.split(/\r?\n/).filter((line) => {
		const time = loggedAt(line);
		return time >= from - AROUND_MS && time <= from + slowest.wait + AROUND_MS;
	});
	return { wait_ms: slowest.wait, at_ms: slowest.tick - Number(asked), lines };
}

/**
 * What both drivers logged during each reload, from its request to the served keys:
 * the life-cycle lines, the warnings, and the two lines around every silence.
 * @param {string} log The driver's log. The next driver keeps its first lines until its
 *   log opens, so the file is not in the order of time.
 * @returns {string[][]} One list per reload.
 */
function reloadSteps(log) {
	const lines = log
		.split(/\r?\n/)
		.map((text) => ({ text, at: loggedAt(text) }))
		.filter(({ at }) => !Number.isNaN(at))
		.sort((one, other) => one.at - other.at);
	const reloads = [];
	let steps = null;
	lines.forEach(({ text, at }, index) => {
		if (/\] Reload requested by /.test(text)) steps = [];
		if (!steps) return;
		const isSilence =
			at - (lines[index - 1]?.at ?? at) >= SILENT_MS ||
			(lines[index + 1]?.at ?? at) - at >= SILENT_MS;
		if (isSilence || /\[(?:ERROR|WARNING)\]|\[Lifecycle\]/.test(text)) steps.push(text);
		if (!/\] Keys served again /.test(text)) return;
		reloads.push(steps);
		steps = null;
	});
	return reloads;
}

/**
 * What was logged before each stall of the keyboard hook, up to the alarm itself.
 * @param {string} log The driver's log.
 * @returns {string[][]} One list per stall, its alarm last.
 */
function beforeStalls(log) {
	const lines = log.split(/\r?\n/).filter((line) => !Number.isNaN(loggedAt(line)));
	return lines
		.filter((line) => line.includes('Keyboard hook stall'))
		.map((alarm) => {
			const at = loggedAt(alarm);
			const isBefore = (line) => loggedAt(line) >= at - BEFORE_STALL_MS && loggedAt(line) <= at;
			return [...lines.filter((line) => line !== alarm && isBefore(line)), alarm];
		});
}

module.exports = {
	beforeStalls,
	reloadSteps,
	slowestPress,
	describeKeys,
	describeReload,
	readGaps,
	readPhases,
	servesAtTheEnd,
	unexpectedReloads
};
