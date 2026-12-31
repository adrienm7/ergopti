// tools/test/mutation/tools/test_runners/lua_shard_command.test.js

/**
 * ==============================================================================
 * MODULE: The Command Of The Lua Shard Runner
 * DESCRIPTION:
 * What run-lua-shards.cjs runs, reports and answers.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { fakeConsole, fakeProcess, load, tool } from '../lib/load-source.js';
import { temporary } from './lib/wine_suite.js';

const COMMAND = tool('test', 'run-lua-shards.cjs');
const TIMING = '# lua_timing ';
const shard = (files, more = {}) => ({
	...{ files, red: [], names: {}, status: 0, signal: null, output: '', seconds: 1.26 },
	...more
});

/** Runs the command over shards that ended as told. */
async function command(args, { shards, skipped, tracked = [], main = true } = {}) {
	const asked = [];
	const process_ = fakeProcess({ argv: ['node', COMMAND, ...args] });
	const console_ = fakeConsole();
	const errors = [];
	let isolated = 0;
	console_.error = (value) => errors.push(value);
	const answer = async (options) => {
		asked.push(options);
		if (skipped) return { skipped };
		for (const one of shards) options.onShard(one);
		return { shards };
	};
	load(COMMAND, {
		main,
		process: process_,
		console: console_,
		fakes: {
			fs,
			'./lib/isolated-git-env.cjs': { isolateProcessGitEnv: () => (isolated += 1) },
			'../lib/drivers/driver-files.cjs': {
				trackedUnder: (prefixes) => {
					asked.push(prefixes);
					return tracked;
				}
			},
			'./lib/job-slots.cjs': { hostJobs: () => 6 },
			'./lib/lua-shards.cjs': { TIMING_PREFIX: TIMING, runLuaShards: answer }
		}
	});
	await new Promise((resolve) => setImmediate(() => setImmediate(resolve)));
	assert.equal(isolated, 1, 'the Git of a hook does not reach the fixtures');
	return { asked, code: process_.exitCode, out: console_.out, errors };
}

/** A list file, and the arguments that name it. */
function listed(t, text) {
	const folder = temporary(t);
	fs.writeFileSync(path.join(folder, 'list'), text);
	return {
		report: path.join(folder, 'report.json'),
		files: `--files=${path.join(folder, 'list')}`
	};
}

test('the listed files run on their driver and a green run ends with 0', async (t) => {
	const { files, report } = listed(t, ' tests/a.lua \r\ntests/b.lua\n\n');
	const row = `${TIMING}{"kind":"module","name":"a"}`;
	const { asked, code, out } = await command(['--driver=macos', files, `--report=${report}`], {
		shards: [
			shard(['tests/a.lua'], { output: `x\n${row}\n${TIMING}{"kind":"case"}\n` }),
			shard(['tests/b.lua'])
		]
	});
	assert.equal(code, 0);
	const [{ onShard, ...options }] = asked;
	assert.deepEqual(options, {
		driver: 'macos',
		driverRoot: `${repoPaths.abs('ergoptia.macos')}/`,
		files: ['tests/a.lua', 'tests/b.lua'],
		jobs: 6
	});
	assert.deepEqual(out.slice(0, 4), [
		'[macos] 1/2 files: a shard of 1 took 1.3 s',
		row,
		'[macos] 2/2 files: a shard of 1 took 1.3 s',
		''
	]);
	assert.match(out[4], /^\[macos\] 2 file\(s\) in 2 shard\(s\), 0 red, \d\.\d s$/);
	assert.equal(out.length, 5);
	assert.deepEqual(JSON.parse(fs.readFileSync(report, 'utf8')), {
		shards: [
			{ files: ['tests/a.lua'], red: [], names: {} },
			{ files: ['tests/b.lua'], red: [], names: {} }
		]
	});
});

