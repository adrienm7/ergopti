// tools/test/test-word-context.cjs

/**
 * ==============================================================================
 * MODULE: Words In Context
 * DESCRIPTION:
 * Holds word prediction, completion and correction in context to recorded cases,
 * and its data to their sources:
 * 1. the committed files are the ones the builder pinned, attributed, and hold
 *    no word that must never be offered;
 * 2. the Java engine, compiled for the oldest Java the Android app accepts,
 *    gives the answer of every case (they become common cases once the
 *    desktop engines replay them too);
 * 3. the Java generated from learned.lua answers the stories of learned words that
 *    the drivers replay (learned_vectors.json);
 * 4. on sentences the data never learned from, the quality stays at least at
 *    the recorded floors (context_quality.json), which only rise.
 *
 * USAGE: npm run test:word-context [-- --print]
 * --print shows the answers of the engine for each case instead of comparing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFile, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { promisify } = require('node:util');

const builder = require('../build/build-word-context.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const PACKAGE = repoPaths.abs('dictionary.package');
const CATALOG = path.join(PACKAGE, 'catalog');
const LANGUAGES = path.join(CATALOG, 'languages');
const TESTS = path.join(PACKAGE, 'tests', 'android');
const JAVA_RELEASE = '8';

const read = (...parts) => fs.readFileSync(path.join(...parts), 'utf8');
const sources = JSON.parse(read(LANGUAGES, 'context_sources.json')).languages;
const vectors = JSON.parse(read(TESTS, 'unit', 'context.cases.json'));
const learned = JSON.parse(read(PACKAGE, 'tests', 'common', 'unit', 'learned_vectors.json'));
const floors = JSON.parse(read(TESTS, 'integration', 'context_quality.json'));
const expand = (template) => path.join(repoPaths.REPO_ROOT, repoPaths.expand(template));

/**
 * Runs a program and answers its output, failing with it otherwise.
 * @param {string} command Program.
 * @param {string[]} args Arguments.
 * @param {string} [input] Standard input.
 * @returns {string} Standard output.
 */
function run(command, args, input) {
	const result = spawnSync(command, args, { encoding: 'utf8', input, maxBuffer: 1 << 26 });
	assert.equal(result.status, 0, `${command}: ${result.error?.message ?? result.stderr}`);
	return result.stdout;
}

/**
 * Starts a program and answers its output once it ends, failing with it otherwise.
 * @param {string} command Program.
 * @param {string[]} args Arguments.
 * @returns {Promise<string>} Standard output.
 */
const start = (command, args) =>
	promisify(execFile)(command, args, { encoding: 'utf8', maxBuffer: 1 << 26 }).then(
		({ stdout }) => stdout
	);

/**
 * The shared cases as the lines of ReplayContextCases, each with where its answer goes.
 * @returns {{line: string, expected?: string, where: string}[]} The lines.
 */
function replayLines() {
	const lines = Object.entries(vectors.keyboards).map(([name, keys]) => ({
		line: ['keyboard', name, keys.map((key) => key.join(',')).join(';')].join('\t'),
		where: `keyboard ${name}`
	}));
	const question = (kind, c) =>
		[
			kind,
			c.languages.join(','),
			[...c.languages, ...(c.typed ?? [])].join(','),
			c.keyboard,
			c.strength,
			c.before,
			c.touches?.join(',') ?? '',
			c.count ?? ''
		].join('\t');
	for (const c of vectors.context) {
		lines.push({
			line: ['context', c.language, c.before].join('\t'),
			expected: c.answer?.join('|'),
			where: `context « ${c.before} »`
		});
	}
	for (const [table, kind] of [
		['suggest', 'suggest'],
		['correct', 'correct'],
		['next_letters', 'next-letters']
	]) {
		for (const c of vectors[table]) {
			lines.push({
				line: question(kind, c),
				expected: c.answer?.join('|'),
				where: `${kind} « ${c.before} »`
			});
		}
	}
	for (const story of vectors.learning) {
		lines.push({ line: 'forget-all', where: story.name });
		for (const step of story.steps) {
			const [kind] = Object.keys(step);
			const value = step[kind];
			if (kind === 'suggest' || kind === 'correct') {
				lines.push({
					line: question(kind, value),
					expected: value.answer?.join('|'),
					where: `${story.name}: ${kind} « ${value.before} »`
				});
			} else if (kind === 'words') {
				lines.push({ line: 'words', expected: value.join('|'), where: `${story.name}: words` });
			} else if (kind === 'learn') {
				for (let i = 0; i < value.times; i++) {
					lines.push({
						line: ['learn', value.language, value.before, value.word].join('\t'),
						where: story.name
					});
				}
			} else lines.push({ line: [kind, value].join('\t'), where: story.name });
		}
	}
	return lines;
}

/**
 * Holds the Java learned words to the shared stories.
 * @param {string[]} jvm What starts a compiled class.
 */
function checkLearned(jvm) {
	const steps = learned.stories.flatMap(({ name, steps: story }) => [
		{ line: 'begin', where: name },
		...story.map((step, i) => ({
			where: `${name}: step ${i + 1}`,
			expected: step.answer?.join('|'),
			line: (step.ask
				? ['ask', step.ask, step.value]
				: step.do === 'learn'
					? ['learn', step.before, step.word, step.starts_sentence, step.day, step.times]
					: [step.do, step.value]
			).join('\t')
		}))
	]);
	const answers = run(
		'java',
		[
			...jvm,
			'ergopti.dictionary.ReplayLearnedCases',
			path.join(CATALOG, 'common', 'charset.txt'),
			String(learned.most),
			String(learned.keep_day),
			learned.domains.join(','),
			...['times', 'shortest', 'longest', 'most_words', 'most_pairs', 'most_addresses'].map(
				(name) => String(learned.limits[name])
			)
		],
		`${steps.map(({ line }) => line).join('\n')}\n`
	).split(/\r?\n/);
	steps.forEach(({ where, expected }, i) => {
		if (expected !== undefined) assert.equal(answers[i], expected, where);
	});
	assert.ok(steps.filter(({ expected }) => expected !== undefined).length > 80, 'stories compared');
}

