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
const crypto = require('node:crypto');
const fs = require('node:fs');
const net = require('node:net');
const os = require('node:os');
const path = require('node:path');
const { setTimeout: delay } = require('node:timers/promises');
const zlib = require('node:zlib');

const publishedWords = require('../../lib/published-words.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');
const { hostUse } = require('./lua-host-use.cjs');

const PACKAGE = repoPaths.abs('dictionary.package');
const SHARED = repoPaths.abs('ergoptia.shared');
const CATALOG = path.join(PACKAGE, 'catalog');
/** The data the drivers ship, beside the modules they borrow. */
const SHIPPED = path.join(SHARED, 'dictionary', 'data');

/** The Lua engine of macOS (Lua 5.4) and Linux (LuaJIT), with the names their interpreters go by. */
const LUA_ENGINES = [
	{ name: 'Lua 5.4', commands: ['lua5.4', 'lua'], version: /^Lua 5\.4/ },
	{ name: 'LuaJIT', commands: ['luajit'], version: /^LuaJIT 2\./ }
];
const LUA_TESTS = path.join(PACKAGE, 'tests', 'common', 'integration');
const LUA_REPLAY = path.join(LUA_TESTS, 'replay_context_cases.lua');
/** The tests of one module each: the words two mistakes away, then when the Windows host frees its memory. */
const LUA_CHECKS = ['check_distant.lua', 'check_rest.lua'].map((file) =>
	path.join(LUA_TESTS, file)
);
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

/** How long a host may take to serve its pipe, and between two tries to reach it, in milliseconds. */
const PIPE_WAIT_MS = 10000;
const PIPE_TRY_MS = 20;

/**
 * Connects to a pipe once its host serves it.
 * @param {string} name The pipe's name.
 * @returns {Promise<net.Socket>} The connection.
 */
async function connectPipe(name) {
	const until = Date.now() + PIPE_WAIT_MS;
	for (;;) {
		const socket = net.connect(`\\\\.\\pipe\\${name}`);
		const failure = await new Promise((resolve) => {
			socket.once('connect', () => resolve(null));
			socket.once('error', resolve);
		});
		if (!failure) return socket;
		if (Date.now() > until) throw failure;
		await delay(PIPE_TRY_MS);
	}
}

/**
 * Asks a built host its requests on its named pipe, as the Windows driver does, and checks that it ends once the
 * pipe closes.
 * @param {string} host The host's executable.
 * @param {string[]} folders Its three folders.
 * @param {string} input The requests, a line each.
 * @returns {Promise<string>} The answers.
 */
async function askPipe(host, folders, input) {
	const name = `words-test-${crypto.randomUUID()}`;
	const child = spawn(
		host,
		[...hostUse(host, 'words'), '--pipe', name, String(process.pid), ...folders],
		{
			stdio: ['ignore', 'ignore', 'pipe']
		}
	);
	const err = [];
	child.stderr.on('data', (chunk) => err.push(chunk));
	const ended = new Promise((resolve, reject) => {
		child.on('error', reject);
		child.on('close', resolve);
	});
	const socket = await connectPipe(name);
	const asked = input.split('\n').length - 1;
	let answers = '';
	await new Promise((resolve, reject) => {
		socket.setEncoding('utf8');
		socket.on('error', reject);
		socket.on('close', resolve);
		socket.on('data', (chunk) => {
			answers += chunk;
			if (answers.split('\n').length - 1 >= asked) resolve();
		});
		socket.write(input);
	});
	socket.destroy();
	const code = await ended;
	assert.equal(code, 0, `word engine host: ${Buffer.concat(err).toString('utf8')}`);
	return answers;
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
	const [opened, ...answers] = (
		await startWith(host, [...hostUse(host, 'words'), SHARED, CATALOG, CATALOG], `${input}\n`)
	).split('\n');
	assert.equal(opened, 'ok', `word engine host: ${opened}`);
	return answers;
}

