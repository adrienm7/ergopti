// tools/dev/ahk-reload-report.cjs

/**
 * ==============================================================================
 * MODULE: Reload Benchmark Report
 * DESCRIPTION:
 * Reads what bench-ahk-reload.cjs measured: the typist's report, key by key, and the
 * driver's own log.
 * ==============================================================================
 */

'use strict';

// A press is lost until its character comes.
const LOST_BY = { p: 1, c: -1 };
// How many events are shown on each side of a wait.
const TIMELINE_EVENTS = 24;
const LAST_KEYS = 5;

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
	for (const line of report.split('\n').filter((text) => text.trim())) {
		const [kind, text, code] = line.trim().split(' ');
		const tick = Number(text);
		if (kind === 'r') reloads.push({ unserved_ms: 0, raw: 0, lost: 0, unfocused: 0, asked: false });
		const isServed = kind === 'c' && code !== plain;
		const reload = reloads.at(-1);
		if (reload) {
			reload.lost += LOST_BY[kind] ?? 0;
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
 * Splits each reload with the driver's own log: how long the previous driver took
 * to end once asked, and the next one to install its hooks.
 * @param {string} log The driver's log.
 * @returns {{exit_ms: number, boot_ms: number}[]} One per reload.
 */
function readPhases(log) {
	const at = (line) => {
		const [, day, time, ms] = /^\uFEFF?(\S+) (\d\d:\d\d:\d\d):(\d{3})/.exec(line);
		return Date.parse(`${day}T${time}.${ms}Z`);
	};
	const phases = [];
	let asked = null;
	for (const line of log.split(/\r?\n/)) {
		if (/\] Exit requested: reason=(?:Reload|Single)\b/.test(line)) asked = at(line);
		const served = /\] Keys served again .* (\d+) ms after the previous driver ended\.$/.exec(line);
		if (!served || asked === null) continue;
		const boot = Number(served[1]);
		phases.push({ exit_ms: at(line) - boot - asked, boot_ms: boot });
		asked = null;
	}
	return phases;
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

module.exports = { describeReload, readGaps, readPhases, servesAtTheEnd };