/**
 * Reads the figures Measure prints for one language.
 * @param {string} text Its output.
 * @returns {Record<string, number>} The figures of the normal strength.
 */
function figures(text) {
	const line = (start) => text.split('\n').find((l) => l.startsWith(start)) ?? '';
	const number = (start, label) => {
		const found = new RegExp(`${label} ([\\d.]+)`).exec(line(start));
		assert.ok(found, `Measure prints no « ${label} » for ${start}`);
		return Number(found[1]);
	};
	return {
		next_first: number('suggest NORMAL', 'first'),
		next_in_three: number('suggest NORMAL', 'in three'),
		keys_saved_one: number('suggest NORMAL', 'keys saved, one'),
		keys_saved_three: number('suggest NORMAL', 'one [\\d.]+ %, three'),
		repaired: number('correct NORMAL', 'repaired'),
		made_another_word: number('correct NORMAL', 'made another word'),
		next_letter_first: number('next letter', 'likeliest'),
		wrong_letters_noisy: number('noise 0.24, areas 1.0', 'after correction'),
		right_words_changed: number('correct NORMAL', 'right words changed')
	};
}

/** Checks the committed data. */
async function checkData() {
	assert.deepEqual(await builder.main(['--check']), []);
	for (const source of sources) {
		const text = read(expand(source.context.path));
		assert.ok(
			text.split('\n', 2)[1].includes(source.spdx),
			`${source.language}: license in the file`
		);
		assert.ok(
			source.attribution &&
				[...source.inputs, ...(source.spoken ? [source.spoken.input] : [])].every(
					(input) => input.licence_url
				),
			`${source.language}: attribution`
		);
		const words = text.slice(text.indexOf('@words'), text.indexOf('@pairs')).split(/[\s:]+/);
		const offered = new Set(words.map((word) => word.toLowerCase()));
		const refused = read(expand(source.never_suggested)).split('\n');
		const kept = refused.filter((word) => word && !word.startsWith('#') && offered.has(word));
		assert.deepEqual(kept, [], `${source.language}: words that must never be offered`);
	}
}

/** Compiles the engine and checks the cases and the quality. */
async function main() {
	await checkData();
	const classes = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-words-'));
	try {
		const java = [
			path.join('src', 'android', 'engine'),
			path.join('_generated', 'android', 'engine'),
			path.join('tests', 'android', 'unit'),
			path.join('tests', 'android', 'integration')
		].flatMap((folder) =>
			fs
				.readdirSync(path.join(PACKAGE, folder))
				.filter((file) => file.endsWith('.java'))
				.map((file) => path.join(PACKAGE, folder, file))
		);
		run('javac', [
			'--release',
			JAVA_RELEASE,
			'-Xlint:-options',
			'-encoding',
			'UTF-8',
			'-d',
			classes,
			...java
		]);
		const jvm = ['-Dfile.encoding=UTF-8', '-Dstdout.encoding=UTF-8', '-cp', classes];

		const lines = replayLines();
		const names = sources.map(
			(s) => `${s.language}=${path.basename(path.dirname(s.context.path))}`
		);
		const answers = run(
			'java',
			[...jvm, 'ergopti.dictionary.ReplayContextCases', CATALOG, ...names],
			`${lines.map(({ line }) => line).join('\n')}\n`
		).split(/\r?\n/);
		if (process.argv.includes('--print')) {
			lines.forEach(({ where }, i) => console.log(`${where}  =>  ${answers[i]}`));
			return;
		}
		lines.forEach(({ where, expected }, i) => {
			if (expected !== undefined) assert.equal(answers[i], expected, where);
		});
		assert.ok(lines.filter(({ expected }) => expected !== undefined).length > 80, 'cases compared');

		checkLearned(jvm);

		const texts = sources.flatMap((source) => [
			{ source, held: source.held_out, floor: source.language },
			...(source.spoken
				? [{ source, held: source.spoken, floor: `${source.language}_spoken` }]
				: [])
		]);
		const measures = await Promise.all(
			texts.map(({ source, held }) =>
				start('java', [
					...jvm,
					'ergopti.dictionary.Measure',
					CATALOG,
					source.language,
					path.basename(path.dirname(source.context.path)),
					expand(held.path)
				])
			)
		);
		texts.forEach(({ floor: name }, i) => {
			const measured = figures(measures[i]);
			for (const [figure, floor] of Object.entries(floors[name].at_least)) {
				assert.ok(measured[figure] >= floor, `${name}: ${figure} ${measured[figure]} < ${floor}`);
			}
			for (const [figure, limit] of Object.entries(floors[name].at_most)) {
				assert.ok(measured[figure] <= limit, `${name}: ${figure} ${measured[figure]} > ${limit}`);
			}
		});
		console.log(`word context: data, ${lines.length} replayed lines and quality are as recorded.`);
	} finally {
		fs.rmSync(classes, { recursive: true, force: true });
	}
}

main().catch((error) => {
	console.error(error.message);
	process.exitCode = 1;
});