test('a red shard ends with 1, is reported and shows what it said', async (t) => {
	const { files, report } = listed(t, 'a.lua\nb.lua\n');
	const red = shard(['a.lua', 'b.lua'], {
		...{ red: ['b.lua'], names: { 'b.lua': ['case'] }, status: null, signal: 'SIGSEGV' },
		output: `before\n${TIMING}{"kind":"case"}\nafter`
	});
	const { code, out } = await command(['--driver=linux', files, `--report=${report}`, '--jobs=2'], {
		shards: [red]
	});
	assert.equal(code, 1);
	assert.deepEqual(out.slice(0, 3), [
		'[linux] 2/2 files: a shard of 2 took 1.3 s, RED: b.lua',
		'  status=none signal=SIGSEGV',
		'before\nafter'
	]);
	assert.equal(out.at(-1), '  RED b.lua');
	assert.deepEqual(JSON.parse(fs.readFileSync(report, 'utf8')).shards[0].red, ['b.lua']);
});

test('a shard that failed without a red file still shows its output', async (t) => {
	const { out } = await command(['--driver=linux', listed(t, 'a.lua').files], {
		shards: [shard(['a.lua'], { status: 3, output: 'why' })]
	});
	assert.deepEqual(out.slice(1, 3), ['  status=3 signal=none', 'why']);
});

test('a red file is told even when its process ended well', async (t) => {
	const { out } = await command(['--driver=linux', listed(t, 'a.lua').files], {
		shards: [shard(['a.lua'], { red: ['a.lua'], output: 'why' })]
	});
	assert.deepEqual(out.slice(1, 3), ['  status=0 signal=none', 'why']);
});

test('a green run needs no report, and tells its seconds', async (t) => {
	let now = 0;
	t.mock.method(Date, 'now', () => (now += 3e6));
	const { code, out } = await command(['--driver=linux', listed(t, 'a.lua').files], {
		shards: [shard(['a.lua'])]
	});
	assert.equal(code, 0);
	assert.equal(out.at(-1), '[linux] 1 file(s) in 1 shard(s), 0 red, 3000.0 s');
});

test('a module that is only read runs nothing', async () => {
	const { code, asked, errors } = await command([], { main: false });
	assert.deepEqual([code, asked, errors], [undefined, [], []]);
});

test('a file no shard ran keeps the run from being green', async (t) => {
	const { code } = await command(['--driver=linux', listed(t, 'a.lua\nb.lua').files], {
		shards: [shard(['a.lua'])]
	});
	assert.equal(code, 1);
});

test('a host that cannot run the suite says so and is not green', async (t) => {
	const { files, report } = listed(t, 'a.lua');
	const { code, errors } = await command(['--driver=macos', files, `--report=${report}`], {
		skipped: 'no WSL'
	});
	assert.deepEqual([code, errors], [1, ['[macos] skipped: no WSL']]);
	assert.deepEqual(JSON.parse(fs.readFileSync(report, 'utf8')), { skipped: 'no WSL' });
});

test('--all runs every tracked test of the driver, sorted', async () => {
	const prefix = `${repoPaths.rel('ergoptia.linux')}/`;
	const tracked = [
		'tests/unit/test_b.lua',
		'tests/unit/test_a.lua',
		'tests/support/helper.lua',
		'main.lua'
	];
	const { asked } = await command(['--driver=linux', '--all'], {
		tracked: tracked.map((file) => prefix + file),
		shards: []
	});
	assert.deepEqual(asked[0], [prefix]);
	assert.deepEqual(asked[1].files, ['tests/unit/test_a.lua', 'tests/unit/test_b.lua']);
});

test('the command line is refused unless it is whole', async () => {
	for (const [args, said] of [
		[[], /^Usage: run-lua-shards/],
		[['--driver=linux'], /^Usage/],
		[['--all'], /^Usage/],
		[['--driver=linux', '--all', '--files=x'], /^Usage/],
		[['--driver=windows', '--all'], /^Invalid argument: --driver=windows$/],
		[['--driver=linux', '--files='], /^Invalid argument: --files=$/],
		[['--driver=linux', '--all', '--report='], /^Invalid argument/],
		[['--driver=linux', '--all', '--jobs=0'], /^Invalid argument/],
		[['--driver=linux', '--all', '--jobs=1x'], /^Invalid argument/],
		[['--driver=linux', '--all', '--jobs=x1'], /^Invalid argument/]
	]) {
		const { code, errors, asked } = await command(args, { shards: [] });
		assert.deepEqual([code, asked], [1, []], args.join(' '));
		assert.match(errors[0].message, said);
	}
	const { asked } = await command(['--driver=linux', '--all', '--jobs=12'], { shards: [] });
	assert.equal(asked[1].jobs, 12);
});
