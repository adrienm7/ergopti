// tools/test/test-word-engine-host.cjs

/**
 * ==============================================================================
 * MODULE: Windows Word Engine Host Replay
 * DESCRIPTION:
 * Holds what a driver asks the words service (host.lua) to its record
 * (word_host_vectors.json), on Lua 5.4 and LuaJIT as macOS and Linux run it,
 * and holds a built Lua host (lua_host.c, which also runs the export of the
 * layout editor: the shipped executable on Windows, its gcc build elsewhere)
 * to the same requests and to the shared cases of the word engines
 * (context.cases.json): every recorded case goes through the host's replay
 * request, in its sandbox, and the first answer that differs fails.
 * The limits of the learned words (constants.toml [learned]) are held to Android's.
 * test-word-context.cjs asks the same host every drawn question too when
 * WORDS_HOST names it and Java is there to answer them.
 *
 * USAGE: npm run test:word-engine-host [-- --host <executable> [--host-alone]]
 * Without --host, on Windows the one its build just made, else the committed one; elsewhere
 * the interpreters answer alone, and a host built here is named with --host.
 * --host-alone asks that host and nothing else, without an npm package: the job that builds
 * the Windows application installs none, and the suite asks the interpreters.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const repoPaths = require('../lib/repo-paths.cjs');
const { replayLines } = require('./lib/word-cases.cjs');
const {
	askHost,
	checkHostVectors,
	checkInflate,
	checkModules,
	checkPackedVectors
} = require('./lib/word-replay-lua.cjs');

const PACKAGE = repoPaths.abs('dictionary.package');
const CATALOG = path.join(PACKAGE, 'catalog');
const WINDOWS = repoPaths.abs('ergoptia.windows');
/** The host the Windows build just made, else the one committed: Windows executables, which only Windows runs. */
const BUILT =
	process.platform === 'win32'
		? [
				path.join(WINDOWS, 'build', 'native', 'lua_export', 'lua_host.exe'),
				path.join(WINDOWS, 'vendor', 'lua_host.exe')
			]
		: [];
const read = (...parts) => fs.readFileSync(path.join(...parts), 'utf8');

/** The words the computers learn are held to the numbers of the Android keyboard. */
function checkLearnedLimits() {
	// Read here: a build that asks its host alone has no npm package.
	const { parse } = require('smol-toml');
	const { learned } = parse(read(CATALOG, 'common', 'constants.toml'));
	const java = read(repoPaths.abs('ergoptia.android'), 'src', 'keyboard', 'Learned.java');
	const names = {
		shortest: 'SHORTEST',
		longest: 'LONGEST',
		most_words: 'MOST_WORDS',
		most_pairs: 'MOST_PAIRS'
	};
	for (const [name, constant] of Object.entries(names)) {
		const found = new RegExp(`\\b${constant} = (\\d+)`).exec(java);
		assert.ok(found, `Learned.java: ${constant} is gone`);
		assert.equal(learned[name], Number(found[1]), `constants.toml [learned] ${name}`);
	}
	// How many times is a choice of the user: its default stands with the settings of the phones.
	const { pages } = JSON.parse(
		read(repoPaths.abs('packages', 'features/touch-keyboard/catalog/common/settings'), 'pages.json')
	);
	const times = Object.values(pages)
		.flat()
		.flatMap((section) => section.rows ?? [])
		.find((row) => row.id === 'learnTimes');
	assert.equal(learned.times, times?.default, 'constants.toml [learned] times');
}

/** Replays the recorded cases through the host and compares each answer with its record. */
async function main() {
	const at = process.argv.indexOf('--host');
	if (at > 0) assert.ok(process.argv[at + 1], 'usage: --host <executable>');
	const alone = process.argv.includes('--host-alone');
	assert.ok(at > 0 || !alone, 'usage: --host-alone needs --host <executable>');
	const host =
		at > 0 ? path.resolve(process.argv[at + 1]) : BUILT.find((file) => fs.existsSync(file));
	const built = Boolean(host) && fs.existsSync(host);
	assert.ok(built || at < 0, `word engine host: ${host} does not exist`);
	if (!alone) checkLearnedLimits();
	const asked = await checkHostVectors(built ? host : null, alone);
	console.log(
		`word engine host: the requests of a driver answered as recorded by ${asked.join(', ')}.`
	);
	await checkPackedVectors(built ? host : null, alone);
	console.log(
		'word engine host: the same requests answered alike with French as a release publishes it.'
	);
	if (!alone) {
		const unpacked = await checkInflate();
		console.log(
			`word engine host: every published word file unpacked as zlib does by ${unpacked.join(', ')}.`
		);
		console.log(
			`word engine host: the words two mistakes away are found by their definition, and memory is freed between two questions, for ${checkModules().join(', ')}.`
		);
	}
	if (!built) {
		console.log('word engine host: no host to ask here; the Windows build and CI ask theirs.');
		return;
	}
	const vectors = JSON.parse(read(PACKAGE, 'tests', 'android', 'unit', 'context.cases.json'));
	const sources = JSON.parse(read(CATALOG, 'languages', 'context_sources.json')).languages;
	const names = sources.map((s) => `${s.language}=${path.basename(path.dirname(s.context.path))}`);
	const lines = replayLines(vectors);
	const answers = await askHost(host, lines, names);
	let compared = 0;
	lines.forEach(({ where, expected }, i) => {
		if (expected === undefined) return;
		assert.equal(answers[i], expected, `word engine host: ${where}`);
		compared++;
	});
	assert.ok(compared > 80, 'cases compared');
	console.log(`word engine host: ${compared} recorded cases answered as recorded.`);
}

main().catch((error) => {
	console.error(error.message);
	process.exitCode = 1;
});
