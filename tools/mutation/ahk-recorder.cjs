// tools/mutation/ahk-recorder.cjs

/**
 * ==============================================================================
 * MODULE: AutoHotkey Entry Recorder
 * DESCRIPTION:
 * AutoHotkey has no line hook, so this writes a copy of a source file whose
 * functions report that a test entered them, gives the runner the code that
 * notes it, and reads what both wrote.
 *
 * FEATURES & RATIONALE:
 * 1. A child script a test starts loads the same file without the receiver: it
 *    writes what it enters beside the log of its parent.
 * 2. A « static » value is computed once a process, so it says when it is: what it
 *    enters then belongs to every test of its function (ahk-once.cjs).
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { TOLD } = require('./ahk-child.cjs');
const { onceEdits, onceValues } = require('./ahk-once.cjs');
const { isTest } = require('./ahk-runner.cjs');

const RECEIVER = 'MutationReached';
const CHILD = 'MutationChild';
const REACHED = 'ERGOPTI_MUTATION_REACHED';
const CHILD_LOG = '.child.';

/**
 * Makes every function of a source report its entry.
 * @param {string} source File text.
 * @param {object[]} functions Its functions, from listFunctions.
 * @param {number[]} ids What each reports.
 * @param {string} include The line that brings what a child script is told.
 * @returns {string} The reporting source.
 */
function instrument(source, functions, ids, include) {
	if (functions.length === 0) return source;
	// A child may load several of these files: each names its own class.
	const child = `${CHILD}${ids[0]}`;
	const entries = functions.flatMap(({ body, end, arrow }, index) => {
		const report = `${RECEIVER}(${ids[index]})`;
		const outside = `${child}.Reach(${ids[index]})`;
		if (!arrow) {
			const other = `else if IsSet(${child})\n${outside}`;
			return [{ at: body, text: `\nif IsSet(${RECEIVER})\n${report}\n${other}\n` }];
		}
		const either = `IsSet(${RECEIVER}) ? ${report} : IsSet(${child}) ? ${outside} : 0`;
		return [
			{ at: body, text: ` (${either},` },
			{ at: end, text: ')' }
		];
	});
	const values = onceEdits(onceValues(source, functions), ids, RECEIVER);
	const text = [...entries, ...values]
		.sort((left, right) => right.at - left.at)
		.reduce((made, { at, text: added }) => made.slice(0, at) + added + made.slice(at), source);
	return `${text}\n${include}\n${childReporter(child)}`;
}

/**
 * What a script without the recorder reports with: each function once, in a log
 * of its own. A fixture can answer the calls of Windows itself, so the report
 * uses none it could have replaced: it asks which writer is still the built-in one.
 * Its own names are like no other: a child under « #Warn All » says on its output that
 * a local hides a global, be it a function of AutoHotkey, and its test then fails.
 */
function childReporter(name) {
	return [
		`class ${name} {`,
		'\tstatic Seen := Map()',
		'\tstatic Reach(Id) {',
		`\t\tif this.Seen.Has(Id) || ${TOLD}.Log == ""`,
		'\t\t\treturn',
		'\t\tthis.Seen[Id] := true',
		`\t\tMutationLog := ${TOLD}.Log . "${CHILD_LOG}" . A_ScriptHwnd, MutationLast := A_LastError`,
		'\t\tMutationAppend := FileAppend, MutationOpen := FileOpen',
		'\t\tif MutationAppend.IsBuiltIn',
		'\t\t\tMutationAppend(Id . "`n", MutationLog, "UTF-8-RAW")',
		'\t\telse if MutationOpen.IsBuiltIn',
		'\t\t\tMutationOpen(MutationLog, "a", "UTF-8-RAW").Write(Id . "`n")',
		'\t\telse',
		'\t\t\tthrow Error("A fixture that replaces both FileAppend and FileOpen hides what it enters.")',
		'\t\tA_LastError := MutationLast',
		'\t}',
		'}',
		''
	].join('\n');
}

/**
 * The runner's own code. It writes « where, function » lines: where is the
 * ordinal of the test running, or the file the script had just loaded; and
 * « once, owner, function » lines for what the static values of an owner entered.
 */
