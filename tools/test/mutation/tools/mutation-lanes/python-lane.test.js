// tools/test/mutation/tools/mutation-lanes/python-lane.test.js

/**
 * ==============================================================================
 * MODULE: Python Lane Verdicts
 * DESCRIPTION:
 * A small tree of Python: which tests reach a statement and in what order, what
 * a kept measure depends on, and when a red test is allowed to count. A test
 * that only reads the source, or runs too long, must not make a false verdict.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import host from '../../../../lib/host/python.cjs';
import { listMutants } from '../../../../mutation/mutants.cjs';
import { openPythonLane } from '../../../../mutation/python-lane.cjs';
import { copyTree, write } from './lib/repository.js';

const skip =
	spawnSync(host.pythonExecutable(), ['-c', 'import os, sys; os.fork; sys.monitoring']).status !==
		0 && 'needs CPython 3.12+ on a POSIX host';

const SOURCE = `LIMIT = 3


def over(count):
    return count > LIMIT


def double(count):
    return count * 2


def unused():
    return 9
`;

const UNIT = `import sys, time, unittest
sys.path.insert(0, ".")
import mod


class Cases(unittest.TestCase):
    def test_over(self):
        self.assertTrue(mod.over(4))
        self.assertFalse(mod.over(3))

    def test_slow(self):
        time.sleep(1.2)
        self.assertTrue(mod.over(4))

    def test_double(self):
        self.assertEqual(mod.double(2), 4)

    def test_skipped(self):
        self.skipTest("never here")

    def test_red(self):
        self.fail("red without any mutant")


if __name__ == "__main__":
    unittest.main()
`;

// Green only while the text holds what it did.
const READER = `import sys
sys.path.insert(0, ".")
import mod
assert mod.double(2) == 4
assert open("mod.py").read() == ${JSON.stringify(SOURCE)}
`;

/** A lane over the tree, with what it printed. */
async function withLane(files, body, { cache = new Map(), tests = () => true } = {}) {
	const base = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-py-lane-')));
	const tree = path.join(base, 'real');
	write(tree, files);
	const root = copyTree(tree, path.join(base, 'w0'));
	const said = [];
	const log = console.log;
	let lane = null;
	try {
		console.log = (text) => said.push(text);
		const open = () =>
			openPythonLane({
				tree,
				files: Object.keys(files),
				roots: [root],
				cache: { get: (key) => cache.get(key), set: (key, value) => cache.set(key, value) },
				tests,
				each: async (items, job) => {
					for (const item of items) await job(item, 0);
				}
			});
		lane = await open();
		await body({ lane, said, tree, root, cache, open });
	} finally {
		console.log = log;
		lane?.dispose();
		fs.rmSync(base, { recursive: true, force: true });
	}
}

const MODULE = { 'mod.py': SOURCE, 'test_mod.py': UNIT, 'test_reader.py': READER };
const mutant = (original, replacement) => ({
	...listMutants(SOURCE, 'python').find(
		(found) => found.original === original && found.replacement === replacement
	),
	paths: ['mod.py'],
	source: SOURCE
});

test('the green tests of each file are kept, the quickest first', { skip }, () =>
	withLane(MODULE, ({ lane, said }) => {
		assert.deepEqual([...lane.coverage.keys()].sort(), ['test_mod.py', 'test_reader.py']);
		const names = lane.coverage.get('test_mod.py').green.map(({ name }) => name.split('.').pop());
		assert.deepEqual(names.slice(-1), ['test_slow']);
		assert.deepEqual(names.sort(), ['test_double', 'test_over', 'test_slow']);
		assert.equal(said.length, 1);
		assert.match(said[0], /red without any mutant, left out: test_mod\.py: .*test_red: /);
		assert.match(lane.hashOf('test_mod.py'), /^[0-9a-f]{16}$/);
		assert.deepEqual(lane.loads(['x', 'y']), [true, true]);
	})
);

test('a statement is judged by what reaches it, readers first, slow last', { skip }, () =>
	withLane(MODULE, ({ lane }) => {
		const plan = lane.reaching(['mod.py'], mutant('>', '>='));
		assert.deepEqual(
			plan.map(({ file, rank }) => [file, rank]),
			[
				['test_mod.py', 1],
				['test_mod.py', 2]
			]
		);
		assert.deepEqual(
			plan[0].units.map(([name]) => name.split('.').pop()),
			['test_over']
		);
		assert.equal(plan[0].units[0][1], 10);
		assert.deepEqual(lane.select(['mod.py'], mutant('>', '>=')), ['test_mod.py']);
		assert.deepEqual(lane.select(['mod.py'], mutant('9', '10')), []);
		const constant = lane.reaching(['mod.py'], mutant('3', '4'));
		assert.equal(constant[0].rank, 0);
		// A constant is executed when the module is imported: every test of the file can see it.
		assert.deepEqual(
			constant.filter(({ file }) => file === 'test_mod.py').flatMap(({ units }) => units.length),
			[1, 1, 1]
		);
	})
);

