// tools/dev/lib/ahk-boot-profile.cjs

/**
 * ==============================================================================
 * MODULE: Function Profile Of A Windows Driver Boot
 * DESCRIPTION:
 * Makes every braced function and method of a private copy of the driver report
 * its calls and its time, so a boot names the functions it spends its time in.
 *
 * FEATURES & RATIONALE:
 * 1. A local object opens each function and its release closes it: a return, a
 *    throw and a fall-through all end the measure, and no statement moves.
 * 2. Two passes: the marks of a function called thousands of times cost more than
 *    the function. The first boot counts the calls, the next ones leave the busy
 *    functions unmarked, and their time goes to their caller.
 * 3. A private copy only. A marked boot is slower than a real one: read the order
 *    of the functions here, and the gain of a change on unmarked boots.
 * 4. A timer that interrupts a function runs on its stack: its time is in the total
 *    of the function it interrupted, never in the function's own.
 *
 * NOTES: the driver starts helpers that load some of the same files without the
 * marks' own class; there a mark does nothing. A function that declares every
 * variable global is left alone, since the mark would become a global nothing
 * releases.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

const BUSY_CALLS = 250;
const SKIPPED_FOLDERS = new Set(['vendor', 'tests']);
const DEFINITION = /^(\t(?:static )?)?([A-Za-z_]\w*)\((.*)\) \{\s*$/;
const STATEMENT = /^(if|while|for|switch|catch|loop|else)$/i;
// The property hooks a mark would call itself through.
const SPECIAL = /^__/;
const ASSUME_GLOBAL = /^\s*global\s*(;.*)?$/i;
const MARK = '__BootProfileMark';
// What the driver itself logs of its boot. A menu row is one step of the tray's stage.
const STAGE_TIME =
	/(?:Boot stage|Pre-logger phase) '((?!menu row)[^']+)'(?: step '([^']+)':| resources:) wall=([\d.]+) ms/g;

/**
 * One source with a mark in each of its functions.
 * @param {string} source AutoHotkey source.
 * @param {Set<string>} busy The functions left alone.
 * @returns {string}
 */
function markSource(source, busy) {
	const lines = source.split('\n');
	let owner = '';
	return lines
		.map((line, index) => {
			const header = /^class (\w+)/.exec(line);
			if (header) owner = header[1];
			else if (line.startsWith('}')) owner = '';
			const [, method, name] = DEFINITION.exec(line) || [];
			if (!name || STATEMENT.test(name) || SPECIAL.test(name) || (method && !owner)) return line;
			const id = method ? `${owner}.${name}` : name;
			const length = lines.slice(index).indexOf(method ? '\t}' : '}');
			const body = lines.slice(index + 1, index + length);
			if (busy.has(id) || body.some((next) => ASSUME_GLOBAL.test(next))) return line;
			return `${line}\n${MARK}Local := IsSet(${MARK}) ? ${MARK}("${id}") : 0`;
		})
		.join('\n');
}

/**
 * Marks a private copy of the driver.
 * @param {string} windows Its folder.
 * @returns {{mark: (busy: Set<string>) => void}} `mark` starts again from the sources.
 */
function createProfile(windows) {
	const sources = fs
		.readdirSync(windows, { recursive: true })
		.filter((file) => file.endsWith('.ahk') && !SKIPPED_FOLDERS.has(file.split(path.sep)[0]))
		// A benchmark's own wrapper holds the marks: marked, they would call themselves.
		.filter((file) => !path.basename(file).startsWith('.'))
		.map((file) => path.join(windows, file))
		.map((file) => [file, fs.readFileSync(file, 'utf8')]);
	return {
		mark(busy) {
			for (const [file, source] of sources) fs.writeFileSync(file, markSource(source, busy));
		}
	};
}

/**
 * The AutoHotkey side: the mark, and the function that writes the figures.
 * @param {string} report Where the boot writes them, one function per line.
 * @returns {string}
 */
function profileRuntime(report) {
	return `
class ${MARK} {
	static Open := [], Figures := Map(), Report := "${report}"
	static Clock() {
		DllCall("QueryPerformanceCounter", "Int64*", &Ticks := 0)
		return Ticks
	}
	__New(Name) {
		this.Name := Name
		${MARK}.Open.Push(0)
		this.Start := ${MARK}.Clock()
	}
	__Delete() {
		Spent := ${MARK}.Clock() - this.Start
		Nested := ${MARK}.Open.Pop()
		if ${MARK}.Open.Length
			${MARK}.Open[-1] += Spent
		Figure := ${MARK}.Figures.Get(this.Name, [0, 0, 0])
		${MARK}.Figures[this.Name] := [Figure[1] + Spent, Figure[2] + Spent - Nested, Figure[3] + 1]
	}
	static Write() {
		DllCall("QueryPerformanceFrequency", "Int64*", &PerSecond := 0)
		Text := ""
		for Name, Figure in ${MARK}.Figures
			Text .= Name . "\`t" . Figure[1] * 1000 / PerSecond . "\`t" . Figure[2] * 1000 / PerSecond . "\`t" . Figure[3] . "\`n"
		try FileDelete(${MARK}.Report)
		FileAppend(Text, ${MARK}.Report)
	}
}
`;
}

/**
 * The figures one boot wrote.
 * @param {string} text The report.
 * @returns {Map<string, {total: number, own: number, calls: number}>} Milliseconds, by function.
 */
function readProfile(text) {
	return new Map(
		text
			.split(/\r?\n/)
			.filter(Boolean)
			.map((line) => line.split('\t'))
			.map(([name, total, own, calls]) => [name, { total: +total, own: +own, calls: +calls }])
	);
}

/**
 * The functions whose marks would cost more than they tell.
 * @param {Map<string, {calls: number}>} profile The counting boot.
 * @returns {Set<string>}
 */
function busyFunctions(profile) {
	return new Set([...profile].filter(([, { calls }]) => calls > BUSY_CALLS).map(([name]) => name));
}

/**
 * The costliest functions of several boots.
 * @param {Map<string, {total: number, own: number, calls: number}>[]} profiles
 * @param {'total'|'own'} figure What to sort by.
 * @param {number} count How many lines.
 * @returns {string[]} Median milliseconds, calls and name.
 */
function costliest(profiles, figure, count) {
	const names = new Set(profiles.flatMap((profile) => [...profile.keys()]));
	return [...names]
		.map((name) => {
			const seen = profiles.map((profile) => profile.get(name)).filter(Boolean);
			const middle = seen.sort((a, b) => a[figure] - b[figure])[seen.length >> 1];
			return { name, ...middle };
		})
		.sort((a, b) => b[figure] - a[figure])
		.slice(0, count)
		.map(
			(row) =>
				`${row[figure].toFixed(1).padStart(8)} ms ${String(row.calls).padStart(6)} call(s)  ${row.name}`
		);
}

/**
 * The stages the driver times itself, marked or not, of every boot in a log.
 * @param {string} log The driver's log.
 * @returns {[string, number][]} Name and milliseconds, one entry per stage and boot.
 */
function readStages(log) {
	return [...log.matchAll(STAGE_TIME)].map(([, stage, step, wall]) => [
		step ? `${stage}, ${step}` : stage,
		Number(wall)
	]);
}

module.exports = {
	MARK,
	busyFunctions,
	costliest,
	createProfile,
	markSource,
	profileRuntime,
	readProfile,
	readStages
};
