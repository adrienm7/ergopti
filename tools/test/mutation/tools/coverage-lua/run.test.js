// tools/test/mutation/tools/coverage-lua/run.test.js

/**
 * ==============================================================================
 * MODULE: Lua Coverage Command Tests
 * DESCRIPTION:
 * Runs the whole of coverage/lua/run.cjs on an invented measure: what it accepts, what
 * it prints, what it writes and when it refuses.
 *
 * ROOT CAUSE ENCODED:
 * No check had ever run the command, though its answer decides whether the shipped
 * Lua code lost tests. A refusal it forgets would let that loss pass.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';

import { REPO, fakeFs, fakeProcess, load, tool } from '../lib/load-source.js';

const require = createRequire(import.meta.url);
const folder = path.join(REPO, tool('coverage', 'lua'));
const { total } = require(path.join(folder, 'combine.cjs'));
const ledgerTool = require(path.join(folder, 'ledger.cjs'));
const reasonsTool = require(path.join(folder, 'reasons.cjs'));

const FILE = 'invented/a.lua';
const TEXT = 'local a = 1\nerror("x")\n\nreturn a\n';
const JUDGED = {
	[FILE]: { lines: 4, functions: 2, unrunLines: [1, 2, 4], unrunFunctions: [1] },
	'invented/empty.lua': { lines: 0, functions: 0, unrunLines: [], unrunFunctions: [] }
};
const ADMITTED = { [FILE]: { lines: 3, functions: 1 } };
const EXPLAINED = {
	[FILE]: [{ source: 'local a = 1', kind: 'machine', reason: 'r' }]
};

/** Runs the command and returns all that it did. */
async function command(argv, world = {}) {
	const { red = [], logs = [], ledger = ADMITTED, reasons = {}, judged = JUDGED } = world;
	const files = fakeFs({ [path.join(REPO, FILE)]: TEXT, '/list': 'one.lua\n\ntwo.lua\n' });
	const seen = { asked: [], ledger: [] };
	const over = Promise.withResolvers();
	const process_ = fakeProcess({ argv: ['node', 'run.cjs', ...argv] });
	Object.defineProperty(process_, 'exitCode', { set: over.resolve });
	const loaded = load(tool('coverage', 'lua', 'run.cjs'), {
		main: true,
		process: process_,
		fakes: {
			fs: files,
			'./record.cjs': {
				record: async (options) => {
					seen.asked.push(options);
					if (world.fails) throw new Error(world.fails);
					return { ran: 'what ran', red, logs };
				}
			},
			'./combine.cjs': {
				total,
				combine(ran) {
					assert.equal(ran, 'what ran');
					return judged;
				}
			},
			'./ledger.cjs': { ...ledgerTool, readLedger: () => ledger },
			'./reasons.cjs': { ...reasonsTool, readReasons: () => reasons },
			'./file-names.cjs': { writeByFile: (...written) => seen.ledger.push(written) }
		}
	});
	const status = await over.promise;
	return {
		...seen,
		status,
		out: loaded.console.out,
		err: loaded.console.err,
		written: Object.fromEntries(files.log.map(([, name, text]) => [name, text]))
	};
}

test('measures both drivers whole and says the figure', async () => {
	const { status, asked, out, written, ledger } = await command([]);
	assert.equal(status, 0);
	assert.deepEqual(asked, [{ driver: undefined, files: undefined, jobs: undefined }]);
	assert.deepEqual(out, [
		'all: 25.00 % of 4 lines (3 unrun), 50.00 % of 2 functions (1 unrun), 2 files'
	]);
	assert.deepEqual([written, ledger], [{}, []]);
});