test('a red test that passes with a comment added counts', { skip }, () =>
	withLane({ 'mod.py': SOURCE, 'test_mod.py': UNIT }, async ({ lane, said, root }) => {
		said.length = 0;
		fs.writeFileSync(path.join(root, 'mod.py'), SOURCE.replace('count * 2', 'count / 2 + 1'));
		assert.deepEqual(await lane.judge(0, ['test_mod.py'], undefined, mutant('*', '/')), {
			state: 'killed',
			tests: ['test_mod.py']
		});
		assert.deepEqual(said, []);
	})
);

test('a test reading the source is left out, the mutant judged by the others', { skip }, () =>
	withLane({ 'mod.py': SOURCE, 'test_reader.py': READER }, async ({ lane, said, root }) => {
		const found = mutant('*', '/');
		fs.writeFileSync(path.join(root, 'mod.py'), SOURCE.replace('count * 2', 'count / 2'));
		const verdict = await lane.judge(0, ['test_reader.py'], undefined, found);
		assert.equal(verdict.state, 'survived');
		assert.match(said.at(-1), /red when only a comment changes, left out for mod\.py: test_reader/);
		assert.deepEqual(lane.select(['mod.py'], found), []);
		assert.equal(fs.readFileSync(path.join(root, 'mod.py'), 'utf8'), SOURCE.replace('* 2', '/ 2'));
	})
);

test('a measure is kept while the file and every source stay the same', { skip }, async () => {
	const cache = new Map();
	const files = {
		'mod.py': SOURCE,
		'test_good.py': 'import sys\nsys.path.insert(0, ".")\nimport mod\nassert mod.double(1) == 2\n'
	};
	await withLane(files, () => {}, { cache });
	assert.equal(cache.size, 1);
	await withLane(files, () => {}, { cache });
	assert.equal(cache.size, 1);
	await withLane({ ...files, 'mod.py': `${SOURCE}# more\n` }, () => {}, { cache });
	assert.equal(cache.size, 2);
	await withLane({ ...files, 'other.json': '{}' }, () => {}, { cache });
	assert.equal(cache.size, 3);
	await withLane({ ...files, 'note.txt': 'x' }, () => {}, { cache });
	assert.equal(cache.size, 3);
});

test(
	'a measure with a red test is taken again, a file never green is not kept',
	{ skip },
	async () => {
		const cache = new Map();
		await withLane(MODULE, () => {}, { cache });
		assert.equal(cache.size, 1);
		await assert.rejects(
			withLane({ 'mod.py': SOURCE, 'test_broken.py': 'import nothing_here\n' }, () => {}, {
				cache
			}),
			/no test of the python lane is green/
		);
		assert.equal(cache.size, 1);
	}
);

test('a lane without a test file is refused', { skip }, async () => {
	await assert.rejects(
		withLane({ 'mod.py': SOURCE }, () => {}),
		/the python lane selects no test file/
	);
	await assert.rejects(
		withLane(MODULE, () => {}, { tests: () => false }),
		/the python lane selects no test file/
	);
});

test('a disposed server ends even when its signal is lost', { skip }, () =>
	withLane(MODULE, async ({ lane }) => {
		// Python defers a signal that lands just before it blocks on its input,
		// which the lane then holds open: the server never ends.
		const children = [...lane.servers.values()].map(({ child }) => child);
		assert.ok(children.length > 0);
		const signals = children.map((child) => child.kill.bind(child));
		for (const child of children) child.kill = () => true;
		const ended = children.map((child) => new Promise((resolve) => child.once('exit', resolve)));
		let timer;
		try {
			lane.dispose();
			const late = new Promise((resolve) => (timer = setTimeout(resolve, 15000, 'still running')));
			assert.notEqual(await Promise.race([Promise.all(ended), late]), 'still running');
		} finally {
			clearTimeout(timer);
			for (const [index, child] of children.entries())
				if (child.exitCode === null) signals[index]('SIGKILL');
		}
	})
);
