// tools/test/mutation/tools/test_runners/lua_coverage_parts.test.js

/**
 * ==============================================================================
 * MODULE: The Parts Of The Lua Coverage
 * DESCRIPTION:
 * Which files are measured and from which copies, which lines of a compiler's
 * listing control reaches, and how what two interpreters ran becomes one verdict.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { REPO, load, tool } from '../lib/load-source.js';

const require = createRequire(import.meta.url);
const { judge } = require('../../../../coverage/lua/combine.cjs');
const ledger = require('../../../../coverage/lua/ledger.cjs');
const reasons = require('../../../../coverage/lua/reasons.cjs');
const lua = (name) => tool('coverage', 'lua', name);
const MACOS = repoPaths.rel('ergoptia.macos');
const LINUX = repoPaths.rel('ergoptia.linux');
const SHARED = repoPaths.rel('ergoptia.shared');

/** The sources module over a repository and compilers the test plays. */
function sources({ tracked = {}, mounts = [], compiles = () => ({}) } = {}) {
	const calls = [];
	const { exports } = load(lua('sources.cjs'), {
		fakes: {
			fs,
			child_process: {
				spawnSync(...call) {
					calls.push(call);
					return { status: 0, stdout: '', stderr: '', ...compiles(...call) };
				}
			},
			'../../build/build-module-mounts.cjs': { mountFiles: () => mounts },
			'../../lib/drivers/driver-files.cjs': { trackedUnder: ([prefix]) => tracked[prefix] ?? [] }
		}
	});
	return { ...exports, calls };
}

test('each shipped file is measured once, from every place a driver runs it', () => {
	const tracked = {
		[`${MACOS}/`]: ['main.lua', 'mount/a.lua', 'tests/x.lua', 'deep/vendor/x.lua', 'a.py'].map(
			(name) => `${MACOS}/${name}`
		),
		[`${LINUX}/`]: [`${LINUX}/mount/a.lua`, `${LINUX}/own.lua`],
		[`${SHARED}/`]: [`${SHARED}/both.lua`]
	};
	const mounts = [MACOS, LINUX].map((tree) => ({
		mount: `${tree}/mount/a.lua`,
		source: 'a-package/a.lua'
	}));
	mounts.push({ mount: `${LINUX}/own.lua`, source: 'only/own.lua' });
	const both = ['macos', 'linux'];
	const entry = (file, ...copies) => ({
		file,
		copies: copies.map(([copy, drivers]) => ({ path: copy, drivers }))
	});
	assert.deepEqual(
		sources({ tracked, mounts }).measuredSources(),
		[
			entry(
				'a-package/a.lua',
				[`${MACOS}/mount/a.lua`, ['macos']],
				[`${LINUX}/mount/a.lua`, ['linux']],
				['a-package/a.lua', both]
			),
			entry(`${MACOS}/main.lua`, [`${MACOS}/main.lua`, ['macos']]),
			entry(`${SHARED}/both.lua`, [`${SHARED}/both.lua`, both]),
			entry('only/own.lua', [`${LINUX}/own.lua`, ['linux']], ['only/own.lua', ['linux']])
		].sort((a, b) => (a.file < b.file ? -1 : 1))
	);
});

/** The lines of one function luac lists: rows of [line, instruction, comment]. */
const reached = (...rows) => {
	const listed = rows.map(
		([line, name, comment], at) =>
			`\t${at + 1}\t[${line}]\t${name}\t0 1${comment ? `\t; ${comment}` : ''}`
	);
	const text = `\nmain <a.lua:0,0> (${rows.length} instructions)\n${listed.join('\n')}\n`;
	const [only] = sources({ compiles: () => ({ stdout: text }) })
		.codeOf('macos', ['a.lua'])
		.get('a.lua');
	return [...only.lines].sort((a, b) => a - b);
};

test('a line is asked for only when control reaches it', () => {
	assert.deepEqual(reached([1, 'VARARGPREP'], [2, 'MOVE'], [3, 'RETURN'], [4, 'RETURN']), [2, 3]);
	for (const end of ['RETURN', 'RETURN0', 'RETURN1', 'TAILCALL'])
		assert.deepEqual(reached([1, end], [2, 'MOVE'], [3, 'RETURN']), [1], end);
	assert.deepEqual(reached([1, 'MOVE'], [2, 'MOVE']), [1, 2], 'a listing may end without a return');
	for (const jump of ['JMP', 'TFORPREP'])
		assert.deepEqual(reached([1, jump, 'to 3'], [2, 'MOVE'], [3, 'RETURN']), [1, 3], jump);
	assert.deepEqual(reached([1, 'LFALSESKIP'], [2, 'LOADTRUE'], [3, 'RETURN']), [1, 3]);
	assert.deepEqual(reached([1, 'LOADTRUE'], [2, 'MOVE'], [3, 'RETURN']), [1, 2, 3]);
	assert.deepEqual(
		reached([1, 'EQ'], [2, 'JMP', 'to 5'], [3, 'MOVE'], [4, 'RETURN'], [5, 'RETURN'], [6, 'MOVE']),
		[1, 3, 4, 5],
		'the jump of a comparison has no line of its own'
	);
	assert.deepEqual(
		reached([1, 'FORPREP', 'exit to 4'], [2, 'RETURN'], [3, 'MOVE'], [4, 'RETURN']),
		[1, 2, 4]
	);
	assert.deepEqual(reached([1, 'MOVE'], [2, 'JMP', 'to 1'], [3, 'MOVE']), [1, 2], 'a loop ends');
});

