// tools/test/lib/word-replay-lua.cjs

/**
 * ==============================================================================
 * MODULE: Replay Of The Word Questions By The Computers' Engine
 * DESCRIPTION:
 * Asks the Lua word engine of macOS (Lua 5.4) and Linux (LuaJIT) the lines
 * test-word-context.cjs asks the Java engine, and fails on the first answer
 * that differs from Java's, recorded or not. CI has both interpreters;
 * elsewhere a missing one is said and skipped.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawn, spawnSync } = require('node:child_process');
const path = require('node:path');

const repoPaths = require('../../lib/repo-paths.cjs');

const PACKAGE = repoPaths.abs('dictionary.package');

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
	await Promise.all(
		LUA_ENGINES.map(async (engine) => {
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
				await startWith(
					command,
					[LUA_REPLAY, ...LUA_FOLDERS, repoPaths.abs('ergoptia.shared'), ...args],
					input
				)
			).split('\n');
			lines.forEach(({ where }, i) => assert.equal(lua[i], answers[i], `${engine.name}: ${where}`));
			console.log(`word context: Java and ${engine.name} answer ${lines.length} lines alike.`);
		})
	);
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

module.exports = { regressionLines, replayLua };
