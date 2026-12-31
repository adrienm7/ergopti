// tools/test/mutation/tools/mutation-lanes/python-lane-servers.test.js

/**
 * ==============================================================================
 * MODULE: Servers of the Python Lane
 * DESCRIPTION:
 * Which interpreter each server of python-lane.cjs runs, what a host or a
 * server that fails says, and what a measure keeps.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import { lane, measured, skip, withInterpreter } from './lib/fake-python-lane.js';
import { write } from './lib/repository.js';

/** Runs a body over a lane, then removes it. */
async function withLane(body, options) {
	const made = await lane(options);
	try {
		return await body(made);
	} finally {
		made.dispose();
	}
}

/** What a body prints. */
async function printed(body) {
	const said = [];
	const log = console.log;
	console.log = (text) => said.push(text);
	try {
		await body();
	} finally {
		console.log = log;
	}
	return said;
}

test('an interpreter without fork or line events is refused', { skip }, () =>
	withInterpreter('case "$2" in *sys.monitoring*) exit 1 ;; esac\nexit 0', () =>
		assert.rejects(lane(), /the python lane needs CPython 3\.12\+ on a POSIX host/)
	)
);

test('a host that cannot make the measuring environment says why', { skip }, () =>
	withInterpreter('case "$2" in venv) echo boom >&2; exit 1 ;; esac\nexit 0', () =>
		withLane(({ made }) =>
			assert.throws(() => made.server(0, 'measure'), /no environment to measure with: boom/)
		)
	)
);

for (const [how, lines, reason] of [
	['leaves with a status', 'exit 3', '3'],
	['is killed', 'kill -9 $$', 'SIGKILL']
])
	test(`a request whose server ${how} is refused and says so`, { skip }, () =>
		withInterpreter(`case "$1" in *python_server.py) ${lines} ;; esac\nexit 0`, () =>
			withLane(async ({ made }) => {
				const late = new Promise((resolve) => setTimeout(resolve, 10000, 'no answer').unref());
				await assert.rejects(
					Promise.race([made.server(0, 'judge').request({}), late]),
					new RegExp(`the Python server ended: ${reason}$`)
				);
			})
		)
	);

test('a request to a server that already ended is refused, the run not lost', { skip }, () =>
	withInterpreter('case "$1" in *python_server.py) exit 4 ;; esac\nexit 0', () =>
		withLane(async ({ made }) => {
			const server = made.server(0, 'judge');
			await new Promise((resolve) => server.child.once('exit', resolve));
			const late = new Promise((resolve) => setTimeout(resolve, 10000, 'no answer').unref());
			await assert.rejects(Promise.race([server.request({}), late]), /the Python server ended: 4$/);
		})
	)
);

test('a write its server no longer reads leaves the reason to its exit', { skip }, () =>
	withInterpreter('case "$1" in *python_server.py) exec sleep 60 ;; esac\nexit 0', () =>
		withLane(async ({ made }) => {
			const { child, request } = made.server(0, 'judge');
			// What a pipe says when the process at its end is gone, before the exit is told.
			child.stdin.destroy(new Error('write EPIPE'));
			await new Promise((resolve) => child.stdin.once('close', resolve));
			child.kill('SIGKILL');
			await new Promise((resolve) => child.once('exit', resolve));
			await assert.rejects(request.call(made.server(0, 'judge'), {}), /ended: SIGKILL$/);
		})
	)
);

test('a request whose server never starts is refused and says so', { skip }, () =>
	withInterpreter('exit 0', (python) =>
		withLane(async ({ made }) => {
			fs.rmSync(python);
			const late = new Promise((resolve) => setTimeout(resolve, 10000, 'no answer').unref());
			await assert.rejects(
				Promise.race([made.server(0, 'judge').request({}), late]),
				// The script that starts it names the missing program in the output of the run.
				/the Python server ended: 125$/
			);
		})
	)
);

test('a request whose server has no folder to run in is refused and says so', { skip }, () =>
	withLane(async ({ made, root }) => {
		fs.rmSync(root, { recursive: true });
		const late = new Promise((resolve) => setTimeout(resolve, 10000, 'no answer').unref());
		await assert.rejects(
			Promise.race([made.server(0, 'judge').request({}), late]),
			/the Python server ended: Error: spawn .*ENOENT/
		);
	})
);