test('macOS is read from luac, each function with its lines', () => {
	const text = [
		'',
		'main <a.lua:0,0> (1 instruction)',
		'\t1\t[3]\tRETURN\t0 1',
		'',
		'function <a.lua:4,9> (1 instruction)',
		'\t1\t[5]\tRETURN\t0 1',
		'',
		'main <b.lua:0,0> (1 instruction)',
		'\t1\t[7]\tRETURN\t0 1'
	].join('\n');
	const world = sources({ compiles: () => ({ stdout: text }) });
	assert.deepEqual(
		[...world.codeOf('macos', ['a.lua', 'b.lua'])],
		[
			[
				'a.lua',
				[
					{ first: 0, last: 0, lines: new Set([3]) },
					{ first: 4, last: 9, lines: new Set([5]) }
				]
			],
			['b.lua', [{ first: 0, last: 0, lines: new Set([7]) }]]
		]
	);
	const options = { cwd: REPO, encoding: 'utf8', maxBuffer: 1073741824 };
	assert.deepEqual(world.calls, [['luac', ['-l', '-p', '--', 'a.lua', 'b.lua'], options]]);
});

test('Linux is read from LuaJIT, through a list that does not stay', () => {
	let folder;
	const world = sources({
		compiles(_, [script, list]) {
			folder = path.dirname(list);
			assert.equal(script, path.join(REPO, lua('luajit_code.lua')));
			assert.ok(fs.existsSync(script));
			assert.equal(fs.readFileSync(list, 'utf8'), 'a.lua\nb.lua\n');
			return { stdout: 'F a.lua\n0\t9\t1,2\n3\t4\t3\nF b.lua\n0\t1\t1\n' };
		}
	});
	assert.deepEqual(
		[...world.codeOf('linux', ['a.lua', 'b.lua'])],
		[
			[
				'a.lua',
				[
					{ first: 0, last: 9, lines: new Set([1, 2]) },
					{ first: 3, last: 4, lines: new Set([3]) }
				]
			],
			['b.lua', [{ first: 0, last: 1, lines: new Set([1]) }]]
		]
	);
	assert.equal(world.calls[0][0], 'luajit');
	assert.equal(path.dirname(folder), os.tmpdir());
	assert.match(path.basename(folder), /^ergopti-lua-code-/);
	assert.ok(!fs.existsSync(folder));
});

test('no file asks nothing of a compiler, and one that fails is no empty file', () => {
	const none = sources();
	for (const driver of none.DRIVERS) assert.deepEqual(none.codeOf(driver, []), new Map());
	assert.deepEqual(none.calls, []);
	const failing = (answer) => () => sources({ compiles: () => answer }).codeOf('macos', ['a.lua']);
	assert.throws(failing({ status: 1, stderr: 'bad syntax' }), {
		message: 'luac failed: bad syntax'
	});
	assert.throws(failing({ status: null, error: new Error('ENOENT') }), {
		message: 'luac could not start: ENOENT'
	});
});

