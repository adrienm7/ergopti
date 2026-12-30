// tools/test/lib/word-replay-lua.cjs

/**
 * ==============================================================================
 * MODULE: Replay Of The Word Questions By The Computers' Engine
 * DESCRIPTION:
 * Asks the Lua word engine of macOS (Lua 5.4) and Linux (LuaJIT) the lines
 * test-word-context.cjs asks the Java engine, and fails on the first answer
 * that differs from Java's, recorded or not, and so does the Windows word
 * engine host when WORDS_HOST names a build of it. CI has both
 * interpreters; elsewhere a missing one is said and skipped.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawn, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const zlib = require('node:zlib');

const publishedWords = require('../../lib/published-words.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');

const PACKAGE = repoPaths.abs('dictionary.package');
const SHARED = repoPaths.abs('ergoptia.shared');
const CATALOG = path.join(PACKAGE, 'catalog');

/** The Lua engine of macOS (Lua 5.4) and Linux (LuaJIT), with the names their interpreters go by. */
const LUA_ENGINES = [
	{ name: 'Lua 5.4', commands: ['lua5.4', 'lua'], version: /^Lua 5\.4/ },
	{ name: 'LuaJIT', commands: ['luajit'], version: /^LuaJIT 2\./ }
];
const LUA_REPLAY = path.join(PACKAGE, 'tests', 'common', 'integration', 'replay_context_cases.lua');
/** Where its modules are: those written by hand, then those generated. */
const LUA_FOLDERS = ['src', '_generated'].map((root) =>
	path.join(PACKAGE, root, 'common', 'engine', 'words')
);

/**
 * The interpreter of one Lua engine on this host, or null.
 * @param {{commands: string[], version: RegExp}} engine The engine.
 * @returns {string|null} Its command.
 */
function luaCommand(engine) {
	for (const command of engine.commands) {
		const probe = spawnSync(command, ['-v'], { encoding: 'utf8' });
		if (!probe.error && engine.version.test(`${probe.stdout}${probe.stderr}`)) return command;
	}
	return null;
}

/**
 * Runs a program with an input and answers its output once it ends, failing with it otherwise.
 * @param {string} command Program.
 * @param {string[]} args Arguments.
 * @param {string} input Standard input.
 * @returns {Promise<string>} Standard output.
 */
function startWith(command, args, input) {
	return new Promise((resolve, reject) => {
		const child = spawn(command, args, { stdio: ['pipe', 'pipe', 'pipe'] });
		const out = [];
		const err = [];
		child.stdout.on('data', (chunk) => out.push(chunk));
		child.stderr.on('data', (chunk) => err.push(chunk));
		child.on('error', reject);
		child.on('close', (code) => {
			if (code === 0) resolve(Buffer.concat(out).toString('utf8'));
			else reject(new Error(`${command}: ${Buffer.concat(err).toString('utf8')}`));
		});
		child.stdin.end(input);
	});
}

/**
 * Replays the lines with the Lua engine of the computers, on each interpreter, and compares every answer with
 * Java's, recorded or not. CI has both interpreters; elsewhere a missing one is said and skipped.
 * @param {{line: string, where: string}[]} lines The lines.
 * @param {string[]} args The catalog, then the languages, as ReplayContextCases takes them.
 * @param {string[]} answers The answers of the Java engine.
 */
async function replayLua(lines, args, answers) {
	const input = `${lines.map(({ line }) => line).join('\n')}\n`;
	const host = process.env.WORDS_HOST;
	await Promise.all([
		host && replayHost(host, lines, args.slice(1), answers),
		...LUA_ENGINES.map(async (engine) => {
			const command = luaCommand(engine);
			if (!command) {
				assert.ok(
					!process.env.CI,
					`word context: CI needs ${engine.name} to replay the computers' engine`
				);
				console.log(
					`word context: no ${engine.name} here, the computers' engine is replayed by CI.`
				);
				return;
			}
			const lua = (
				await startWith(command, [LUA_REPLAY, 'cases', ...LUA_FOLDERS, SHARED, ...args], input)
			).split('\n');
			lines.forEach(({ where }, i) => assert.equal(lua[i], answers[i], `${engine.name}: ${where}`));
			console.log(`word context: Java and ${engine.name} answer ${lines.length} lines alike.`);
		})
	]);
}