const refuses =
	skip ||
	(process.platform !== 'linux' && 'only Linux refuses it') ||
	(spawnSync('luajit', ['-v']).error && 'needs luajit');

test('a server reaches its own processes, never every one of the user', { skip: refuses }, () => {
	// Signal 0 only asks whether there is a process to signal.
	const ask = `bash -c 'kill -0 -1 2>/dev/null; all=$?; kill -0 $$; echo "[$all,$?]"; read -r _'`;
	return withInterpreter(`case "$1" in *python_server.py) ${ask} ;; esac\nexit 0`, () =>
		withLane(async ({ made }) => {
			// The answer may come before the question: the server is asked at once.
			assert.deepEqual(await made.server(0, 'judge').request({}), [1, 0]);
		})
	);
});

/** The interpreter a server was started with. */
const interpreterOf = ({ child }) => child.spawnargs.at(-2);

test('mutants are judged by the ordinary interpreter, measures by a recorder', { skip }, () =>
	withLane(({ made, base }) => {
		assert.equal(interpreterOf(made.server(0, 'judge')), made.python);
		const recorder = path.join(base, 'python-0', 'bin', 'python3');
		assert.equal(interpreterOf(made.server(0, 'measure')), recorder);
		assert.equal(made.server(0, 'measure'), made.server(0, 'measure'));
	})
);

test('the temporary folder of the servers is a short neutral one', { skip }, () =>
	withLane(({ made }) => {
		assert.equal(path.dirname(made.temporary), os.tmpdir());
		assert.match(path.basename(made.temporary), /^py-\w{6}$/);
	})
);

test(
	'a process leaving early disposes of the lane, a disposed one waits for no exit',
	{ skip },
	() =>
		withLane(({ made }) => {
			assert.ok(process.listeners('exit').includes(made.end));
			const signals = [];
			const { child } = made.server(0, 'judge');
			const kill = child.kill.bind(child);
			child.kill = (signal) => {
				signals.push(signal);
				return kill(signal);
			};
			made.end();
			assert.deepEqual(signals, ['SIGTERM']);
			assert.equal(fs.existsSync(made.temporary), false);
			assert.equal(process.listeners('exit').includes(made.end), false);
		})
);

test('a file is read once for its state', { skip }, () =>
	withLane(({ made, tree }) => {
		const before = made.hashOf('test_a.py');
		write(tree, { 'test_a.py': 'import os\n' });
		assert.equal(made.hashOf('test_a.py'), before);
	})
);

test('a cached measure starts no interpreter', { skip }, () =>
	withLane(({ made }) => {
		assert.equal(made.servers.size, 0);
		assert.deepEqual([...made.coverage.keys()], ['test_a.py']);
	})
);

test('a file red as a whole keeps nothing and says why', { skip }, () =>
	withLane(async ({ made }) => {
		made.coverage.clear();
		const stored = [];
		made.cache = { get: () => undefined, set: (key) => stored.push(key) };
		made.server = () => ({ request: async () => ({ red: 'boom' }) });
		const said = await printed(() => made.measure('test_a.py', 0));
		assert.deepEqual(said, ['  red without any mutant, left out: test_a.py: the file: boom']);
		assert.deepEqual(stored, []);
		assert.equal(made.coverage.size, 0);
	})
);

test('a measure all green is stored for the next run', { skip }, () =>
	withLane(async ({ made }) => {
		const stored = [];
		made.cache = { get: () => undefined, set: (key, value) => stored.push(value) };
		made.server = () => ({ request: async () => measured('fresh') });
		assert.deepEqual(await printed(() => made.measure('test_a.py', 0)), []);
		assert.deepEqual(stored, [measured('fresh')]);
	})
);

test('the state of a test changes with the fixture it names', { skip }, async () => {
	const stateWith = (text) =>
		withLane(({ made }) => made.hashOf('test_a.py'), {
			files: { 'test_a.py': 'open("fixtures/cases.csv")\n', 'fixtures/cases.csv': text }
		});
	assert.equal(await stateWith('1'), await stateWith('1'));
	assert.notEqual(await stateWith('1'), await stateWith('2'));
});
