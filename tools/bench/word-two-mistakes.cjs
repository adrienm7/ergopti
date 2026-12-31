// tools/bench/word-two-mistakes.cjs

/**
 * ==============================================================================
 * MODULE: Two Mistakes In A Word, Speed Measure
 * DESCRIPTION:
 * Times the Lua word engine of the computers on words with two mistakes, the
 * slowest correction it makes: the questions test:word-context draws for them
 * (word-questions.cjs), a thousand in each language, asked to Lua 5.4 as the
 * macOS driver runs it and to LuaJIT as the Linux one does. Reports, per
 * interpreter and language, the median and the 99th percentile in milliseconds.
 *
 * FEATURES & RATIONALE:
 * 1. Each round is a new interpreter that loads every language, then asks every
 *    question once; a word's time is its median over the rounds. A virtual
 *    machine runs twice as slowly for seconds at a time, and the median of the
 *    rounds keeps that out; the pauses of the collector come back at the same
 *    questions in every round, so they stay in, as a user meets them.
 * 2. Each interpreter runs as its driver sets it up, read from the driver itself:
 *    Lua 5.4 collects with the pacing of macOS (collector_pacing.lua), LuaJIT
 *    interprets the engine as Linux has it (word_interpreted.lua).
 * 3. No budget in milliseconds: a hosted runner varies more than a change.
 *    `--against=<checkout>` measures another tree's engine on the same questions,
 *    the rounds of both alternating, which is the only sound comparison.
 *
 * USAGE:
 *     node {tools}/bench/word-two-mistakes.cjs [--rounds=5] [--json=<file>]
 *     node {tools}/bench/word-two-mistakes.cjs --against=/path/to/other/checkout
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');

const { cliOption: option } = require('../lib/host/cli-option.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { keyboardLines } = require('../test/lib/word-cases.cjs');
const { farQuestions } = require('../test/lib/word-questions.cjs');
const { LUA_ENGINES, luaCommand } = require('../test/lib/word-replay-lua.cjs');

const TIMED_REPLAY = path.join(__dirname, 'word-two-mistakes.lua');
const PERCENTILE = 0.99;

/** The value at a share of sorted numbers, the nearest rank. */
const at = (sorted, share) => sorted[Math.max(0, Math.ceil(sorted.length * share) - 1)];
const sortedOf = (values) => values.slice().sort((a, b) => a - b);

/**
 * What one tree is made of, for its engine to be run.
 * @param {string} root The checkout.
 * @returns {{root: string, args: string[], setups: Record<string, string>}} Its replay and folders, and what each
 *     interpreter's driver sets up: the collector pacing of macOS, the interpreted engine of Linux.
 */
function treeOf(root) {
	const inside = (key, ...parts) => path.join(root, repoPaths.rel(key), ...parts);
	const engine = (folder) => inside('dictionary.package', folder, 'common', 'engine', 'words');
	return {
		root,
		args: [
			inside('dictionary.package', 'tests', 'common', 'integration', 'replay_context_cases.lua'),
			engine('src'),
			engine('_generated'),
			inside('ergoptia.shared'),
			inside('dictionary.package', 'catalog')
		],
		setups: {
			'Lua 5.4': path.join(
				root,
				repoPaths.rel('ergoptia.macos'),
				'core',
				'lifecycle',
				'engine',
				'collector_pacing.lua'
			),
			LuaJIT: path.join(
				root,
				repoPaths.rel('ergoptia.linux'),
				'dictionary',
				'engine',
				'word_interpreted.lua'
			)
		}
	};
}

/**
 * The questions: the keyboards, then the words with two mistakes of every language, marked to be timed.
 * @returns {{lines: string[], languages: string[], names: string[]}} The lines, the language of each, the languages.
 */
function questions() {
	const languagesDir = repoPaths.abs('dictionary.package', 'catalog', 'languages');
	const read = (...parts) => fs.readFileSync(path.join(...parts), 'utf8');
	const { languages: sources } = JSON.parse(read(languagesDir, 'context_sources.json'));
	const vectors = JSON.parse(
		read(repoPaths.abs('dictionary.package'), 'tests', 'android', 'unit', 'context.cases.json')
	);
	const readHeld = (held) => read(repoPaths.REPO_ROOT, repoPaths.expand(held.path));
	const keyboards = keyboardLines(vectors.keyboards).map(({ line }) => line);
	const far = farQuestions({ sources, keyboards: vectors.keyboards, readHeld });
	return {
		lines: [...keyboards, ...far.map(({ line }) => `time\t${line}`)],
		languages: [...keyboards.map(() => null), ...far.map(({ language }) => language)],
		names: sources.map(
			({ language, context }) => `${language}=${path.basename(path.dirname(context.path))}`
		)
	};
}

