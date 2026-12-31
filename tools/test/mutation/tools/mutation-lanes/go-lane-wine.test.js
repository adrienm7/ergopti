// tools/test/mutation/tools/mutation-lanes/go-lane-wine.test.js

/**
 * ==============================================================================
 * MODULE: The Windows Files Of The Go Lane
 * DESCRIPTION:
 * What only Windows builds is judged where Wine is: compiled for Windows, run in a
 * Wine folder of the lane's own, and never met by the tests of this system. Without
 * Wine, those mutants stay « not judged on this system ».
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import children from 'node:child_process';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';

import { play } from './lib/go-play.js';
import { write } from './lib/repository.js';

const require = createRequire(import.meta.url);
const WINE = require.resolve('../../../../mutation/go-wine.cjs');
const skip = process.platform !== 'linux' && 'Wine runs the tests of Windows on Linux only';
const FAR = 'm/win/far_test.go#TestFar@windows';
const VERSION = 'wine-9.0';

/** Gives some work a lane whose module has a file only Windows builds, with Wine or without. */
const windows = (work, wine = VERSION) =>
	play(async (tools) => {
		const { at, root, list, replan } = tools;
		write(root, {
			'm/win/far.go': 'package m // far = 1\n',
			'm/win/far_test.go': 'func TestFar(t *T) {}\n'
		});
		const far = (id, more) => ({
			id,
			path: at('m/win/far.go'),
			package: 'm',
			form: 'switch',
			site: id,
			...more
		});
		const mutants = [
			far(1),
			far(2, { form: 'invalid' }),
			far(3, { form: 'build', start: 19, end: 20, replacement: '2' })
		];
		replan((plan) => {
			plan.wine = wine;
			plan.lists.m.windows = {
				mutants,
				files: [at('m/win/far.go')],
				overlay: { [at('m/win/far.go')]: 'woven far' },
				binaries: [{ package: 'm/win', folder: at('m/win'), uses: ['m', 'm/win'] }]
			};
			plan.tests.TestFar = { folder: at('m/win'), sites: '1\n' };
		});
		await work({ ...tools, far: mutants, listed: list('m/win/far.go', root) });
	});

test('without Wine they are not judged on this system', { skip }, () =>
	windows(async ({ listed, open, ran, wined }) => {
		assert.deepEqual(
			listed.map(({ state, system, capped }) => [state, system, capped]),
			[
				['not judged on this system', undefined, true],
				['invalid', undefined, undefined],
				['not judged on this system', undefined, true]
			]
		);
		const { tests } = await open();
		assert.ok([...tests.keys()].every((id) => !id.includes('@')));
		assert.ok(ran().every(({ wine }) => wine === undefined));
		assert.deepEqual(wined(), []);
	}, null)
);

test('with Wine they wait for a verdict, as mutants of Windows', { skip }, () =>
	windows(({ listed, far }) => {
		assert.deepEqual(listed, [
			{ ...far[0], system: 'windows' },
			{ ...far[1], state: 'invalid', settled: true },
			{ ...far[2], system: 'windows' }
		]);
	})
);

test('their tests are compiled for Windows and run in a folder of the lane', { skip }, async () => {
	const before = process.env.NO_PROXY;
	process.env.NO_PROXY = 'of.the.host';
	try {
		await windows(async ({ open, asked, ran, wined, at }) => {
			asked();
			const lane = await open();
			const prefix = path.join(lane.base, 'wine');
			const compiled = asked()
				.filter(({ args }) => args[0] === 'test')
				.map(({ args, goos, c, texts }) => [args.at(-2), goos, c, texts.length]);
			assert.deepEqual(compiled, [
				[path.join(lane.base, 'woven-0'), undefined, undefined, 2],
				[path.join(lane.base, 'woven-1'), undefined, undefined, 2],
				[path.join(lane.base, 'woven-2.exe'), 'windows', '0', 1]
			]);
			assert.deepEqual(wined(), [{ name: 'wineboot', args: ['--init'], prefix, debug: '-all' }]);
			const runs = ran();
			const under = runs.filter(({ wine }) => wine);
			assert.deepEqual(
				under.map(({ binary, args, cwd, wine, scratch }) => [
					binary,
					args[0],
					cwd,
					wine,
					scratch.proxy
				]),
				[['woven-2.exe', '-test.run=^(?:TestFar)$', at('m/win'), prefix, undefined]]
			);
			assert.equal(under[0].limit, String(4 * 1024 * 1024));
			assert.ok(runs.some(({ wine, scratch }) => !wine && scratch.proxy === 'of.the.host'));
			assert.deepEqual(lane.tests.get(FAR).sites, new Set([1]), 'what it reached was read back');
			lane.dispose();
			assert.deepEqual(wined(), [{ name: 'wineserver', args: ['--kill'], prefix, debug: '-all' }]);
			assert.ok(!fs.existsSync(lane.base));
		});
	} finally {
		if (before === undefined) delete process.env.NO_PROXY;
		else process.env.NO_PROXY = before;
	}
});