test('measures only the listed tests of a driver, and shows the asked files', async () => {
	const { asked, out } = await command([
		'--driver=linux',
		'--tests=/list',
		'--jobs=3',
		'--file=invented/'
	]);
	assert.deepEqual(asked, [{ driver: 'linux', files: ['one.lua', 'two.lua'], jobs: 3 }]);
	assert.deepEqual(out.slice(0, 6), [
		`${FILE}: 25.00 % of 4 lines (3 unrun), 50.00 % of 2 functions (1 unrun), 1 files`,
		'  lines: 1-2, 4',
		'  functions: 1',
		'invented/empty.lua: 100.00 % of 0 lines (0 unrun), 100.00 % of 0 functions (0 unrun), 1 files',
		'  lines: ',
		'  functions: '
	]);
});

test('writes the measure and what the red tests said', async () => {
	const { written, out, status } = await command(['--report=/report', '--log=/log'], {
		red: ['linux t.lua'],
		logs: ['said', 'more']
	});
	assert.deepEqual(JSON.parse(written['/report']), JUDGED);
	assert.equal(written['/log'], 'said\nmore');
	assert.equal(out.at(-1), 'RED linux t.lua');
	assert.equal(status, 0);
	assert.deepEqual((await command(['--log=/log'])).written, {});
});

test('--check accepts what the ledger admits and says why the rest is left', async () => {
	const { status, out } = await command(['--check'], { reasons: EXPLAINED });
	assert.equal(status, 0);
	assert.equal(
		out.at(-1),
		'1 unrun block(s): 0 kept though no input reaches them, 1 only a real machine runs, ' +
			'0 a test runs from a copy, 0 without a reason.'
	);
});

test('--check refuses one more unrun line and names it', async () => {
	const { status, out } = await command(['--check'], {
		ledger: { [FILE]: { lines: 2, functions: 5 } }
	});
	assert.equal(status, 1);
	assert.ok(out.includes(`WORSE ${FILE}: 3 lines no test runs, 2 admitted: 1-2, 4`));
	assert.ok(out.some((line) => line.startsWith('1 count(s) went down: ')));
});

test('--check refuses a reason that names no unrun code', async () => {
	const stale = { [FILE]: [{ source: 'gone()', kind: 'copied', reason: 'r' }] };
	const { status, out } = await command(['--check'], { reasons: stale });
	assert.equal(status, 1);
	assert.equal(out.at(-1), `STALE ${FILE}: "gone()" starts no block that no test runs.`);
});

test('--check refuses a measure in which a test was red', async () => {
	assert.equal((await command(['--check'], { red: ['macos t.lua'] })).status, 1);
	assert.equal((await command(['--check'])).status, 0);
});

test('--shrink writes the lower counts alone', async () => {
	const { ledger, status } = await command(['--shrink'], {
		ledger: { [FILE]: { lines: 9, functions: 0 } }
	});
	assert.equal(status, 0);
	assert.deepEqual(ledger, [[ledgerTool.LEDGER, { [FILE]: { lines: 3, functions: 0 } }]]);
});

for (const [argv, reason] of [
	[['--unknown=1'], /Invalid argument: --unknown=1/],
	[['--driver'], /Invalid argument: --driver/],
	[['--driver=windows'], /--driver is one of macos, linux/],
	[['--tests=/list'], /--tests needs its --driver/],
	[['--check', '--driver=linux'], /both drivers and every test/],
	[['--shrink', '--driver=macos'], /both drivers and every test/]
])
	test(`refuses ${argv.join(' ')} before it measures`, async () => {
		const { status, asked, err } = await command(argv);
		assert.deepEqual([status, asked], [1, []]);
		assert.match(err.join('\n'), reason);
	});

test('a measure that cannot be made is a failure', async () => {
	const { status, err } = await command([], { fails: 'no compiler' });
	assert.equal(status, 1);
	assert.match(err.join('\n'), /no compiler/);
});

test('measures nothing when another script requires it', () => {
	const record = () => assert.fail('no test was asked for');
	const { console: console_ } = load(tool('coverage', 'lua', 'run.cjs'), {
		fakes: { fs: fakeFs(), './record.cjs': { record } }
	});
	assert.deepEqual(console_.lines, []);
});
