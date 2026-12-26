// tools/test/mutation/tools/dev/analyser-klo.test.js

/**
 * ==============================================================================
 * MODULE: Keyboard Layout Optimizer Comparison Tests
 * DESCRIPTION:
 * The comparison on a fake evaluator: the keyboard files it writes, the command
 * it runs, the metrics it reads, the gaps it prints and every refusal.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { analyserWorld, digest, defaultLayouts } from '../lib/analyser-world.js';

async function compare(argv, { files = {}, ...rest }) {
	const world = analyserWorld({ argv, files: { ...files }, ...rest });
	await world.run();
	return world;
}

// ---------------------------------------------------------------- KLO

const TEMPLATE = [
	'name: q',
	'base_layout:',
	...[14, 13, 14, 13].flatMap((n, row) =>
		Array.from({ length: n }, (_, col) => `  - ${col ? '' : '- '}["o${row}.${col}"]`)
	),
	'  # comment',
	'  - - ["ctl"]',
	...Array.from({ length: 7 }, () => '    - ["m"]'),
	'other:',
	'  - - ["kept"]',
	''
].join('\r\n');

/** Every free key has a base symbol; `edit` changes rows. */
const fullLayouts =
	(edit = () => {}) =>
	() =>
		defaultLayouts().map((layout) => {
			const rows = {
				Space: [' '],
				Backquote: [null, 'S'],
				Digit1: ['1', '!'],
				Digit2: ['ab', 'B'],
				Digit3: ['3', 'cd']
			};
			for (const code of [
				'KeyQ',
				'KeyW',
				'KeyE',
				'KeyR',
				'KeyT',
				'KeyY',
				'KeyU',
				'KeyI',
				'KeyO',
				'KeyP',
				'KeyA',
				'KeyS',
				'KeyD',
				'KeyF',
				'KeyG',
				'KeyH',
				'KeyJ',
				'KeyK',
				'KeyL',
				'Semicolon',
				'Quote',
				'KeyZ',
				'KeyX',
				'KeyC',
				'KeyV',
				'KeyB',
				'KeyN',
				'KeyM',
				'Comma',
				'Period'
			])
				rows[code] = [code.at(-1), code.at(-1).toUpperCase()];
			edit(rows, layout.id);
			return { ...layout, rows, dead: { d: 1 }, command: { c: 1 } };
		});
const METRICS = JSON.stringify([
	{
		total_cost: 8,
		details: {
			individual_results: [
				{
					metric_costs: [
						{ core: { name: 'Finger Balance' }, weighted_cost: 1 },
						{ core: { name: 'Finger  Balance!' }, weighted_cost: 9 }
					]
				},
				{
					metric_costs: [
						{ core: { name: 'Finger Balance' }, weighted_cost: 2 },
						{ core: { name: 'Sfbs' }, weighted_cost: 4 }
					]
				}
			]
		}
	}
]);
const KLO_FILES = { '/klo': '', '/d/config/keyboard/standard_qwerty_iso.yml': TEMPLATE };

async function klo({
	files = KLO_FILES,
	argv = [],
	layouts = fullLayouts(),
	status = 0,
	...rest
} = {}) {
	return compare(['--analyser=dariogoetz', '--klo=/klo', '--klo-data=/d', ...argv], {
		files,
		layouts,
		spawnSync: () => ({ status, stdout: METRICS, stderr: 'e'.repeat(500) }),
		score: () => 10,
		parts: () => ({ finger_balance: 5, oxey_sfbs: 6, mystery: 1, not_found_pct: 2 }),
		...rest
	});
}

test('each library layout is written into the keyboard file with its layout string', async () => {
	const world = await klo();
	assert.deepEqual(world.err, []);
	assert.deepEqual(world.out, [
		'Keyboard Layout Optimizer: 50 points, mean |gap| 25.000000 %, max 25.000000 %',
		"Keyboard Layout Optimizer, per metric (ours − theirs, in the tool's unit):",
		'  score                    50 points, mean |gap| 2.000000000, max 2.000000000',
		'  finger_balance           50 points, mean |gap| 2.000000000, max 2.000000000',
		'  oxey_sfbs                50 points, mean |gap| 2.000000000, max 2.000000000',
		'  parts with no metric of its name: mystery'
	]);
	assert.deepEqual(world.of('run')[0], [
		'/klo',
		[
			'-l',
			'/tmp/t1/qwerty.yml',
			'--corpus',
			'/repo/corpus.languages/english/original/carroll_alice_in_wonderland.txt',
			'--json',
			'QWERTYUIOPASDFGHJKLZXCVBNMad'
		],
		{ cwd: '/d', encoding: 'utf8', maxBuffer: 1 << 28 }
	]);
	assert.equal(
		world.files.get('/tmp/t1/qwerty.yml'),
		'name: q\nbase_layout:\n  - - [""]\n  - ["1", "!"]\n  - [""]\n  - ["3"]\n  - [""]\n  - [""]\n  - [""]\n  - [""]\n  - [""]\n  - [""]\n  - [""]\n  - [""]\n  - [""]\n  - ["o0.13"]\n  - - ["o1.0"]\n  - ["Q", "Q"]\n  - ["W", "W"]\n  - ["E", "E"]\n  - ["R", "R"]\n  - ["T", "T"]\n  - ["Y", "Y"]\n  - ["U", "U"]\n  - ["I", "I"]\n  - ["O", "O"]\n  - ["P", "P"]\n  - [""]\n  - [""]\n  - - ["o2.0"]\n  - ["A", "A"]\n  - ["S", "S"]\n  - ["D", "D"]\n  - ["F", "F"]\n  - ["G", "G"]\n  - ["H", "H"]\n  - ["J", "J"]\n  - ["K", "K"]\n  - ["L", "L"]\n  - ["n", "N"]\n  - ["e", "E"]\n  - [""]\n  - ["o2.13"]\n  - - ["o3.0"]\n  - [""]\n  - ["Z", "Z"]\n  - ["X", "X"]\n  - ["C", "C"]\n  - ["V", "V"]\n  - ["B", "B"]\n  - ["N", "N"]\n  - ["M", "M"]\n  - ["a", "A"]\n  - ["d", "D"]\n  - [""]\n  - ["o3.12"]\n  # comment\n  - - ["ctl"]\n    - ["m"]\n    - ["m"]\n    - [" "]\n    - ["m"]\n    - ["m"]\n    - ["m"]\n    - ["m"]\nother:\n  - - ["kept"]\n'
	);
	const [analyser, layout, , how] = world.of('score')[0];
	assert.equal(analyser, 'dariogoetz');
	assert.deepEqual(how, { keyboard: 'iso' });
	assert.deepEqual(layout.rows.Backquote, [null, null, null, null]);
	assert.deepEqual(layout.rows.Digit1, ['1', '!', null, null]);
	assert.deepEqual(layout.rows.Digit2, [null, null, null, null]);
	assert.deepEqual(layout.rows.Digit3, ['3', null, null, null]);
	assert.deepEqual([layout.dead, layout.command], [{}, {}]);
	assert.equal(digest(world.journal), '1180030d27a8349a1b3e8bd3');
});