/**
 * Asks lines of ReplayContextCases to a built word engine host, in its sandbox: the shared modules mounted for the
 * drivers, the catalog as its data.
 * @param {string} host The host's executable.
 * @param {{line: string}[]} lines The lines.
 * @param {string[]} names The languages, « fr=french ».
 * @returns {Promise<string[]>} One answer for each line.
 */
async function askHost(host, lines, names) {
	const input = [
		`replay-open\t${names.join(',')}`,
		...lines.map(({ line }) => `replay\t${line}`)
	].join('\n');
	const [opened, ...answers] = (await startWith(host, [SHARED, CATALOG], `${input}\n`)).split('\n');
	assert.equal(opened, 'ok', `word engine host: ${opened}`);
	return answers;
}

/**
 * Asks requests to the Lua of each interpreter here, and to a built host when one is given, and compares every
 * answer with its record.
 * @param {{ask: string, answer: string}[]} steps The requests and their answers.
 * @param {string} data The data folder of the host.
 * @param {string|null} host The host's executable, or null.
 * @returns {Promise<string[]>} Who answered.
 */
async function askEveryone(steps, data, host) {
	const input = `${steps.map(({ ask }) => ask).join('\n')}\n`;
	const askers = LUA_ENGINES.map((engine) => ({ name: engine.name, command: luaCommand(engine) }))
		.filter(({ command }) => command)
		.map(({ name, command }) => ({
			name,
			run: () => startWith(command, [LUA_REPLAY, 'host', ...LUA_FOLDERS, SHARED, data], input)
		}));
	if (host)
		askers.push({
			name: 'the word engine host',
			run: () => startWith(host, [SHARED, data], input)
		});
	// Windows runs the host, macOS and Linux the interpreters: CI has them where its drivers do.
	const interpreters = askers.length;
	assert.ok(
		interpreters === LUA_ENGINES.length || !process.env.CI || process.platform === 'win32',
		'word engine host: CI needs Lua 5.4 and LuaJIT'
	);
	for (const { name, run } of askers) {
		const answers = (await run()).split('\n');
		steps.forEach(({ ask, answer }, i) =>
			assert.equal(answers[i], answer, `${name}: « ${ask.split('\t')[0]} », step ${i + 1}`)
		);
	}
	return askers.map(({ name }) => name);
}

/** The requests of a driver and their answers (word_host_vectors.json). */
function hostVectors() {
	return JSON.parse(
		fs.readFileSync(path.join(PACKAGE, 'tests', 'common', 'unit', 'word_host_vectors.json'), 'utf8')
	).steps;
}

/**
 * Asks the requests of word_host_vectors.json, the catalog as the data folder.
 * @param {string|null} host The host's executable, or null.
 * @returns {Promise<string[]>} Who answered.
 */
function checkHostVectors(host) {
	return askEveryone(hostVectors(), CATALOG, host);
}

/**
 * Asks the same requests with French loaded from the file a release publishes, as a driver downloads and unpacks
 * it (published-words.cjs, packed.lua): every answer is the one of the catalog's files. A file cut short is refused.
 * @param {string|null} host The host's executable, or null.
 * @returns {Promise<string[]>} Who answered.
 */
