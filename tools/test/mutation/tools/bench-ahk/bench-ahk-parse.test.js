// tools/test/mutation/tools/bench-ahk/bench-ahk-parse.test.js

/**
 * ==============================================================================
 * MODULE: Parse-Cost Benchmark Tests
 * DESCRIPTION:
 * dev/bench-ahk-parse.cjs with a fake interpreter, clock and private
 * copy: the variants it writes, the interleaved runs, the figures it prints,
 * its command line and its failures.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import loader from '../lib/load.cjs';
import identifiers from '../../../../lib/product/identifiers.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

const { load, fakeProcess, TOOLS } = loader;
const SCRIPT = 'dev/ahk/bench-ahk-parse.cjs';
const APP = identifiers.app.ahk;
const WINDOWS = repoPaths.abs('ergoptia.windows');

const INCLUDED = {
	ai: [
		'#Include ai/a.ahk',
		'#Include  *i ai/b.ahk',
		'#Include ../_shared/ai/c.ahk',
		'#Include ..\\_shared\\ai\\d.ahk',
		'#Include _generated/prompt_builder.ahk',
		'#Include _generated/llm_profiles_data.ahk',
		'#Include core/ui/ui/tooltip/tooltip_llm.ahk',
		'#Include *i  ai/e.ahk'
	],
	uia: [
		'#Include vendor/UIA.ahk',
		'#Include *i vendor\\UIA.ahk',
		'#Include  vendor/UIA.ahk',
		'#Include *i  vendor/UIA.ahk'
	],
	ai_graph: ['#Include ai/graph.ahk', '#Include ai\\graph.ahk', '#Include  ai/graph.ahk'],
	hotstrings: ['#Include hotstrings/h.ahk', '#Include *i  hotstrings\\i.ahk'],
	metrics: ['#Include metrics/m.ahk'],
	layouts: ['#Include layouts/l.ahk'],
	settings: ['#Include settings/s.ahk'],
	updater: ['\t#Include updater/u.ahk  '],
	diagnostics: ['#Include diagnostics/d.ahk'],
	vendor: ['#Include vendor/v.ahk']
};
// Lines no group may remove.
const KEPT = [
	'; #Include ai/no.ahk',
	'; #Include vendor/UIA.ahk',
	'; #Include ai/graph.ahk',
	'; #Include hotstrings/no.ahk',
	'#Include core/hotstrings/no.ahk',
	'#Include hotstringsx.ahk',
	'x := "#Include metrics/no.ahk"',
	'#Includevendor/UIA.ahk',
	'#Include ai.ahk'
];

/**
 * Runs the whole script with fakes.
 * @param {object} t The test.
 * @param {{args?: string[], answer?: Function, ahkMissing?: boolean, env?: object, entry?: string[], durations?: number[]}} [options]
 */
function harness(t, { args = [], answer, ahkMissing = false, env, entry, durations } = {}) {
	const home = fs.mkdtempSync(path.join(os.tmpdir(), 'parse-test-'));
	t.after(() => fs.rmSync(home, { recursive: true, force: true }));
	const ahk = path.join(home, 'ahk.exe');
	if (!ahkMissing) fs.writeFileSync(ahk, '');
	const lines = entry ?? [...KEPT, ...Object.values(INCLUDED).flat()];
	const seen = { calls: [], files: {}, closed: 0, container: null, merges: [] };
	let clock = 0n;
	let call = 0;
	const proc = fakeProcess({
		argv: ['node', 'x', ...args],
		env: env ?? { ERGOPTI_AHK_EXE: ahk },
		hrtime: { bigint: () => clock }
	});
	const stubs = {
		'../../test/lib/ahk-startup-fixture.cjs': {
			STARTUP_SCRATCH_REMOVAL: { recursive: true, force: true },
			createStartupCodeFixture: (container, source) => {
				seen.container = container;
				seen.source = source;
				const windows = path.join(container, 'windows');
				fs.mkdirSync(windows, { recursive: true });
				fs.writeFileSync(path.join(windows, APP), lines.join('\n'));
				seen.windows = windows;
				return { windows, close: () => seen.closed++ };
			}
		},
		'../../lib/drivers/ahk-include-merge.cjs': {
			mergeIncludes: (file, options) => {
				seen.merges.push([file, options]);
				return { text: 'é'.repeat(options.strip ? 512 : 1280), files: options.strip ? 2 : 9 };
			}
		},
		child_process: {
			spawnSync: (command, argv, options) => {
				seen.calls.push({ command, argv, options });
				const script = argv[2];
				seen.files[path.basename(script)] = fs.readFileSync(script, 'utf8');
				const wall = durations ? durations[call++] : 1;
				clock += BigInt(Math.round(wall * 1e6));
				return answer?.(script) ?? { status: 0, stdout: '', stderr: '' };
			}
		}
	};
	const logs = [];
	return {
		seen,
		ahk,
		proc,
		logs,
		run() {
			const loaded = load(SCRIPT, {
				stubs,
				process: proc,
				globals: { console: { log: (line) => logs.push(line) } }
			});
			return loaded;
		}
	};
}

