// tools/test/mutation/tools/build/gen-all.test.js

/**
 * ==============================================================================
 * MODULE: Run Every Generator Mutation Suite
 * DESCRIPTION:
 * Pins `npm run gen` (gen-all.cjs) over a fake registry: the listing,
 * the order of the runs, what each failure prints and the exit code; and the
 * launcher it calls (run-generator.cjs). No generator runs.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';

import { FAKE_BUILD, FAKE_TOOLS, fakeConsole, loadScript } from './lib/load-script.js';

const RED = '\x1b[31m';
const GREEN = '\x1b[32m';
const RESET = '\x1b[0m';
const ONE = { script: 'codegen/one.cjs', outputs: ['out/one.lua', 'out/shared.lua'] };
const TWO = { script: 'build/two.js', note: 'runs last', outputs: ['out/two.js'] };
const ON_DISK = [
	`${FAKE_TOOLS}/codegen/one.cjs`,
	`${FAKE_BUILD}/two.js`,
	'/repo/out/one.lua',
	'/repo/out/shared.lua',
	'/repo/out/two.js'
];

/** Thrown by the fake process.exit, which must stop the script as the real one does. */
class Exit extends Error {}

/**
 * Runs gen-all.cjs.
 * @param {object} [options]
 * @param {string[]} [options.args] Command line arguments.
 * @param {string[]} [options.disk] The absolute paths that exist.
 * @param {(script: string) => void} [options.generate] What running a generator does.
 * @param {boolean} [options.isSettled] Whether a run of all at once proves the outputs.
 * @returns {{exits: number[], lines: string[], ran: string[]}}
 */
function runAll({ args = [], disk = ON_DISK, generate = () => {}, isSettled = false } = {}) {
	const exits = [];
	const ran = [];
	const console = fakeConsole();
	try {
		loadScript('generators/gen-all.cjs', {
			modules: {
				fs: { existsSync: (target) => disk.includes(target) },
				path,
				'./generators.cjs': {
					GENERATORS: [ONE, TWO],
					allOutputs: () => [...ONE.outputs, ...TWO.outputs]
				},
				'./run-generator.cjs': {
					runGenerator(script) {
						ran.push(script);
						generate(script);
					}
				},
				'./settle-generators.cjs': {
					settleGenerators() {
						assert.ok(
							[ONE, TWO].every(({ script }) => disk.includes(`${FAKE_TOOLS}/${script}`)),
							'every generator is on disk'
						);
						return isSettled;
					}
				}
			},
			globals: {
				console,
				process: {
					argv: ['node', 'gen-all.cjs', ...args],
					exit(code) {
						exits.push(code);
						throw new Exit();
					}
				}
			}
		});
	} catch (error) {
		if (!(error instanceof Exit)) throw error;
	}
	return { exits, lines: console.lines, ran };
}

test('--list prints the registry, runs nothing and exits 0', () => {
	assert.deepEqual(runAll({ args: ['--list'] }), {
		exits: [0],
		ran: [],
		lines: [
			'log: codegen/one.cjs',
			'log:     out/one.lua',
			'log:     out/shared.lua',
			'log: build/two.js  — runs last',
			'log:     out/two.js',
			'log: \n2 generator(s), 3 distinct output(s).'
		]
	});
});

test('a full run goes through the registry in order and never calls exit', () => {
	assert.deepEqual(runAll(), {
		exits: [],
		ran: ['codegen/one.cjs', 'build/two.js'],
		lines: [
			`log:   ${GREEN}ok${RESET}  codegen/one.cjs`,
			`log:   ${GREEN}ok${RESET}  build/two.js`,
			`log: \n${GREEN}[OK] 2 generator(s) ran, 3 output(s) regenerated.${RESET}`
		]
	});
});

test('a run of all at once that proves the outputs is not repeated, and reads the same', () => {
	const inOrder = runAll();
	assert.deepEqual(runAll({ isSettled: true }), { ...inOrder, ran: [] });
	const disk = ON_DISK.filter((target) => !target.endsWith('shared.lua'));
	assert.deepEqual(runAll({ disk, isSettled: true }).exits, [1], 'a missing output still fails');
});

test('a registered script that is not on disk fails, and the others still run', () => {
	const disk = ON_DISK.filter((target) => !target.endsWith('one.cjs'));
	assert.deepEqual(runAll({ disk }), {
		exits: [1],
		ran: ['build/two.js'],
		lines: [
			`error: ${RED}[ERROR] codegen/one.cjs is in the registry but not on disk.${RESET}`,
			`log:   ${GREEN}ok${RESET}  build/two.js`,
			`error: \n${RED}1 generator step(s) failed.${RESET}`
		]
	});
});

