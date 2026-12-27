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

const PACKAGE = repoPaths.abs('dictionary.package');
const CATALOG = path.join(PACKAGE, 'catalog');
const LANGUAGES = path.join(CATALOG, 'languages');
const TESTS = path.join(PACKAGE, 'tests', 'android');
const QUALITY = path.join(TESTS, 'integration', 'context_quality.json');
const JAVA_RELEASE = '8';
const SWIFT_BUILD = path.join(repoPaths.REPO_ROOT, 'node_modules', '.cache', 'swift-dictionary');
/** The least words of a kind of mistake for its figures to be held. */
const ENOUGH = 100;
const RAISE = process.argv.includes('--raise');

const read = (...parts) => fs.readFileSync(path.join(...parts), 'utf8');
const sources = JSON.parse(read(LANGUAGES, 'context_sources.json')).languages;
const vectors = JSON.parse(read(TESTS, 'unit', 'context.cases.json'));
const learned = JSON.parse(read(PACKAGE, 'tests', 'common', 'unit', 'learned_vectors.json'));
const floors = JSON.parse(read(QUALITY));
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
			c.count ?? '',
			c.next ?? ''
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
		/^(\w+): (\d+) words, repaired ([\d.]+) %, wrong ([\d.]+) %; (\d+) with the next word, repaired ([\d.]+) %, wrong ([\d.]+) %$/gm;
	for (const [, kind, all, repaired, wrong, followed, repairedNext, wrongNext] of text.matchAll(
		kinds
	)) {
		// A language without accents or apostrophes has too few of them to tell anything.
		if (Number(all) >= ENOUGH) {
			found[kind] = { repaired: Number(repaired), wrong: Number(wrong) };
		}
		if (Number(followed) >= ENOUGH) {
			found[kind].repaired_next = Number(repairedNext);
			found[kind].wrong_next = Number(wrongNext);
		}
	}
	const right = /^right words: \d+, changed ([\d.]+) in 1000; .* changed ([\d.]+) in 1000$/m.exec(
		text
	);
	assert.ok(right, `MeasureMistakes prints no right words: ${text.slice(-400)}`);
	found.right = { wrong: Number(right[1]), wrong_next: Number(right[2]) };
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

/** How many positions of each held-out text are asked about, and how the draw starts: always the same questions. */
const DRAWN = 600;
const DRAW_SEED = 7;
/** How many other words a drawn question asks for. */
const ALTERNATIVES = 6;
const STRENGTHS = ['quiet', 'normal', 'eager'];
const LETTERS = 'abcdefghijklmnopqrstuvwxyz';
/** The mistakes put in a drawn word, the last one being none. */
const MISTAKES = [
	(text, at, letter) => text.slice(0, at) + letter + text.slice(at + 1),
	(text, at) => text.slice(0, at) + text.slice(at + 1),
	(text) => text.normalize('NFD').replace(/\p{M}/gu, ''),
	(text) => text.replace(/ (?=\S+$)/, ''),
	(text) => text
];

/**
 * Asks everything about one position of a sentence, a mistake put in its word or not.
 * @param {object} what The draw, how to ask, the languages offered and the sentence.
 * @param {(before: string, word: string) => void} learn Has the engines learn a word, now and then.
 */
function drawQuestions({ draw, ask, languages, sentence }, learn) {
	const start = sentence.slice(0, 1 + draw(sentence.length));
	ask('suggest', languages, start);
	ask('next-letters', languages, start);
	const word = start + /^[\p{L}'’]*/u.exec(sentence.slice(start.length))[0];
	const at = word.length - 1 - draw(Math.min(4, word.length));
	const typed = MISTAKES[draw(MISTAKES.length)](word, at, LETTERS[draw(LETTERS.length)]);
	ask('correct', languages, typed);
	const next = /\p{L}[\p{L}'’]*/u.exec(sentence.slice(word.length))?.[0];
	if (next) ask('correct', languages, typed, '', next.toLowerCase());
	ask('alternatives', languages, typed, ALTERNATIVES);
	const last = /\p{L}+$/u.exec(typed)?.[0];
	if (last && draw(4) === 0) learn(typed.slice(0, -last.length), last);
}

/**
 * Questions nobody recorded an answer for, drawn from the held-out texts: both engines must answer
 * alike far beyond the recorded cases, with words learned on the way.
 * @returns {{line: string, where: string}[]} The lines, in the form of replayLines.
 */
function drawnLines() {
	let state = DRAW_SEED;
	const draw = (below) => {
		state = (Math.imul(state, 1103515245) + 12345) & 0x7fffffff;
		return (state >> 8) % below;
	};
	const [keyboard] = Object.keys(vectors.keyboards);
	const all = sources.map(({ language }) => language);
	const out = [{ line: 'forget-all', where: 'drawn' }];
	const ask = (kind, languages, before, count = '', next = '') => {
		const fields = [kind, languages.join(','), all.join(','), keyboard, STRENGTHS[draw(3)], before];
		out.push({
			line: [...fields, '', count, next].join('\t'),
			where: `drawn ${kind} « ${before} » ${next}`
		});
	};
	for (const source of sources) {
		const others = all.filter((language) => language !== source.language);
		const texts = [
			[source.held_out, [source.language]],
			...(source.spoken ? [[source.spoken, [source.language, ...others]]] : [])
		];
		for (const [held, languages] of texts) {
			const sentences = read(expand(held.path))
				.split('\n')
				.filter((line) => line && !line.startsWith('#'));
			for (let i = 0; i < DRAWN; i++) {
				const sentence = sentences[draw(sentences.length)].replaceAll('\t', ' ');
				drawQuestions({ draw, ask, languages, sentence }, (before, word) =>
					out.push({ line: ['learn', source.language, before, word].join('\t'), where: 'drawn' })
				);
			}
		}
	}
	return [...out, { line: 'words', where: 'drawn words learned' }];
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
		const lines = [...recorded, ...drawnLines()];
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