test('a layout with no base symbol or a space on a permuted key is skipped and named', async () => {
	const layouts = fullLayouts((rows, id) => {
		if (id === 'azerty') delete rows.KeyQ;
		if (id === 'ergol') rows.KeyP = [' '];
		if (id === 'bepo') rows.Comma = [null, 'x'];
		if (id === 'qwertz') delete rows.Digit1;
	});
	const world = await klo({ layouts, argv: ['--verbose'] });
	assert.deepEqual(world.err, []);
	assert.equal(
		world.out.filter((l) => l.startsWith('Keyboard Layout Optimizer:'))[0],
		'Keyboard Layout Optimizer: 35 points, mean |gap| 25.000000 %, max 25.000000 % (skipped, a dead key on a permuted key: azerty, ergol, bepo)'
	);
	assert.equal(
		world.out[0],
		'  alice     qwerty 8.000/10.000  qwertz 8.000/10.000  dvorak 8.000/10.000  colemak 8.000/10.000  workman 8.000/10.000  canary 8.000/10.000  ergopti 8.000/10.000'
	);
});

test('a keyboard file of another shape is refused', async () => {
	for (const [template, message] of [
		['a: 1\n', 'the keyboard file has no base_layout'],
		['x base_layout:\n', 'the keyboard file has no base_layout'],
		[`base_layout:\n  - - ["a"]\n${'    - ["a"]\n'.repeat(14)}`, 'base_layout row 0 has a key 14']
	]) {
		const world = await klo({
			files: { '/klo': '', '/d/config/keyboard/standard_qwerty_iso.yml': template }
		});
		assert.deepEqual(world.err, [`verify-analyser-scores: ${message}`]);
		assert.equal(world.of('rm').length, 1);
	}
});

test('a missing evaluate, template or a failed run is reported', async () => {
	const gone = await klo({ files: {} });
	assert.deepEqual(gone.err, ['verify-analyser-scores: no evaluate executable at /klo']);
	const bare = await klo({ files: { '/klo': '' } });
	assert.deepEqual(bare.err, [
		'verify-analyser-scores: /d has no /d/config/keyboard/standard_qwerty_iso.yml'
	]);
	const failed = await klo({ status: 4 });
	assert.deepEqual(failed.err, [
		`verify-analyser-scores: evaluate qwerty on alice: exit 4\n${'e'.repeat(400)}`
	]);
});

test('only a key line of the base layout is rewritten', async () => {
	const kept = ['  # - ["x"]', '  - ["y"] # note', '  - ["z"]#'];
	const template = TEMPLATE.replace('  # comment', kept.join('\r\n'));
	const world = await klo({
		files: { ...KLO_FILES, '/d/config/keyboard/standard_qwerty_iso.yml': template }
	});
	assert.deepEqual(world.err, []);
	const [, written] = world.of('write')[0];
	for (const line of kept)
		assert.ok(
			written.split('\n').some((l) => l.trimEnd() === line),
			line
		);
});

test('the last row may hold more keys than our layouts have', async () => {
	const template = TEMPLATE.replace('    - ["m"]', '    - ["m"]\r\n    - ["extra"]');
	const world = await klo({
		files: { ...KLO_FILES, '/d/config/keyboard/standard_qwerty_iso.yml': template }
	});
	assert.deepEqual(world.err, []);
});

test('a metric is matched by its name whatever separates its words', async () => {
	const metrics = JSON.stringify([
		{
			total_cost: 8,
			details: {
				individual_results: [
					{ metric_costs: [{ core: { name: 'Oxey - SFBs' }, weighted_cost: 4 }] }
				]
			}
		}
	]);
	const run = (parts) =>
		klo({
			spawnSync: () => ({ status: 0, stdout: metrics, stderr: '' }),
			parts: () => parts
		});
	const matched = await run({ oxey_sfbs: 6 });
	assert.ok(matched.out.some((line) => line.startsWith('  oxey_sfbs ')));
	assert.ok(!matched.out.some((line) => line.includes('no metric of its name')));
	const unmatched = await run({ oxey_sfbs: 6, one: 1, two: 2 });
	assert.equal(unmatched.out.at(-1), '  parts with no metric of its name: one, two');
});