test('a failing generator prints its indented output, both streams, and the run goes on', () => {
	const generate = (script) => {
		if (script === ONE.script)
			throw Object.assign(new Error('exit 1'), {
				stdout: Buffer.from('\nstarted\n'),
				stderr: Buffer.from('boom\nat line 3\n\n')
			});
	};
	assert.deepEqual(runAll({ generate }), {
		exits: [1],
		ran: ['codegen/one.cjs', 'build/two.js'],
		lines: [
			`error:   ${RED}FAILED${RESET}  codegen/one.cjs`,
			'error:       started\n      boom\n      at line 3',
			`log:   ${GREEN}ok${RESET}  build/two.js`,
			`error: \n${RED}1 generator step(s) failed.${RESET}`
		]
	});
});

test('a failure with one stream missing still shows the other', () => {
	for (const [stdout, stderr] of [
		[null, Buffer.from('boom')],
		[Buffer.from('boom'), null]
	]) {
		const { exits, lines } = runAll({
			generate() {
				throw Object.assign(new Error('exit 1'), { stdout, stderr });
			}
		});
		assert.deepEqual(exits, [1]);
		assert.equal(lines.filter((line) => line.includes('boom')).length, 2);
		assert.equal(lines.at(-1), `error: \n${RED}2 generator step(s) failed.${RESET}`);
	}
});

test('a declared output nothing produced fails the run once, naming each file', () => {
	const disk = ON_DISK.filter((target) => !/shared\.lua|two\.js$/.test(target));
	disk.push(`${FAKE_BUILD}/two.js`);
	const { exits, lines } = runAll({ disk });
	assert.deepEqual(exits, [1]);
	assert.deepEqual(lines.slice(2), [
		`error: ${RED}[ERROR] declared output(s) that do not exist after a full run:${RESET}`,
		'error:     - out/shared.lua',
		'error:     - out/two.js',
		`error: \n${RED}1 generator step(s) failed.${RESET}`
	]);
});

/**
 * Loads run-generator.cjs.
 * @param {string} [dirname] The folder it sits in.
 * @returns {{calls: unknown[][], generatorEnvironment: Function, runGenerator: Function}}
 */
function launcher(dirname = `${FAKE_BUILD}/generators`) {
	const calls = [];
	const { module } = loadScript('generators/run-generator.cjs', {
		dirname,
		modules: {
			'node:path': path,
			'node:child_process': { execFileSync: (...args) => calls.push(args) },
			'../../lib/repo-paths.cjs': { REPO_ROOT: '/repo' }
		},
		globals: { process: { execPath: '/bin/node', env: { HOME: '/me' } } }
	});
	return { calls, ...module.exports };
}

test('a generator runs in Node from the root, under the write preload', () => {
	const { calls, runGenerator } = launcher();
	assert.equal(runGenerator('codegen/one.cjs'), undefined);
	assert.deepEqual(calls, [
		[
			'/bin/node',
			[
				'--require',
				`${FAKE_BUILD}/generators/generated-writes.cjs`,
				`${FAKE_TOOLS}/codegen/one.cjs`
			],
			{ cwd: '/repo', maxBuffer: 1 << 26, stdio: 'pipe' }
		]
	]);
});

test('the environment gains the preload after the options it already has', () => {
	const { generatorEnvironment } = launcher();
	const preload = `--require "${FAKE_BUILD}/generators/generated-writes.cjs"`;
	assert.deepEqual(generatorEnvironment(), { HOME: '/me', NODE_OPTIONS: preload });
	const own = Object.freeze({ A: '1', NODE_OPTIONS: '--no-deprecation' });
	assert.deepEqual(generatorEnvironment(own), {
		A: '1',
		NODE_OPTIONS: `--no-deprecation ${preload}`
	});
	assert.deepEqual(generatorEnvironment({ NODE_OPTIONS: '' }), { NODE_OPTIONS: preload });
});

test('a Windows path reaches NODE_OPTIONS with forward slashes', () => {
	const { generatorEnvironment } = launcher(`C:${FAKE_BUILD.replaceAll('/', '\\')}\\generators`);
	assert.equal(
		generatorEnvironment({}).NODE_OPTIONS,
		`--require "C:${FAKE_BUILD}/generators/generated-writes.cjs"`
	);
});

// A process that cannot start has no output: the run must report it and go on
test('a failure with no stream at all still ends the run with every generator tried', () => {
	const { exits, ran, lines } = runAll({
		generate: () => {
			throw new Error('spawn failed');
		}
	});
	assert.deepEqual(exits, [1]);
	assert.equal(ran.length, 2);
	assert.equal(lines.at(-1), `error: \n${RED}2 generator step(s) failed.${RESET}`);
});

test('the missing stream of a failure adds no text of its own', () => {
	for (const [stdout, stderr] of [
		[null, Buffer.from('boom')],
		[Buffer.from('boom'), null]
	]) {
		const { lines } = runAll({
			generate() {
				throw Object.assign(new Error('exit 1'), { stdout, stderr });
			}
		});
		assert.deepEqual(
			lines.filter((line) => line.includes('boom')),
			['error:       boom', 'error:       boom']
		);
	}
});
