// tools/test/test-word-two-mistakes-bench.cjs

/**
 * ==============================================================================
 * MODULE: Two Mistakes Speed Measure Check
 * DESCRIPTION:
 * Holds the speed measure of words with two mistakes (word-two-mistakes.cjs) to
 * what it reports: its questions are the same at every run, in every language;
 * its timed replay answers each line exactly as the replay of the tests does,
 * a time for each timed line and none for the others; its figures are the
 * median and the 99th percentile by nearest rank, the keyboards left out.
 *
 * WHY:
 * The measure says whether the computers find such a word in under 2 ms. A
 * timer that changed the answers, timed the keyboards or drew other words at
 * each run would give a figure that cannot be compared with the next one.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');

const bench = require('../bench/word-two-mistakes.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { LUA_ENGINES, luaCommand } = require('./lib/word-replay-lua.cjs');

/** How many timed words a round of this check asks: enough for every language to answer some, not a full round. */
const ASKED = 40;

/** Nearest rank: the figures of known times, the lines of no language left out. */
function checkFigures() {
	const times = [7, 1, 2, 3, 4, 5, 6, 8, 9, 10, 100, 0.5];
	const languages = ['fr', 'fr', 'fr', 'fr', 'fr', 'fr', 'fr', 'fr', 'fr', 'fr', 'en', null];
	assert.deepEqual(bench.figuresOf(times, languages), {
		all: { words: 11, median: 6, p99: 100 },
		fr: { words: 10, median: 5, p99: 10 },
		en: { words: 1, median: 100, p99: 100 }
	});
}

/**
 * The questions are drawn alike at every run, and every language has its words.
 * @returns {{lines: string[], languages: (string|null)[], names: string[]}} The questions.
 */
function checkQuestions() {
	const asked = bench.questions();
	assert.deepEqual(bench.questions().lines, asked.lines, 'the same questions at every run');
	const timed = asked.lines.filter((line) => line.startsWith('time\t'));
	assert.ok(timed.length > 0, 'words are timed');
	asked.languages.forEach((language, i) =>
		assert.equal(language === null, !asked.lines[i].startsWith('time\t'), asked.lines[i])
	);
	for (const name of asked.names) {
		const language = name.split('=')[0];
		assert.ok(asked.languages.includes(language), `${language} has words with two mistakes`);
	}
	return asked;
}

/**
 * The timed replay answers as the replay of the tests, and times only the timed lines.
 * @param {{lines: string[], languages: (string|null)[], names: string[]}} all The questions.
 */
function checkReplay(all) {
	const keyboards = all.languages.filter((language) => language === null).length;
	const asked = { ...all, lines: all.lines.slice(0, keyboards + ASKED) };
	const tree = bench.treeOf(repoPaths.REPO_ROOT);
	let replayed = 0;
	for (const engine of LUA_ENGINES) {
		const command = luaCommand(engine);
		if (!command) {
			assert.ok(!process.env.CI, `two mistakes measure: CI needs ${engine.name}`);
			console.log(`two mistakes measure: no ${engine.name} here, CI replays it.`);
			continue;
		}
		const plain = spawnSync(
			command,
			[tree.args[0], 'cases', ...tree.args.slice(1), ...asked.names],
			{
				encoding: 'utf8',
				input: `${asked.lines.map((line) => line.replace(/^time\t/, '')).join('\n')}\n`
			}
		);
		assert.equal(plain.status, 0, `${engine.name}: ${plain.stderr}`);
		const expected = plain.stdout.split('\n').slice(0, asked.lines.length);
		assert.ok(
			fs.existsSync(tree.setups[engine.name]),
			`${engine.name}: its driver's setup is there`
		);
		for (const setup of [null, engine.name]) {
			const { micros, answers } = bench.round(command, setup, tree, asked);
			assert.deepEqual(answers, expected, `${engine.name}: the timed replay answers alike`);
			micros.forEach((spent, i) => {
				const isTimed = asked.lines[i].startsWith('time\t');
				assert.equal(
					Number.isFinite(spent) && spent >= 0,
					isTimed,
					`${engine.name}: ${asked.lines[i]}`
				);
			});
		}
		replayed++;
	}
	return replayed;
}

checkFigures();
const replayed = checkReplay(checkQuestions());
console.log(`two mistakes measure: figures, questions and ${replayed} timed replays checked.`);
