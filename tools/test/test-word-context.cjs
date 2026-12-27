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
 *    desktop engines replay them too), and so does the Swift engine of iOS
 *    where a Swift toolchain is installed;
 * 3. the Java generated from learned.lua answers the stories of learned words that
 *    the drivers replay (learned_vectors.json);
 * 4. on sentences the data never learned from, the quality stays at least at
 *    the recorded floors (context_quality.json), which only rise: each kind of
 *    typing mistake has its own, with and without the next word.
 *
 * USAGE: npm run test:word-context [-- --print | --raise]
 * --print shows the answers of the engine for each case instead of comparing.
 * --raise records the figures that are better than their floor, when none is worse.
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
const { drawnLines } = require('./lib/word-questions.cjs');

const PACKAGE = repoPaths.abs('dictionary.package');
const CATALOG = path.join(PACKAGE, 'catalog');
const LANGUAGES = path.join(CATALOG, 'languages');
const TESTS = path.join(PACKAGE, 'tests', 'android');
const QUALITY = path.join(TESTS, 'integration', 'context_quality.json');
const JAVA_RELEASE = '8';
const SWIFT_BUILD = path.join(repoPaths.REPO_ROOT, 'node_modules', '.cache', 'swift-dictionary');
/** The least words of a kind of mistake for its figures to be held. */
const ENOUGH = 100;
/** The texts MeasureSigns must leave alone: right ones, without the space after a sign, and codes, prices and smileys. */
const SIGNED_TEXTS = 3;
const RAISE = process.argv.includes('--raise');

const read = (...parts) => fs.readFileSync(path.join(...parts), 'utf8');
const sources = JSON.parse(read(LANGUAGES, 'context_sources.json')).languages;
const vectors = JSON.parse(read(TESTS, 'unit', 'context.cases.json'));
const learned = JSON.parse(read(PACKAGE, 'tests', 'common', 'unit', 'learned_vectors.json'));
const floors = JSON.parse(read(QUALITY));
const readHeld = (held) => read(expand(held.path));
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

/** A key as ReplayContextCases reads it; the characters that part its fields go by their number. */
const keyText = (key) =>
	key
		.map((field) =>
			String(field).replace(
				/[,;]/g,
				(sign) => `U+${sign.codePointAt(0).toString(16).padStart(4, '0')}`
			)
		)
		.join(',');

/**
 * The shared cases as the lines of ReplayContextCases, each with where its answer goes.
 * @returns {{line: string, expected?: string, where: string}[]} The lines.
 */