test('each group removes exactly its top-level includes', (t) => {
	const run = harness(t, { args: ['--rounds=1'] });
	run.run();
	const all = [...KEPT, ...Object.values(INCLUDED).flat()];
	const groups = { ...INCLUDED };
	// The folder groups also take the lines another group names.
	// The entry writes one AI include with a backslash: the AI group takes it too.
	groups.ai = INCLUDED.ai.concat(INCLUDED.ai_graph);
	groups.vendor = INCLUDED.vendor.concat(INCLUDED.uia);
	for (const [group, removed] of Object.entries(groups)) {
		assert.equal(
			run.seen.files[`_bench_parse_without_${group}.ahk`],
			all.filter((line) => !removed.includes(line)).join('\n'),
			group
		);
		assert.ok(
			run.logs.some((line) =>
				line.startsWith(`without ${group} (${removed.length} top-level include(s) removed): `)
			),
			group
		);
	}
	assert.equal(run.seen.files['_bench_parse_baseline.ahk'], '\uFEFFx := 1\n');
	assert.equal(run.seen.source, WINDOWS);
	assert.equal(run.seen.calls.length, 1 + 1 + Object.keys(INCLUDED).length + 2);
});

test('the runs are interleaved and the figures summarised per round', (t) => {
	// Per round: baseline, full, without metrics, one file, code only.
	const durations = [1, 100, 80, 90, 70, 2, 200, 150, 195, 120, 3, 140, 141, 100, 99];
	const run = harness(t, { args: ['--rounds=3', '--groups=metrics'], durations });
	run.run();
	const names = run.seen.calls.map((call) => path.basename(call.argv[2]));
	const round = [
		'_bench_parse_baseline.ahk',
		APP,
		'_bench_parse_without_metrics.ahk',
		'_bench_parse_merged_all.ahk',
		'_bench_parse_merged_code.ahk'
	];
	assert.deepEqual(names, [...round, ...round, ...round]);
	const [first] = run.seen.calls;
	assert.equal(first.command, run.ahk);
	assert.deepEqual(first.argv.slice(0, 2), ['/ErrorStdOut=UTF-8', '/validate']);
	assert.deepEqual(first.options, {
		cwd: run.seen.windows,
		encoding: 'utf8',
		timeout: 120000,
		windowsHide: true
	});
	assert.deepEqual(run.logs, [
		'one file: 9 files, 3 KB.',
		'one file, code only: 2 files, 1 KB.',
		'AutoHotkey /validate, 3 interleaved round(s), wall ms.',
		'trivial script: min 1 med 2 max 3',
		'full: min 100 med 140 max 200',
		'without metrics (1 top-level include(s) removed): min 80 med 141 max 150; saved per round min -1 med 20 max 50',
		'one file: min 90 med 100 max 195; saved per round min 5 med 10 max 40',
		'one file, code only: min 70 med 99 max 120; saved per round min 30 med 41 max 80'
	]);
	assert.deepEqual(run.seen.merges, [
		[path.join(run.seen.windows, APP), { strip: false }],
		[path.join(run.seen.windows, APP), { strip: true }]
	]);
	assert.equal(run.seen.files['_bench_parse_merged_all.ahk'], 'é'.repeat(1280));
	assert.equal(run.seen.closed, 1);
	assert.equal(fs.existsSync(run.seen.container), false);
	assert.ok(path.basename(run.seen.container).startsWith('ergopti-parse-bench-'));
	assert.equal(path.dirname(run.seen.container), os.tmpdir());
});

