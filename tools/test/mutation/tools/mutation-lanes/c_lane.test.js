// tools/test/mutation/tools/mutation-lanes/c_lane.test.js

/**
 * ==============================================================================
 * MODULE: C Lane Runs
 * DESCRIPTION:
 * A planted source and its test program: which cases reach a mutant, what kills
 * it, and what stops the lane. A crash and a read past an end kill, a failure
 * that does not come back does not, and nothing is left in the sandbox.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { openCLane } from '../../../../mutation/c_lane.cjs';
import { listCMutants } from '../../../../mutation/c_mutants.cjs';
import { copyTree, repository } from './lib/repository.js';

const skip =
	(process.platform !== 'linux' && 'the c lane runs on Linux') ||
	(process.getuid() === 0 && 'the c lane refuses root') ||
	(['gcc', 'clang', 'gcov'].some((name) => spawnSync(name, ['--version']).error) &&
		'needs gcc and clang') ||
	(spawnSync('unshare', ['-Urmnp', '--fork', 'true']).status !== 0 && 'needs user namespaces');

const SOURCE = `static const int LIMIT = 3;
int over(int count) { return count > LIMIT; }
int item(int index) {
	int items[2];
	items[0] = 7;
	items[1] = 9;
	return items[index % 2];
}
int alone(void) { return 1; }
int spin(int count) {
	while (count > 0) count &= count - 1;
	return count;
}
`;
const TESTS = `#include <stdio.h>
#include <string.h>
#include <unistd.h>
int over(int), item(int), alone(void), spin(int);
static int test_over(void) { return !over(3) && over(4); }
static int test_item(void) { return item(1) == 9 && item(2) == 7; }
static int test_spin(void) { return spin(2) == 0; }
/* Fails the first time it meets a changed item(), then never again. */
static int test_flaky(void) {
	if (item(0) == 7 || access(FLAG, F_OK) == 0) return 1;
	fclose(fopen(FLAG, "w"));
	return 0;
}
typedef struct { const char *name; int (*run)(void); } Case;
int main(int argc, char **argv) {
	static const Case tests[] = {
		{"over", test_over},
		{"item", test_item},
		{"spin", test_spin},
		{"flaky", test_flaky}
	};
	for (int index = 0; index < 4; ++index)
		if (argc == 2 && !strcmp(tests[index].name, argv[1])) return tests[index].run() ? 0 : 1;
	return 2;
}
`;
const FILES = {
	'code/a.c': SOURCE,
	'code/other.c': 'int other(void) { return 3; }\n',
	'checks/a_test.c': TESTS
};

/** A lane over the planted sources; the body receives a mutant's judge. */
async function withLane(body, { files = {}, program = {}, mutated = ['code/a.c'] } = {}) {
	const planted = { ...FILES, ...files };
	const made = repository(planted);
	const root = copyTree(made.source, path.join(made.base, 'w0'));
	const flag = path.join(made.base, 'w0', 'flag');
	const programs = [
		{
			name: 'sample',
			host: 'native',
			test: 'checks/a_test.c',
			sources: ['code/a.c'],
			defines: [`FLAG="${flag}"`],
			...program
		}
	];
	try {
		const lane = await openCLane({
			tree: made.source,
			files: Object.keys(planted),
			roots: [root],
			tests: (file) => file.startsWith('checks/'),
			mutated,
			programs,
			minTimeoutMs: 2000,
			each: async (items, job) => {
				for (const item of items) await job(item, 0);
			}
		});
		try {
			const source = planted['code/a.c'];
			const mutants = listCMutants(source, 'code/a.c', made.source, () => ({
				unit: 'code/a.c',
				args: []
			}));
			const find = (line, original, replacement) => {
				const found = mutants.find(
					(m) => m.line === line && m.original === original && m.replacement === replacement
				);
				assert.ok(found, `${line}: ${original} => ${replacement}`);
				return { ...found, file: 'code/a.c' };
			};
			const judge = async (mutant) => {
				const file = path.join(root, 'code/a.c');
				fs.writeFileSync(
					file,
					source.slice(0, mutant.start) + mutant.replacement + source.slice(mutant.end)
				);
				try {
					return await lane.judge(0, lane.select(['code/a.c'], mutant), null, mutant);
				} finally {
					fs.writeFileSync(file, source);
				}
			};
			await body({ lane, find, judge, root, base: made.base });
		} finally {
			lane.dispose();
		}
	} finally {
		made.dispose();
	}
}

const names = (ids) => ids.map((id) => id.split('#').at(-1)).sort();

test("the cases reaching a line judge it; a constant is everybody's", { skip }, () =>
	withLane(({ lane, find }) => {
		const reached = (mutant) => names(lane.select(['code/a.c'], mutant));
		assert.deepEqual(reached(find(2, '>', '>=')), ['over']);
		assert.deepEqual(reached(find(7, '%', '*')), ['flaky', 'item']);
		assert.deepEqual(reached(find(9, '1', '2')), []);
		assert.deepEqual(reached(find(1, '3', '4')), ['flaky', 'item', 'over', 'spin']);
		assert.match(lane.hashOf('checks/a_test.c#sample#over'), /^[0-9a-f]{16}$/);
		assert.equal(lane.hashOf('checks/a_test.c#sample#gone'), undefined);
	})
);

test('a red case kills, a read past an end too, an endless loop runs out of time', { skip }, () =>
	withLane(async ({ find, judge }) => {
		const killed = (name) => ({
			state: 'killed',
			tests: [`checks/a_test.c#sample#${name}`],
			killer: { file: 'checks/a_test.c', test: name }
		});
		assert.deepEqual(await judge(find(2, '>', '>=')), killed('over'));
		// items[2 * 2] is outside: only the sanitizer can tell, whatever stands there.
		assert.equal((await judge(find(7, '%', '*'))).state, 'killed');
		// It stays at 3 for ever: an overflow would be ended by the sanitizer instead.
		assert.equal((await judge(find(11, '&=', '|='))).state, 'timeout');
		assert.equal((await judge(find(11, 'count > 0', '0'))).state, 'killed');
	})
);

test('a survivor met every case; a failure that does not come back is none', { skip }, () =>
	withLane(
		async ({ find, judge }) => {
			const verdict = await judge(find(5, '7', '8'));
			assert.equal(verdict.state, 'survived');
			assert.deepEqual(names(verdict.tests), ['flaky']);
		},
		{ program: { only: ['flaky'] } }
	)
);

test('what the compiler refuses is invalid', { skip }, () =>
	withLane(async ({ find, judge }) => {
		const mutant = { ...find(2, '>', '>='), replacement: '> >' };
		assert.equal((await judge(mutant)).state, 'invalid');
	})
);

test('a program of other sources is not run; without any the lane stops', { skip }, async () => {
	await assert.rejects(
		withLane(() => {}, { mutated: ['code/other.c'] }),
		/no program of the c lane compiles/
	);
});

test('a case red without any mutant stops the lane', { skip }, async () => {
	const files = { 'checks/a_test.c': TESTS.replace('over(4)', 'over(2)') };
	await assert.rejects(
		withLane(() => {}, { files }),
		/red without any mutant: .*#over/
	);
	const broken = { 'code/a.c': 'int over(int count) {' };
	await assert.rejects(
		withLane(() => {}, { files: broken }),
		/sample does not compile/
	);
});