async function checkPackedVectors(host) {
	const data = fs.mkdtempSync(path.join(os.tmpdir(), 'words-packed-'));
	try {
		for (const file of ['common/charset.txt', 'languages/context.toml']) {
			fs.mkdirSync(path.join(data, path.dirname(file)), { recursive: true });
			fs.copyFileSync(path.join(CATALOG, file), path.join(data, file));
		}
		const packed = publishedWords.packedWords('fr');
		const unpacked = zlib.gunzipSync(packed);
		const name = `words-fr-${publishedWords.digestOf(packed).slice(0, 16)}.txt`;
		fs.writeFileSync(path.join(data, name), unpacked);
		fs.writeFileSync(path.join(data, 'words-fr-cut.txt'), unpacked.subarray(0, 4096));
		const steps = hostVectors().flatMap((step) => {
			if (!step.ask.startsWith('load\tfr\t')) return [step];
			return [
				{
					ask: 'load-packed\tfr\twords-fr-cut.txt',
					answer: 'refused\tthe words of fr are no words file: cut short'
				},
				{ ask: `load-packed\tfr\t${name}`, answer: step.answer }
			];
		});
		assert.ok(
			steps.some(({ ask }) => ask.startsWith('load-packed')),
			'the vectors load French'
		);
		return await askEveryone(steps, data, host);
	} finally {
		fs.rmSync(data, { recursive: true, force: true });
	}
}

/**
 * Unpacks the file of every language a release publishes, and planted gzip files of every block kind, with the
 * Lua of each interpreter here, and holds each to zlib's bytes (data/inflate.lua).
 * @returns {Promise<string[]>} Who unpacked them.
 */
async function checkInflate() {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'words-inflate-'));
	try {
		const repeated = Buffer.from('mots en contexte '.repeat(4000));
		const scattered = Buffer.from(Array.from({ length: 70000 }, (_, i) => (i * 7919) % 251));
		const files = {
			...Object.fromEntries(
				Object.keys(publishedWords.LANGUAGES).map((code) => [
					code,
					publishedWords.packedWords(code)
				])
			),
			stored: zlib.gzipSync(scattered, { level: 0 }),
			fixed: zlib.gzipSync(repeated, { strategy: zlib.constants.Z_FIXED }),
			dynamic: zlib.gzipSync(Buffer.concat([repeated, scattered]), { level: 9 }),
			empty: zlib.gzipSync(Buffer.alloc(0))
		};
		const engines = LUA_ENGINES.map((engine) => ({
			name: engine.name,
			command: luaCommand(engine)
		})).filter(({ command }) => command);
		for (const [name, packed] of Object.entries(files)) {
			const file = path.join(folder, `${name}.gz`);
			fs.writeFileSync(file, packed);
			const expected = zlib.gunzipSync(packed);
			for (const { name: engine, command } of engines) {
				const unpacked = spawnSync(
					command,
					[LUA_REPLAY, 'inflate', ...LUA_FOLDERS, SHARED, CATALOG, file],
					{
						maxBuffer: 64 * 1024 * 1024
					}
				);
				assert.equal(unpacked.status, 0, `${engine}: ${name}.gz: ${unpacked.stderr}`);
				assert.ok(
					unpacked.stdout.equals(expected),
					`${engine}: ${name}.gz unpacks to zlib's bytes`
				);
			}
		}
		return engines.map(({ name }) => name);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

/** Holds the word engine host to Java on every line, recorded or not. */
async function replayHost(host, lines, names, answers) {
	const answered = await askHost(host, lines, names);
	lines.forEach(({ where }, i) =>
		assert.equal(answered[i], answers[i], `word engine host: ${where}`)
	);
	console.log(`word context: Java and the word engine host answer ${lines.length} lines alike.`);
}

/**
 * Questions that once had another answer in Lua than in Java, asked to every engine beside the drawn ones: a noun
 * with a letter doubled inside a German sentence is left alone, its doubled letter never written once in its place.
 * @returns {{line: string, where: string}[]} The lines, in the form of ReplayContextCases.
 */
function regressionLines() {
	const nouns = ['Freundd', 'Hausse', 'Probleem', 'Grundd'];
	return nouns.flatMap((noun) =>
		['', 'das'].map((next) => ({
			line: [
				'correct',
				'de',
				'de',
				'qwertz',
				'normal',
				`Ich habe ${noun}`,
				'',
				'',
				next,
				'',
				''
			].join('\t'),
			where: `regression: « Ich habe ${noun} »${next ? ` before « ${next} »` : ''}`
		}))
	);
}

module.exports = {
	askHost,
	checkHostVectors,
	checkInflate,
	checkPackedVectors,
	LUA_ENGINES,
	luaCommand,
	regressionLines,
	replayLua
};
