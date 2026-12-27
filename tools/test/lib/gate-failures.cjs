// tools/test/lib/gate-failures.cjs

/**
 * ==============================================================================
 * MODULE: The Failures Of A Gate, By Name
 * DESCRIPTION:
 * Reads what failed in the output of a gate that runs as a whole, so that a red
 * is compared with the base failure by failure. A gate red on both sides can
 * hide a new failure behind an old one: on 2026-12-27 a new finding of the
 * Android lint was pushed because a Java worker of the base had died.
 *
 * FEATURES & RATIONALE:
 * 1. A reader answers { names, hidden }. hidden says what the output does not
 *    tell: a run that stopped early, or a count its names do not reach. Such a
 *    red always blocks, whatever the base says.
 * 2. A gate without a reader has nothing but a red: it always blocks.
 * 3. A name holds the measured value where there is one, so a known excess that
 *    got worse is a new failure.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { stripVTControlCharacters } = require('node:util');

const UNREADABLE = 'its output names no failure';

/** The first group of every match. */
const every = (text, pattern) => [...text.matchAll(pattern)].map((match) => match[1].trim());
const sum = (numbers) => numbers.reduce((total, number) => total + Number(number), 0);

/** The indented lines that follow a sentence, or the plain ones up to the call stack. */
function listAfter(text, sentence) {
	const start = text.lastIndexOf(sentence);
	if (start < 0) return [];
	const lines = text
		.slice(start + sentence.length)
		.split('\n')
		.slice(1);
	const end = lines.findIndex((line) => !line.trim() || /^\s+at /.test(line));
	return lines.slice(0, end < 0 ? lines.length : end).map((line) => line.trim());
}