const RECORDER = [
	'global MUTATION_REACHED := Map(), MUTATION_TEST := 0, MUTATION_FILE := EnvGet("ERGOPTI_MUTATION_REACHED")',
	'global MUTATION_COMPUTING := [], MUTATION_ONCE := Map()',
	`${RECEIVER}(Id, Step := 0) {`,
	'\tif (Step > 0) {',
	'\t\tMUTATION_COMPUTING.Push(Id), MUTATION_ONCE[Id . "`t0"] := true',
	'\t\treturn',
	'\t}',
	'\tif (Step < 0) {',
	'\t\tMUTATION_COMPUTING.Pop()',
	'\t\treturn',
	'\t}',
	'\tMUTATION_REACHED[Id] := true',
	'\tfor Owner in MUTATION_COMPUTING',
	'\t\tMUTATION_ONCE[Owner . "`t" . Id] := true',
	'}',
	'MutationWrite(Where) {',
	'\tglobal MUTATION_REACHED, MUTATION_COMPUTING, MUTATION_ONCE',
	'\tLines := ""',
	'\tfor Id in MUTATION_REACHED',
	'\t\tLines .= Where . "`t" . Id . "`n"',
	'\tfor Pair in MUTATION_ONCE',
	'\t\tLines .= "once`t" . Pair . "`n"',
	// A value that raised was never computed: nothing says so but the end of its test.
	'\tMUTATION_REACHED := Map(), MUTATION_COMPUTING := [], MUTATION_ONCE := Map()',
	'\tif (Lines != "")',
	'\t\tFileAppend(Lines, MUTATION_FILE, "UTF-8-RAW")',
	'}',
	'MutationNextTest(*) {',
	'\tglobal MUTATION_TEST',
	'\tMutationWrite(MUTATION_TEST ? MUTATION_TEST : "loading")',
	'\tMUTATION_TEST += 1',
	'}',
	''
].join('\n');
const HOOK = 'TEST_STATE_PUT_BACK := ProcessStatePutBack';
const TEST_INCLUDE = /^#Include (\S+)$/gm;

/** Adds the recorder to a runner. */
function recording(runner) {
	if (!runner.includes(HOOK)) throw new Error('run_all.ahk no longer puts the state back per test');
	const each = `TEST_STATE_PUT_BACK := (*) => (MutationNextTest(), ProcessStatePutBack())\nOnExit(MutationNextTest)`;
	const text = runner
		.replace(/^\uFEFF/, '')
		.replace(HOOK, each)
		.replace(TEST_INCLUDE, (line, file) =>
			isTest(file) ? `MutationWrite("loading")\n${line}\nMutationWrite("${file}")` : line
		);
	return `\uFEFF${RECORDER}${text}`;
}

/**
 * Reads what a recording runner wrote.
 * @param {string} log Its lines.
 * @returns {{tests: Map<number, number[]>, files: Map<string, number[]>, loading: number[], once: Map<number, Set<number>>}}
 *   The functions entered by each test ordinal, by each test file as it loaded,
 *   by the rest of the script as it loaded, and by the static values of each function.
 */
function readReached(log) {
	const tests = new Map();
	const files = new Map();
	const loading = [];
	const once = new Map();
	for (const line of log.split('\n').filter(Boolean)) {
		const [where, id, entered] = line.split('\t');
		if (where === 'once')
			once.set(Number(id), new Set([...(once.get(Number(id)) || []), Number(entered)]));
		else if (where === 'loading') loading.push(Number(id));
		else {
			const [map, key] = /^\d+$/.test(where) ? [tests, Number(where)] : [files, where];
			map.set(key, [...(map.get(key) || []), Number(id)]);
		}
	}
	return { tests, files, loading, once };
}

/**
 * Reads the logs of one run.
 * @param {string} folder Where the runner and its child scripts wrote.
 * @param {string} name The runner's own log.
 * @returns {{reached: object, outside: number[]}} What readReached says of the
 *   runner's log, and the functions the child scripts entered.
 */
function readLogs(folder, name) {
	const read = (file) => fs.readFileSync(path.join(folder, file), 'utf8');
	const files = fs.readdirSync(folder);
	const outside = files
		.filter((file) => file.startsWith(`${name}${CHILD_LOG}`))
		.flatMap((file) => read(file).split('\n').filter(Boolean).map(Number));
	return { reached: readReached(files.includes(name) ? read(name) : ''), outside };
}

module.exports = { instrument, REACHED, readLogs, readReached, recording };