function replayLines() {
	const lines = Object.entries(vectors.keyboards).map(([name, keys]) => ({
		line: ['keyboard', name, keys.map(keyText).join(';')].join('\t'),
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
			c.count ?? '',
			c.next ?? '',
			c.beyond ?? ''
		].join('\t');
	for (const c of vectors.context) {
		lines.push({
			line: ['context', c.language, c.before].join('\t'),
			expected: c.answer?.join('|'),
			where: `context « ${c.before} »`
		});
	}
	for (const c of vectors.each) {
		lines.push({
			line: ['each', c.language, c.words.join(',')].join('\t'),
			expected: c.answer?.join('|'),
			where: `each word of ${c.language}`
		});
	}
	for (const [table, kind] of [
		['suggest', 'suggest'],
		['correct', 'correct'],
		['mend', 'mend'],
		['join', 'join'],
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
				: step.word
					? [step.do, step.before, step.word, step.starts_sentence ?? false, step.day, step.times]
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

/**
 * Reads the figures MeasureMistakes prints for one language.
 * @param {string} text Its output.
 * @returns {Record<string, Record<string, number>>} By kind of mistake; « right » is in words out of a thousand.
 */
function mistakeFigures(text) {
	const found = {};
	const kinds =
		/^(\w+): (\d+) words, repaired ([\d.]+) %, wrong ([\d.]+) %; (\d+) with the next word, repaired ([\d.]+) %, wrong ([\d.]+) %; with two, repaired ([\d.]+) %, wrong ([\d.]+) %$/gm;
	for (const [, kind, all, repaired, wrong, followed, ...later] of text.matchAll(kinds)) {
		// A language without accents or apostrophes has too few of them to tell anything.
		if (Number(all) >= ENOUGH) {
			found[kind] = { repaired: Number(repaired), wrong: Number(wrong) };
		}
		if (Number(followed) >= ENOUGH) {
			const [repairedNext, wrongNext, repairedBeyond, wrongBeyond] = later.map(Number);
			found[kind].repaired_next = repairedNext;
			found[kind].wrong_next = wrongNext;
			found[kind].repaired_beyond = repairedBeyond;
			found[kind].wrong_beyond = wrongBeyond;
		}
	}
	const right =
		/^right words: \d+, changed ([\d.]+) in 1000; .* changed ([\d.]+) in 1000; .* changed ([\d.]+) in 1000$/m.exec(
			text
		);
	assert.ok(right, `MeasureMistakes prints no right words: ${text.slice(-400)}`);
	const [wrong, wrongNext, wrongBeyond] = right.slice(1).map(Number);
	found.right = { wrong, wrong_next: wrongNext, wrong_beyond: wrongBeyond };
	return found;
}

/**
 * Reads the figures MeasureSigns prints for one language.
 * @param {string} text Its output.
 * @returns {Record<string, Record<string, number>>} By keyboard: the letters given back in the place of a sign, in
 *     percent, and how many pieces of right text were changed.
 */
function signFigures(text) {
	const found = {};
	const back =
		/^(\w+): \d+ signs in the place of a letter, .*; with the next word, repaired ([\d.]+) %, wrong ([\d.]+) %$/gm;
	for (const [, keyboard, repaired, wrong] of text.matchAll(back)) {
		const changed = [...text.matchAll(new RegExp(`^${keyboard}: \\d+ .*, changed (\\d+)$`, 'gm'))];
		assert.equal(changed.length, SIGNED_TEXTS, `MeasureSigns: ${text.slice(-400)}`);
		found[keyboard] = {
			repaired: Number(repaired),
			wrong: Number(wrong),
			changed: changed.reduce((sum, [, count]) => sum + Number(count), 0)
		};
	}
	return found;
}

/**
 * Compares figures with their record, and raises it when asked to.
 * @param {string} where The language and the kind.
 * @param {Record<string, number>} measured The figures.
 * @param {Record<string, number>} recorded The floors or the limits, changed in place by --raise.
 * @param {(name: string) => boolean} isFloor Whether a figure must be at least its record.
 * @returns {string[]} What is worse than its record.
 */
function compare(where, measured, recorded, isFloor) {
	const worse = [];
	for (const [name, bound] of Object.entries(recorded)) {
		const value = measured[name];
		const better = isFloor(name) ? value > bound : value < bound;
		if (better && RAISE) recorded[name] = value;
		if (value === undefined || (value !== bound && !better)) {
			worse.push(`${where}: ${name} ${value} ${isFloor(name) ? '<' : '>'} ${bound}`);
		}
	}
	return worse;
}

/**
 * Runs jobs, no more at once than there are processors.
 * @template T
 * @param {(() => Promise<T>)[]} jobs The jobs.
 * @returns {Promise<T[]>} Their answers, in order.
 */
async function pooled(jobs) {
	const answers = [];
	let next = 0;
	const worker = async () => {
		while (next < jobs.length) {
			const at = next++;
			answers[at] = await jobs[at]();
		}
	};
	await Promise.all(Array.from({ length: os.availableParallelism() }, worker));
	return answers;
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

/**
 * Replays the lines with the Swift engine and compares every answer with Java's, recorded or not.
 * @param {{line: string, where: string}[]} lines The lines.
 * @param {string[]} names The languages, as ReplayContextCases takes them.
 * @param {string[]} answers The answers of the Java engine.
 */
function replaySwift(lines, names, answers) {
	if (spawnSync('swift', ['--version']).error) {
		console.log(
			'word context: no Swift toolchain here, the iOS engine is replayed by the iOS job.'
		);
		return;
	}
	const build = [
		'build',
		'-c',
		'release',
		// Optimized, but every read past the end of a file ends the program, as on a phone's debug build.
		...['-Xswiftc', '-assert-config', '-Xswiftc', 'Debug'],
		'--package-path',
		PACKAGE,
		'--scratch-path',
		SWIFT_BUILD
	];
	run('swift', build);
	const program = path.join(
		run('swift', [...build, '--show-bin-path']).trim(),
		'ReplayContextCases'
	);
	const input = `${lines.map(({ line }) => line).join('\n')}\n`;
	const swift = run(program, [CATALOG, ...names], input).split('\n');
	lines.forEach(({ where }, i) => assert.equal(swift[i], answers[i], `Swift: ${where}`));
	console.log(`word context: Java and Swift answer ${lines.length} lines alike.`);
}

/**
 * Holds the quality on each held-out text to its recorded floors.
 * @param {string[]} jvm What starts a compiled class.
 */
async function checkQuality(jvm) {
	const texts = sources.flatMap((source) => [
		{ source, held: source.held_out, floor: source.language },
		...(source.spoken ? [{ source, held: source.spoken, floor: `${source.language}_spoken` }] : [])
	]);
	const measure = (name, { source, held }, ...more) =>
		start('java', [
			...jvm,
			`ergopti.dictionary.${name}`,
			CATALOG,
			source.language,
			path.basename(path.dirname(source.context.path)),
			expand(held.path),
			...more
		]);
	const measures = await pooled(
		texts.flatMap((text) => [
			() => measure('Measure', text),
			() => measure('MeasureMistakes', text, path.join(TESTS, 'integration', 'confused_words.txt'))
		])
	);
	const signs = await pooled(
		sources.map(
			(source) => () =>
				measure(
					'MeasureSigns',
					{ source, held: source.held_out },
					path.join(TESTS, 'integration', 'signs.txt')
				)
		)
	);
	const worseSigns = sources.flatMap(({ language }, i) => {
		const measured = signFigures(signs[i]);
		assert.deepEqual(Object.keys(measured), Object.keys(floors[language].signs), language);
		return Object.entries(measured).flatMap(([keyboard, found]) =>
			compare(
				`${language}, signs on ${keyboard}`,
				found,
				floors[language].signs[keyboard],
				(figure) => figure === 'repaired'
			)
		);
	});
	assert.deepEqual(worseSigns, [], 'signs worse than their record');
	const worse = texts.flatMap(({ floor: name }, i) => {
		const measured = figures(measures[2 * i]);
		const mistakes = mistakeFigures(measures[2 * i + 1]);
		const floor = floors[name];
		assert.deepEqual(
			Object.keys(floor.mistakes).sort(),
			Object.keys(mistakes).sort(),
			`${name}: the kinds of mistakes`
		);
		return [
			...compare(name, measured, floor.at_least, () => true),
			...compare(name, measured, floor.at_most, () => false),
			...Object.entries(mistakes).flatMap(([kind, found]) =>
				compare(`${name}, ${kind}`, found, floor.mistakes[kind], (figure) =>
					figure.startsWith('repaired')
				)
			)
		];
	});
	assert.deepEqual(worse, [], 'figures worse than their record');
	if (RAISE) fs.writeFileSync(QUALITY, `${JSON.stringify(floors, null, '\t')}\n`);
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

		const recorded = replayLines();
		const lines = [...recorded, ...drawnLines({ sources, keyboards: vectors.keyboards, readHeld })];
		const names = sources.map(
			(s) => `${s.language}=${path.basename(path.dirname(s.context.path))}`
		);
		const answers = run(
			'java',
			[...jvm, 'ergopti.dictionary.ReplayContextCases', CATALOG, ...names],
			`${lines.map(({ line }) => line).join('\n')}\n`
		).split(/\r?\n/);
		if (process.argv.includes('--print')) {
			recorded.forEach(({ where }, i) => console.log(`${where}  =>  ${answers[i]}`));
			return;
		}
		lines.forEach(({ where, expected }, i) => {
			if (expected !== undefined) assert.equal(answers[i], expected, where);
		});
		replaySwift(lines, names, answers);
		assert.ok(lines.filter(({ expected }) => expected !== undefined).length > 80, 'cases compared');

		checkLearned(jvm);

		await checkQuality(jvm);
		console.log(
			`word context: data, ${recorded.length} replayed lines and quality are as recorded.`
		);
	} finally {
		fs.rmSync(classes, { recursive: true, force: true });
	}
}

main().catch((error) => {
	console.error(error.message);
	process.exitCode = 1;
});
