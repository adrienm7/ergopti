// tools/test/mutation/tools/mutation-verdicts/run-reporting.test.js

/**
 * ==============================================================================
 * MODULE: What the Command Tells While and After It Runs
 * DESCRIPTION:
 * Progress once thirty seconds have gone by, what a survivor is written down as,
 * how a verdict is filed, and lanes asked to load mutants by bounded batches.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { after, before, test } from 'node:test';

import { CONFIG, LUA, openStubShop } from './lib/shop-repository.js';

const NUMBER = '1 -> 2';
const PROGRESS_MS = 30000;
const skip = process.platform === 'win32' && 'the sandbox copy needs a POSIX host';

let shop;
before(() => {
	if (!skip) shop = openStubShop();
});
after(() => shop?.dispose());

const run = (...flags) => shop.run(CONFIG, '--workers=1', '--report=out.report', ...flags);
const progress = (said) => said.split('\n').filter((line) => line.startsWith('  linux: '));

test('progress is told when more than thirty seconds went by, not before', { skip }, () => {
	shop.scenario({ tickMs: PROGRESS_MS });
	assert.deepEqual(progress(run().said), ['  linux: 2 of 3 mutants run']);
	shop.scenario({ tickMs: PROGRESS_MS + 1 });
	assert.deepEqual(progress(run().said), [
		'  linux: 1 of 3 mutants run',
		'  linux: 2 of 3 mutants run',
		'  linux: 3 of 3 mutants run'
	]);
});

test('batches tell their progress by the same rule', { skip }, () => {
	const settle = Object.fromEntries(
		['a == 1 -> nil', '== -> ~=', NUMBER].map((key) => [key, { state: 'killed' }])
	);
	shop.scenario({ tickMs: PROGRESS_MS, settle });
	assert.deepEqual(progress(run().said), ['  linux: 2 of 3 mutants settled in batches']);
	shop.scenario({ tickMs: PROGRESS_MS + 1, settle });
	assert.equal(progress(run().said).length, 3);
});

test('a survivor is written down with everything that names it', { skip }, () => {
	shop.scenario({ verdicts: { [NUMBER]: { state: 'survived', left: 0 } } });
	run();
	const [survivor] = JSON.parse(shop.read('out.report')).survivors;
	assert.deepEqual(survivor, {
		file: 'a.lua',
		line: 1,
		state: 'survived',
		operator: 'number',
		original: '1',
		replacement: '2',
		left: 0,
		source: LUA.trim(),
		tests: ['t.py']
	});
});

test('a verdict is filed under its lane, its source and its range', { skip }, () => {
	shop.scenario();
	run();
	const cache = path.join(shop.root, '.mutation-cache');
	const keys = fs
		.readdirSync(cache)
		.flatMap((file) => fs.readFileSync(path.join(cache, file), 'utf8').split('\n'))
		.filter(Boolean)
		.map((line) => JSON.parse(line).key)
		.filter(Boolean);
	const hash = keys[0].split(':')[2];
	assert.match(hash, /^[0-9a-f]{16}$/);
	const start = LUA.indexOf('1');
	assert.ok(keys.includes(`linux:a.lua:${hash}:${start}:${start + 1}:2`), keys.join('\n'));
});

test('a lane is asked to load mutants by batches of four hundred', { skip }, () => {
	shop.scenario();
	// One mutant per number and one for the assignment holding them.
	shop.write('a.lua', `x = {\n${'1,\n'.repeat(400)}}\n`);
	run();
	assert.deepEqual(
		shop.calls('loads').map((call) => call.count),
		[400, 1]
	);
	shop.write('a.lua', LUA);
});