/** The end-to-end runners of the Lua drivers: a line per failure, then their count. */
function luaScenarios(text) {
	const names = every(text, /^ +FAIL {2}(.+?)(?: {2}expected=.*)?$/gm);
	const counted = every(text, /^# FAIL (\d+) test\(s\) failed\.$/gm);
	return { names, hidden: sum(counted) === names.length ? null : 'the run did not count them all' };
}

/** Python's unittest: a heading per failure, then their count for each suite. */
function pythonTests(text) {
	const names = every(text, /^((?:FAIL|ERROR): .+)$/gm);
	const counted = sum(
		every(text, /^FAILED \((.+)\)$/gm).flatMap((counts) =>
			every(counts, /(?:failures|errors|unexpected successes)=(\d+)/g)
		)
	);
	const suites = sum(every(text, /^(\d+)\/\d+ XKB Python suite\(s\) failed\.$/gm));
	if (counted !== names.length || suites !== every(text, /^(FAILED \(.+\))$/gm).length)
		return { names, hidden: 'the run did not count them all' };
	// A module or a class that does not load hides each test it holds.
	const unloaded = names.some((name) =>
		/_FailedTest|: (?:setUp|tearDown)(?:Class|Module) /.test(name)
	);
	return { names, hidden: unloaded ? 'a test file did not load' : null };
}

/** The AutoHotkey runners: the results they write, with a start line for each test. */
function ahkTests(text) {
	const started = new Map(
		[...text.matchAll(/^RUNNING (\d+)\/\d+ - (.+)$/gm)].map(([, index, name]) => [index, name])
	);
	const names = every(text, /^not ok (\d+) - /gm).map((index) => started.get(index) ?? index);
	const [, counted] = /^# \d+ passed, (\d+) failed/m.exec(text) ?? [];
	return {
		names,
		hidden: Number(counted) === names.length ? null : 'the run did not reach its end'
	};
}

/** The formatters: the files they would change. */
function unformatted(text) {
	const names = [
		...every(text, /^\[warn\] (?!Code style issues)(.+)$/gm),
		...every(text, /^Would reformat: (.+)$/gm)
	];
	if (/^\[error\]|^\[format\] (?!checked )/m.test(text))
		return { names, hidden: 'a file could not be read' };
	const ended = text.includes('Formatting differs: run npm run format.');
	return { names, hidden: ended ? null : 'the run did not reach its end' };
}

// Each stage of the Android gate that stops it, and what it then leaves out.
const ANDROID_STAGES = [
	{
		says: 'Android lint refuses:',
		read: (text) => listAfter(text, 'Android lint refuses:'),
		hidden: 'its suites, coverage and budgets did not run after the lint'
	},
	{
		says: 'Fewer tested than before',
		read: (text) => listAfter(text, 'Fewer tested than before'),
		hidden: 'its budgets were not read after the coverage'
	},
	{
		says: 'The keyboard costs more than its budget:',
		read: (text) => listAfter(text, 'The keyboard costs more than its budget:'),
		hidden: null
	}
];

/** The Android gate: lint, suites, coverage and budgets, each stopping at its first red. */
function androidStages(text) {
	const stage = ANDROID_STAGES.find(({ says }) => text.includes(says));
	if (stage) return { names: stage.read(text), hidden: stage.hidden };
	return {
		names: every(text, /^FAILED (.+)$/gm),
		hidden: 'its coverage and budgets were not read after the suites'
	};
}

/** Each gate whose output names its failures. */
const READERS = Object.freeze({
	android: androidStages,
	format: unformatted,
	'ahk-e2e': ahkTests,
	'ahk-suite': ahkTests,
	'hs-e2e': luaScenarios,
	'linux-e2e': luaScenarios,
	'xkb-python': pythonTests
});

/**
 * What failed in a red run of a gate.
 * @param {string} gate Gate name.
 * @param {string|undefined} text What the run said.
 * @returns {{names: string[], hidden: string|null}} The failures, and why they may not be all.
 */
function failuresOf(gate, text) {
	const read = Object.hasOwn(READERS, gate) ? READERS[gate] : null;
	if (!read || !text) return { names: [], hidden: UNREADABLE };
	const { names, hidden } = read(stripVTControlCharacters(text).replace(/\r\n/g, '\n'));
	// The same name twice is two failures: the base may have only one of them.
	const seen = new Map();
	const numbered = names.map((name) => {
		seen.set(name, (seen.get(name) ?? 0) + 1);
		return seen.get(name) === 1 ? name : `${name} (${seen.get(name)})`;
	});
	return { names: numbered, hidden: names.length > 0 ? hidden : UNREADABLE };
}

/**
 * Judges a red gate failure by failure.
 * @param {string} gate Gate name.
 * @param {string|undefined} text What the red run said.
 * @param {(names: string[]) => string[]} redOnBase Which of these are red on the base too.
 * @returns {object} A change-verdict.cjs verdict.
 */
function judgeWhole(gate, text, redOnBase) {
	const { names, hidden } = failuresOf(gate, text);
	const verdict = { environment: [], passedAlone: [], preExisting: [], blocking: [] };
	// Nothing the base says could excuse it.
	if (hidden) {
		verdict.blocking.push(
			`${gate}, not compared with the base because ${[hidden, ...names].join('; ')}`
		);
		return verdict;
	}
	const known = redOnBase(names);
	verdict.preExisting.push(...names.filter((name) => known.includes(name)));
	verdict.blocking.push(...names.filter((name) => !known.includes(name)));
	return verdict;
}

/**
 * Runs a gate and keeps what it says, which is printed once it ends.
 * @param {string} gate Gate name.
 * @param {(stdio: Array<string|number>|string) => object} run Runs it with these streams.
 * @returns {object} Its spawnSync-like result, with what it said when a reader needs it.
 */
function hear(gate, run) {
	if (!Object.hasOwn(READERS, gate)) return run('inherit');
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'verify-change-said-'));
	const file = path.join(folder, `${gate}.log`);
	console.log(`verify-change: the output of ${gate} is shown when it ends; until then: ${file}`);
	const out = fs.openSync(file, 'w');
	try {
		const result = run(['inherit', out, out]);
		const said = fs.readFileSync(file, 'utf8');
		process.stdout.write(said);
		return { ...result, said };
	} finally {
		fs.closeSync(out);
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

module.exports = { READERS, failuresOf, hear, judgeWhole };