test('each file is judged on what the drivers that run it hold and ran', () => {
	const asked = [];
	const { combine } = load(lua('combine.cjs'), {
		fakes: {
			fs: {
				readFileSync: (file, encoding) => (
					asked.push([path.relative(REPO, file), encoding]),
					'a\nb\nc\nd\n'
				)
			},
			'./sources.cjs': {
				DRIVERS: ['macos', 'linux'],
				codeOf(driver, files) {
					asked.push([driver, files]);
					const lines = new Set(driver === 'macos' ? [1, 2, 3] : [1, 2, 4]);
					return new Map(files.map((file) => [file, [{ first: 0, lines }]]));
				},
				measuredSources: () => []
			}
		}
	}).exports;
	const ran = (...lines) => ({ lines: new Set(lines), functions: new Set([0]) });
	const both = ['macos', 'linux'];
	const judged = combine(
		{ macos: new Map([['m/a.lua', ran(1)]]), linux: new Map([['l/a.lua', ran(2)]]) },
		[
			{
				file: 'a.lua',
				copies: [
					{ path: 'm/a.lua', drivers: ['macos'] },
					{ path: 'l/a.lua', drivers: ['linux'] },
					{ path: 'a.lua', drivers: both }
				]
			},
			{ file: 'm/none.lua', copies: [{ path: 'm/none.lua', drivers: ['macos'] }] }
		]
	);
	assert.deepEqual(judged, {
		'a.lua': { lines: 2, functions: 1, unrunLines: [], unrunFunctions: [] },
		'm/none.lua': { lines: 3, functions: 1, unrunLines: [1, 2, 3], unrunFunctions: [0] }
	});
	assert.deepEqual(asked, [
		['macos', ['m/a.lua', 'a.lua', 'm/none.lua']],
		['linux', ['l/a.lua', 'a.lua']],
		['a.lua', 'utf8'],
		['m/none.lua', 'utf8']
	]);
	assert.deepEqual(combine({}), {});
});

const view = (firsts, lines, ran, loaded = true) => ({
	functions: firsts.map((first) => ({ first, lines: new Set(lines) })),
	ran: { lines: new Set(ran), functions: new Set() },
	loaded
});

test('a driver that never loaded a file says nothing of its lines', () => {
	const text = 'a\n'.repeat(12);
	const one = judge([view([0], [1, 2], [1]), view([0], [1], [], false)], text);
	assert.deepEqual([one.lines, one.unrunLines], [2, [2]]);
	const order = judge([view([10, 9, 2], [10, 9, 2], [])], text);
	assert.deepEqual(
		[order.unrunLines, order.unrunFunctions],
		[
			[2, 9, 10],
			[2, 9, 10]
		]
	);
});

test('the kept counts and reasons are those beside the tools', () => {
	const kept = ledger.readLedger();
	const folder = path.join(REPO, tool('coverage', 'lua'));
	assert.equal(ledger.LEDGER, path.join(folder, 'ledger.json'));
	assert.deepEqual(kept, ledger.readLedger(path.join(folder, 'ledger.json')));
	assert.ok(Object.values(kept).every(({ lines, functions }) => lines + functions > 0));
	const known = reasons.readReasons();
	assert.deepEqual(known, reasons.readReasons(path.join(folder, 'reasons.json')));
	assert.doesNotThrow(() => reasons.explain({}, known, () => ''));
	const kinds = ['unreachable', 'machine', 'copied'];
	const of = (kind) => ({ 'a.lua': [{ source: 'x', kind, reason: 'r' }] });
	for (const kind of kinds) assert.equal(reasons.explain({}, of(kind), () => '').stale.length, 1);
	assert.throws(() => reasons.explain({}, of(''), () => ''), {
		message: 'a.lua: "x" has no known kind'
	});
});

test('a file with one count left stays in the ledger', () => {
	const judged = {
		a: { unrunLines: [1], unrunFunctions: [2] },
		b: { unrunLines: [], unrunFunctions: [2] }
	};
	const admitted = { a: { lines: 1, functions: 1 }, b: { lines: 4, functions: 3 } };
	assert.deepEqual(ledger.shrink(judged, admitted), {
		a: { lines: 1, functions: 1 },
		b: { lines: 0, functions: 1 }
	});
});

test('the blocks no test runs follow the lines of the file', () => {
	const blocks = (unrunLines, unrunFunctions, text) =>
		reasons.blocksOf({ unrunLines, unrunFunctions }, text);
	assert.deepEqual(blocks([1, 3], [], 'x)y\nb()\nc()'), [[1], [3]]);
	assert.deepEqual(blocks([1, 5], [], 'a()\n\n-- why\nend\nc()'), [[1, 5]]);
	const commented = 'a()\n--[[ x ]] b()\nc()';
	assert.deepEqual(blocks([1, 2, 3], [], commented), [[1, 2, 3]], 'code after a comment');
	assert.deepEqual(blocks([10, 9], [2, 0], 'a()\n'.repeat(10)), [[2], [9, 10]]);
	const read = (file) => (assert.equal(file, 'a.lua'), 'a()\n');
	const none = { unrunLines: [], unrunFunctions: [] };
	const judged = { 'a.lua': { ...none, unrunLines: [1] }, 'whole.lua': none };
	assert.deepEqual(reasons.explain(judged, {}, read).open, [{ file: 'a.lua', block: [1] }]);
});

test('the command and its parts do nothing when they are only read', async () => {
	const read = load(lua('run.cjs'), { fakes: { fs: {}, './record.cjs': {} } });
	await new Promise((resolve) => setImmediate(resolve));
	assert.equal(read.process.exitCode, undefined);
	assert.deepEqual(read.console.lines, []);
});