test('eight rounds by default, and samples are rounded', (t) => {
	const run = harness(t, {
		args: ['--groups=updater,metrics'],
		durations: new Array(48).fill(2.6)
	});
	run.run();
	assert.equal(run.seen.calls.length, 8 * 6);
	assert.ok(run.logs.includes('full: min 3 med 3 max 3'));
});

test('the command line is checked before anything runs', (t) => {
	for (const [args, message] of [
		[['--x'], 'Unknown argument: --x (use --rounds=N --groups=ai,updater).'],
		[['rounds=2'], 'Unknown argument: rounds=2 (use --rounds=N --groups=ai,updater).'],
		[['--rounds='], 'Unknown argument: --rounds= (use --rounds=N --groups=ai,updater).'],
		[['x--rounds=2'], 'Unknown argument: x--rounds=2 (use --rounds=N --groups=ai,updater).'],
		[['--rounds=2\nx'], 'Unknown argument: --rounds=2\nx (use --rounds=N --groups=ai,updater).'],
		[['--rounds=0'], '--rounds must be a positive integer.'],
		[['--rounds=1.5'], '--rounds must be a positive integer.'],
		[
			['--groups=ai,nope'],
			'Unknown group nope; known: ai, uia, ai_graph, hotstrings, metrics, layouts, settings, updater, diagnostics, vendor.'
		]
	]) {
		const run = harness(t, { args });
		assert.throws(() => run.run(), { message });
		assert.equal(run.seen.container, null);
	}
});

test('a group that matches nothing stops the run and cleans up', (t) => {
	const run = harness(t, { args: ['--groups=metrics'], entry: ['#Include other.ahk'] });
	assert.throws(() => run.run(), {
		message: `Group metrics matches no top-level #Include of ${APP}.`
	});
	assert.equal(run.seen.closed, 1);
	assert.equal(fs.existsSync(run.seen.container), false);
});

test('a script that does not load, or a spawn error, fails the run', (t) => {
	const failed = harness(t, {
		args: ['--rounds=1'],
		answer: () => ({ status: 2, stdout: '  out ', stderr: `err ${'z'.repeat(500)}` })
	});
	assert.throws(() => failed.run(), {
		message: `_bench_parse_baseline.ahk did not load (exit 2): ${`out err ${'z'.repeat(500)}`.slice(0, 400)}`
	});
	const broken = harness(t, {
		args: ['--rounds=1'],
		answer: () => ({ error: new Error('EPERM'), status: 0 })
	});
	assert.throws(() => broken.run(), { message: 'EPERM' });
});

test('a missing interpreter is refused, the default one being looked for', (t) => {
	const run = harness(t, { ahkMissing: true });
	assert.throws(() => run.run(), { message: 'AutoHotkey v2 is missing; set ERGOPTI_AHK_EXE.' });
	assert.equal(run.seen.container, null);
	const asked = [];
	const stubs = {
		fs: { ...fs, readFileSync: fs.readFileSync, existsSync: (file) => (asked.push(file), false) }
	};
	assert.throws(
		() => load(SCRIPT, { stubs, process: fakeProcess({ argv: ['n', 'x'], env: {} }) }),
		/is missing/
	);
	assert.deepEqual(asked, ['C:/Program Files/AutoHotkey/v2/AutoHotkey64.exe']);
});

test('a private copy that cannot be made is reported, its folder removed', (t) => {
	const run = harness(t);
	let container;
	const stubs = {
		'../../test/lib/ahk-startup-fixture.cjs': {
			STARTUP_SCRATCH_REMOVAL: { recursive: true, force: true },
			createStartupCodeFixture: (folder) => {
				container = folder;
				throw new Error('no copy');
			}
		}
	};
	assert.throws(() => load(SCRIPT, { stubs, process: run.proc }), { message: 'no copy' });
	assert.equal(fs.existsSync(container), false);
});
