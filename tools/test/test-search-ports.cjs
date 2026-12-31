// tools/test/test-search-ports.cjs

/**
 * ==============================================================================
 * MODULE: Search Ports Replay
 * DESCRIPTION:
 * Asks the same searches to the JavaScript, the Java and the Swift engine of
 * {search.package} and compares every answer: the entry, the score, whether
 * it is sure, how each word was answered and the parts to highlight. The
 * searches are the shared cases, and every question written for the settings of
 * the phones, over all their settings.
 *
 * FEATURES & RATIONALE:
 * 1. The scores are compared to the last digit given: a port that adds in
 *    another order would rank two near answers another way on one phone only.
 * 2. The Swift engine is replayed where a Swift toolchain is, as the word engine
 *    is; Java is always here.
 *
 * USAGE:
 *     npm run test:search-ports
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const generator = require('../build/gen-search-data.cjs');
const { entriesOf, questions } = require('../lib/settings-search.cjs');

const PACKAGE = repoPaths.abs('search.package');
const SWIFT_BUILD = path.join(repoPaths.REPO_ROOT, 'node_modules', '.cache', 'search-swift');
const { createIndex } = require(path.join(PACKAGE, 'src', 'node', 'index.js'));
/** A score as a whole number: it is given with four decimals. */
const STEPS = 10000;
const LARGEST_OUTPUT = 1 << 28;

/** Runs a program and gives what it wrote, or stops with what it complained of. */
function run(command, args, input) {
	const done = spawnSync(command, args, { encoding: 'utf8', input, maxBuffer: LARGEST_OUTPUT });
	if (done.status !== 0)
		throw new Error(`${command} ${args[0]}: ${done.error ?? done.stderr + done.stdout}`);
	return done.stdout;
}

/** The answers of the JavaScript engine in the form the replays write. */
const answers = ({ entries, near, queries }) => {
	const index = createIndex(entries, { near });
	return queries.map((query) =>
		index.search(query).map(({ score, reasons, highlights, ...hit }) => ({
			...hit,
			score: Math.round(score * STEPS),
			reasons: reasons.map(({ word, kind, field }) => `${word} ${kind} ${field}`),
			...highlights
		}))
	);
};

/** What the replays read: the shared cases, then the settings in each language with their questions. */
function sets() {
	const file = path.join(PACKAGE, 'tests', 'common', 'unit', 'search_cases.json');
	const { entries, near, cases } = JSON.parse(fs.readFileSync(file, 'utf8'));
	const settings = ['fr', 'en'].map((language) => ({
		name: `settings, ${language}`,
		entries: entriesOf(language),
		near: {},
		queries: questions(language).map(({ query }) => query)
	}));
	return [{ name: 'cases', entries, near, queries: cases.map(({ query }) => query) }, ...settings];
}

/** The lines the Java replay reads. */
function asLines({ entries, near, queries }) {
	const lines = [
		...Object.entries(near).map((pair) => ['near', ...pair]),
		...entries.map((one) => [
			'entry',
			one.id,
			one.language,
			one.title,
			one.description ?? '',
			one.section ?? '',
			(one.synonyms ?? []).join('|'),
			(one.keywords ?? []).join('|')
		]),
		...queries.map((query) => ['ask', query])
	];
	return `${lines.map((fields) => fields.join('\t')).join('\n')}\n`;
}

/** Compares the answers of a port with JavaScript's. */
function compare(port, set, found) {
	answers(set).forEach((expected, at) =>
		assert.deepEqual(found[at], expected, `${port}, ${set.name}: « ${set.queries[at]} »`)
	);
	console.log(
		`search: ${port} answers the ${set.queries.length} searches of « ${set.name} » alike`
	);
}

function replayJava() {
	const classes = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-search-'));
	try {
		const sources = [
			['src', 'android', 'engine'],
			['_generated', 'android', 'engine'],
			['tests', 'android', 'unit']
		].map((parts) => path.join(...parts));
		const files = sources.flatMap((folder) =>
			fs.readdirSync(path.join(PACKAGE, folder)).map((name) => path.join(PACKAGE, folder, name))
		);
		run('javac', ['-encoding', 'UTF-8', '-d', classes, ...files]);
		for (const set of sets()) {
			const lines = run(
				'java',
				['-cp', classes, 'ergopti.search.ReplaySearchCases'],
				asLines(set)
			).trimEnd();
			const found = lines.split('\n').map((line) => JSON.parse(line));
			console.log(`  milliseconds: ${JSON.stringify(found.pop())}`);
			compare('Java', set, found);
		}
	} finally {
		fs.rmSync(classes, { recursive: true, force: true });
	}
}

function replaySwift() {
	if (spawnSync('swift', ['--version']).error) {
		console.log('search: no Swift toolchain here, the Swift engine is not replayed.');
		return;
	}
	const build = ['build', '-c', 'release', '--package-path', PACKAGE];
	build.push('--scratch-path', SWIFT_BUILD);
	run('swift', build);
	const program = path.join(
		run('swift', [...build, '--show-bin-path']).trim(),
		'ReplaySearchCases'
	);
	for (const set of sets()) {
		const { results, milliseconds } = JSON.parse(run(program, [], JSON.stringify(set)));
		console.log(`  milliseconds: ${JSON.stringify(milliseconds)}`);
		compare('Swift', set, results);
	}
}

const data = generator.collect();
for (const [file, source] of [
	[generator.JAVA, generator.renderJava(data)],
	[generator.SWIFT, generator.renderSwift(data)]
])
	assert.equal(fs.readFileSync(file, 'utf8'), source, `${path.basename(file)}: run npm run gen`);
replayJava();
replaySwift();
