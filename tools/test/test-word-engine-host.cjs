// tools/test/test-word-engine-host.cjs

/**
 * ==============================================================================
 * MODULE: Windows Word Engine Host Replay
 * DESCRIPTION:
 * Holds what a driver asks the words service (host.lua) to its record
 * (word_host_vectors.json), on Lua 5.4 and LuaJIT as macOS and Linux run it,
 * and holds a built words host (words_host.c, beside the export host of the
 * layout editor: the shipped executable on Windows, its gcc build elsewhere)
 * to the same requests and to the shared cases of the word engines
 * (context.cases.json): every recorded case goes through the host's replay
 * request, in its sandbox, and the first answer that differs fails.
 * test-word-context.cjs asks the same host every drawn question too when
 * WORDS_HOST names it and Java is there to answer them.
 *
 * USAGE: npm run test:word-engine-host [-- --host <executable>]
 * Without --host, on Windows the one its build just made, else the committed one; elsewhere
 * the interpreters answer alone, and a host built here is named with --host.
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
				path.join(WINDOWS, 'build', 'native', 'lua_export', 'words_host.exe'),
				path.join(WINDOWS, 'vendor', 'words_host.exe')
			]
		: [];
const read = (...parts) => fs.readFileSync(path.join(...parts), 'utf8');

/** The number a source gives the one constant a pattern names. */
function constant(file, pattern) {
	const found = pattern.exec(read(PACKAGE, 'src', file));
	assert.ok(found, `${file} names how often it saves`);
	return found[1];
}
assert.equal(
	constant('windows/engine/words.ahk', /^global WORDS_LEARNED_SAVE_EVERY := (\d+)$/m),
	constant('common/engine/word_owner.lua', /^local LEARNED_SAVE_EVERY = (\d+)$/m),
	'the three computers write down the learned words as often'
);

/** Replays the recorded cases through the host and compares each answer with its record. */
async function main() {
	const at = process.argv.indexOf('--host');
	if (at > 0) assert.ok(process.argv[at + 1], 'usage: --host <executable>');
	const host =
		at > 0 ? path.resolve(process.argv[at + 1]) : BUILT.find((file) => fs.existsSync(file));
	const built = Boolean(host) && fs.existsSync(host);
	assert.ok(built || at < 0, `word engine host: ${host} does not exist`);
	const asked = await checkHostVectors(built ? host : null);
	console.log(
		`word engine host: the requests of a driver answered as recorded by ${asked.join(', ')}.`
	);
	await checkPackedVectors(built ? host : null);
	console.log(
		'word engine host: the same requests answered alike with French as a release publishes it.'
	);
	const unpacked = await checkInflate();
	console.log(
		`word engine host: every published word file unpacked as zlib does by ${unpacked.join(', ')}.`
	);
	console.log(
		`word engine host: the words two mistakes away are found by their definition, and memory is freed between two questions, for ${checkModules().join(', ')}.`
	);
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