test('a mutant meets the tests of its own system only', { skip }, () =>
	windows(async ({ open, listed, mutants, ran, replan }) => {
		const lane = await open();
		// The numbers of the two systems are the same: 1 is a site of both.
		assert.deepEqual(lane.select([], listed[0]), [FAR]);
		assert.deepEqual(lane.select([], listed[2]), [FAR]);
		const ours = lane.select([], mutants[0]);
		assert.ok(ours.length > 0 && !ours.includes(FAR));
		assert.ok(!lane.select([], mutants[2]).includes(FAR));
		const judged = async (red, mutant) => {
			ran();
			replan((plan) => (plan.tests.TestFar.red = red));
			const { state } = await lane.judgeMutant(0, mutant, [FAR]);
			return [state, ...ran().map(({ binary, active, wine }) => [binary, active, Boolean(wine)])];
		};
		assert.deepEqual(await judged([1, 2], listed[0]), [
			'killed',
			['woven-2.exe', '1', true],
			['woven-2.exe', '1', true],
			['woven-2.exe', undefined, true]
		]);
		assert.deepEqual(await judged([], listed[2]), ['survived', ['built-0.exe', '3', true]]);
	})
);

test('a build of one mutant is for Windows too', { skip }, () =>
	windows(async ({ open, listed, asked, at }) => {
		const lane = await open();
		asked();
		await lane.judgeMutant(0, listed[2], [FAR]);
		const [{ args, goos, c, texts }] = asked();
		assert.deepEqual([goos, c, args.at(-1)], ['windows', '0', 'm/win']);
		assert.deepEqual(texts, [[at('m/win/far.go'), 'package m // far = 2\n']]);
	})
);

test('a verdict of another Wine is asked again', { skip }, () =>
	windows(async ({ open }) => {
		const hash = (await open()).hashOf(FAR);
		assert.match(hash, /^[0-9a-f]{16}$/);
		assert.equal((await open()).hashOf(FAR), hash);
		await windows(async (other) => assert.equal((await other.open()).hashOf(FAR), hash));
		await windows(
			async (other) => assert.notEqual((await other.open()).hashOf(FAR), hash),
			'wine-10'
		);
	})
);

test('a Wine that does not start says why, and leaves nothing', { skip }, () =>
	windows(async ({ open, replan, folder }) => {
		const own = path.join(folder, 'own');
		fs.mkdirSync(own);
		const before = [process.env.TMPDIR, process.env.PATH];
		process.env.TMPDIR = own;
		try {
			replan((plan) => (plan.broken = 'wineboot'));
			await assert.rejects(open(), { message: 'wineboot --init failed:\nsaid\nno such thing\n' });
			fs.rmSync(path.join(folder, 'bin', 'wineboot'));
			process.env.PATH = path.join(folder, 'bin');
			await assert.rejects(open(), /^Error: wineboot could not run: .*ENOENT/);
		} finally {
			process.env.PATH = before[1];
			if (before[0] === undefined) delete process.env.TMPDIR;
			else process.env.TMPDIR = before[0];
		}
		assert.deepEqual(fs.readdirSync(own), []);
	})
);

test('Wine starts without its installers, within three minutes, and ends unheard', { skip }, () =>
	windows(({ folder }) => {
		const [spawn, asked] = [children.spawnSync, []];
		children.spawnSync = (command, args, options) => {
			asked.push([path.basename(command), args, options]);
			return { status: 0, stdout: '', stderr: '' };
		};
		delete require.cache[WINE];
		try {
			const { GoWine } = require(WINE);
			new GoWine(folder).close();
		} finally {
			children.spawnSync = spawn;
			delete require.cache[WINE];
		}
		const [[boot, , options], [server, , silent]] = asked;
		assert.deepEqual([boot, server], ['wineboot', 'wineserver']);
		assert.equal(options.timeout, 180000);
		assert.equal(options.env.WINEDLLOVERRIDES, 'mscoree=;mshtml=;winemenubuilder.exe=');
		assert.equal(silent.stdio, 'ignore');
	})
);

test('only a Linux host is asked for its Wine', { skip }, () =>
	windows(() => {
		const { wineHere } = require(WINE);
		assert.equal(wineHere(), VERSION);
		const platform = Object.getOwnPropertyDescriptor(process, 'platform');
		Object.defineProperty(process, 'platform', { ...platform, value: 'darwin' });
		try {
			assert.equal(wineHere(), null);
		} finally {
			Object.defineProperty(process, 'platform', platform);
		}
	})
);