/**
 * One round: a new interpreter loads every language and answers every question once.
 * @param {string} command The interpreter.
 * @param {string|null} setup What the driver sets up (a key of `setups`), or null for the interpreter as it is.
 * @param {{args: string[], setups: Record<string, string>}} tree The tree whose engine answers.
 * @param {{lines: string[], names: string[]}} asked The questions.
 * @returns {{micros: number[], answers: string[]}} The time of each timed line, and every answer.
 */
function round(command, setup, tree, asked) {
	const result = spawnSync(
		command,
		[TIMED_REPLAY, setup === null ? '-' : tree.setups[setup], ...tree.args, ...asked.names],
		{ encoding: 'utf8', input: `${asked.lines.join('\n')}\n`, maxBuffer: 1 << 28 }
	);
	if (result.status !== 0) throw new Error(`${command}: ${result.stderr || result.error}`);
	const out = result.stdout.split('\n').slice(0, asked.lines.length);
	if (out.length !== asked.lines.length) throw new Error(`${command}: answers are missing`);
	return {
		micros: out.map((line) => line.split('\t', 1)[0]).map((spent) => Number(spent)),
		answers: out.map((line) => line.slice(line.indexOf('\t') + 1))
	};
}

/**
 * Times every question in rounds, the trees alternating, and gives each word its median over the rounds.
 * @param {object} measure What to measure.
 * @param {{command: string, name: string}} measure.interpreter The interpreter, set up as its driver does.
 * @param {object[]} measure.trees The trees.
 * @param {object} measure.asked The questions.
 * @param {number} measure.rounds How many rounds.
 * @returns {{times: number[][], answers: string[][]}} For each tree, the milliseconds of each line (NaN when it is
 *     not timed), and the answers of its first round.
 */
function measureAll({ interpreter, trees, asked, rounds }) {
	const samples = trees.map(() => asked.lines.map(() => []));
	const answers = trees.map(() => null);
	for (let i = 0; i < rounds; i++)
		trees.forEach((tree, t) => {
			const done = round(interpreter.command, interpreter.name, tree, asked);
			done.micros.forEach((micros, line) => samples[t][line].push(micros / 1000));
			answers[t] ??= done.answers;
		});
	return {
		times: samples.map((lines) => lines.map((spent) => at(sortedOf(spent), 0.5))),
		answers
	};
}

/**
 * The median and the 99th percentile of each language, then of all of them.
 * @param {number[]} times The milliseconds of each line.
 * @param {(string|null)[]} languages The language of each line.
 * @returns {Record<string, {words: number, median: number, p99: number}>} The figures.
 */
function figuresOf(times, languages) {
	const by = new Map([['all', []]]);
	times.forEach((spent, line) => {
		const language = languages[line];
		if (language === null) return;
		if (!by.has(language)) by.set(language, []);
		by.get(language).push(spent);
		by.get('all').push(spent);
	});
	const round2 = (value) => Math.round(value * 100) / 100;
	return Object.fromEntries(
		[...by].map(([language, spent]) => {
			const sorted = sortedOf(spent);
			return [
				language,
				{
					words: sorted.length,
					median: round2(at(sorted, 0.5)),
					p99: round2(at(sorted, PERCENTILE))
				}
			];
		})
	);
}

/** Measures the present tree, and the other one when asked, on each interpreter here. */
function main() {
	const rounds = Number(option('rounds', '5'));
	if (!Number.isInteger(rounds) || rounds < 1)
		throw new Error(`--rounds: a whole number, not ${rounds}`);
	const against = option('against', '');
	const trees = [treeOf(repoPaths.REPO_ROOT), ...(against ? [treeOf(path.resolve(against))] : [])];
	const asked = questions();
	const record = {};
	for (const engine of LUA_ENGINES) {
		const interpreter = { name: engine.name };
		const command = luaCommand(engine);
		if (!command) {
			console.log(`${interpreter.name}: not installed here, not measured.`);
			continue;
		}
		const { times, answers } = measureAll({
			interpreter: { ...interpreter, command },
			trees,
			asked,
			rounds
		});
		const [present, reference] = times.map((each) => figuresOf(each, asked.languages));
		record[interpreter.name] = reference ? { present, reference } : present;
		if (reference && answers[0].join('\n') !== answers[1].join('\n'))
			console.log(`${interpreter.name}: the two trees do not answer alike.`);
		for (const [language, { words, median, p99 }] of Object.entries(present)) {
			const before = reference
				? `${reference[language].median} / ${reference[language].p99} ms -> `
				: '';
			console.log(
				`${interpreter.name} ${language} (${words} words): ${before}median ${median} ms, 99 % ${p99} ms`
			);
		}
	}
	const json = option('json', '');
	if (json) fs.writeFileSync(json, `${JSON.stringify({ rounds, figures: record }, null, '\t')}\n`);
}

if (require.main === module) main();

module.exports = { figuresOf, questions, round, treeOf };