/**
 * Asks requests to the Lua of each interpreter here, and to a built host when one is given, and compares every
 * answer with its record.
 * @param {{ask: string, answer: string}[]} steps The requests and their answers.
 * @param {string} data The data folder of the host.
 * @param {string} words The folder of its downloaded words.
 * @param {string|null} host The host's executable, or null.
 * @param {boolean} alone Whether the host is asked without the interpreters.
 * @returns {Promise<string[]>} Who answered.
 */
async function askEveryone(steps, data, words, host, alone) {
	const input = `${steps.map(({ ask }) => ask).join('\n')}\n`;
	const askers = (alone ? [] : LUA_ENGINES)
		.map((engine) => ({ name: engine.name, command: luaCommand(engine) }))
		.filter(({ command }) => command)
		.map(({ name, command }) => ({
			name,
			run: () =>
				startWith(command, [LUA_REPLAY, 'host', ...LUA_FOLDERS, SHARED, data, words], input)
		}));
	if (host)
		askers.push({
			name: 'the word engine host',
			run: () => startWith(host, [...hostUse(host, 'words'), SHARED, data, words], input)
		});
	if (host && process.platform === 'win32')
		askers.push({
			name: 'the word engine host on its pipe',
			run: () => askPipe(host, [SHARED, data, words], input)
		});
	// Windows runs the host, macOS and Linux the interpreters: CI has them where its drivers do.
	const interpreters = askers.length;
	assert.ok(
		alone || interpreters === LUA_ENGINES.length || !process.env.CI || process.platform === 'win32',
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
 * @param {boolean} alone Whether the host is asked without the interpreters.
 * @returns {Promise<string[]>} Who answered.
 */
function checkHostVectors(host, alone) {
	return askEveryone(hostVectors(), CATALOG, CATALOG, host, alone);
}

/**
 * What the Windows driver asks over the data it ships: the requests of the vectors under the names of the shipped
 * files, French loaded from the packed file of a release (published-words.cjs, packed.lua), then what it alone asks.
 * @param {string} packedName The name of the packed file.
 * @returns {{ask: string, answer: string}[]} The requests and their answers.
 */
function shippedSteps(packedName) {
	const listed = JSON.parse(fs.readFileSync(path.join(SHIPPED, 'word_downloads.json'), 'utf8'));
	// An offer is one field: its own tabs are written « \\t ».
	const offered = listed.languages.map(({ code, asset, bytes, sha256 }) =>
		[
			code,
			listed.release_download.replace('{tag}', 'v1.2.3').replace('{asset}', asset),
			String(bytes),
			sha256,
			`words-${code}-${sha256.slice(0, 16)}.gz`
		].join('\\t')
	);
	const steps = hostVectors().flatMap((step) => {
		if (step.ask.startsWith('open\t'))
			return [
				{
					ask: step.ask
						.replace('common/charset.txt', 'charset.txt')
						.replace('languages/context.toml', 'context.toml'),
					answer: step.answer
				}
			];
		if (!step.ask.startsWith('load\tfr\t')) return [step];
		return [
			{
				ask: 'load-packed\tfr\twords-fr-cut.gz',
				answer: 'refused\tthe words of fr are no words file: cut short'
			},
			{ ask: `load-packed\tfr\t${packedName}`, answer: step.answer }
		];
	});
	assert.ok(
		steps.some(({ ask }) => ask.startsWith('load-packed')) &&
			steps.some(({ ask }) => ask.endsWith('\tcharset.txt\tcontext.toml')),
		'the vectors open the service and load French'
	);
	return [
		...steps,
		{ ask: 'offers\t1.2.3\tword_downloads.json', answer: ['ok', ...offered].join('\t') },
		{ ask: 'offers\t\tword_downloads.json', answer: 'ok' },
		{ ask: `load-packed\tfr\t${packedName}`, answer: 'ok' },
		{ ask: 'languages\tfr\t', answer: 'ok' },
		// A letter beside the space bar is a space missed: only a layout whose keys are known tells which are.
		{ ask: 'keyboard\tazerty\tword_keyboards.json', answer: 'ok' },
		{ ask: 'correct\tnormal\tjevsuis', answer: 'ok\tje suis\t7\tsplit\tjevsuis' },
		{ ask: 'keyboard\tnone-such\tword_keyboards.json', answer: 'ok' },
		{ ask: 'correct\tnormal\tjevsuis', answer: 'none' },
		// The system's own layout, from what its keys type: « v » beside the space bar again.
		{ ask: 'typed-keys\tword_keyboards.json\tKeyV=v\tSpace= ', answer: 'ok' },
		{ ask: 'correct\tnormal\tjevsuis', answer: 'ok\tje suis\t7\tsplit\tjevsuis' },
		{ ask: 'typed-keys\tword_keyboards.json\tv', answer: 'refused\ta key that is no key: v' },
		// The coarse words that nothing writes when the user hides them; typed, they stay, a letter held too long too.
		{ ask: 'correct\tnormal\toh putian', answer: 'ok\tputain\t6\tedit\tputian' },
		{ ask: 'coarse\ton\tcoarse_words.json', answer: 'ok' },
		{ ask: 'correct\tnormal\toh putian', answer: 'none' },
		{ ask: 'correct\tnormal\toh putain', answer: 'none' },
		{ ask: 'correct\tnormal\toh puttain', answer: 'ok\tputain\t7\tedit\tputtain' },
		...['xputain', 'putaxin', 'putainx', 'ppputai', 'putainnx', 'puutainx'].map((typed) => ({
			ask: `correct\tnormal\toh ${typed}`,
			answer: 'none'
		})),
		{ ask: 'offer\tnormal\toh putian', answer: 'none' },
		{ ask: 'suggest\tnormal\t3\toh putai', answer: 'ok' },
		{ ask: 'coarse\toff', answer: 'ok' },
		{ ask: 'suggest\tnormal\t3\toh putai', answer: 'ok\tputain' }
	];
}

/**
 * Asks what the Windows driver does, over the data it ships and a folder of downloaded words of its own: every answer
 * is the one of the catalog's files. A file cut short is refused.
 * @param {string|null} host The host's executable, or null.
 * @param {boolean} alone Whether the host is asked without the interpreters.
 * @returns {Promise<string[]>} Who answered.
 */
async function checkPackedVectors(host, alone) {
	const words = fs.mkdtempSync(path.join(os.tmpdir(), 'words-packed-'));
	try {
		const packed = publishedWords.packedWords('fr');
		const name = `words-fr-${publishedWords.digestOf(packed).slice(0, 16)}.gz`;
		fs.writeFileSync(path.join(words, name), packed);
		const cut = zlib.gzipSync(zlib.gunzipSync(packed).subarray(0, 4096));
		fs.writeFileSync(path.join(words, 'words-fr-cut.gz'), cut);
		return await askEveryone(shippedSteps(name), SHIPPED, words, host, alone);
	} finally {
		fs.rmSync(words, { recursive: true, force: true });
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

/**
 * Holds the search of the words two mistakes away to its definition and to its number of instructions
 * (check_distant.lua), and the Windows host to freeing its memory between two questions (check_rest.lua), with the
 * Lua of each interpreter here.
 * @returns {string[]} Who was checked.
 */
function checkModules() {
	const engines = LUA_ENGINES.map((engine) => ({
		name: engine.name,
		command: luaCommand(engine)
	})).filter(({ command }) => command);
	for (const { name, command } of engines) {
		for (const check of LUA_CHECKS) {
			const checked = spawnSync(
				command,
				[LUA_REPLAY, 'run', ...LUA_FOLDERS, SHARED, CATALOG, check],
				{ encoding: 'utf8' }
			);
			assert.equal(checked.status, 0, `${name}: ${path.basename(check)}: ${checked.stderr}`);
			assert.equal(checked.stdout, 'ok\n', `${name}: ${path.basename(check)}`);
		}
	}
	return engines.map(({ name }) => name);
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
	checkModules,
	checkPackedVectors,
	regressionLines,
	replayLua
};
