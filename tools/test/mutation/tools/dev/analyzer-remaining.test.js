// tools/test/mutation/tools/dev/analyzer-remaining.test.js

/**
 * ==============================================================================
 * MODULE: Analyzer Fidelity Check, Finger and File Shape Tests
 * DESCRIPTION:
 * Cases the per-tool tests leave open: the real engine loading, the finger
 * names of the Python tools, the line layout of genkey and keyboard files and
 * the reading of the optimizer's functions.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { analyserWorld, defaultLayouts } from '../lib/analyser-world.js';

const TOOL = repoPaths.abs('tools', 'dev', 'measure', 'verify-analyser-scores.cjs');

test('the shipped engine scripts load and an unknown analyzer runs nothing', () => {
	const run = spawnSync(process.execPath, [TOOL, '--analyser=none'], { encoding: 'utf8' });
	assert.equal(run.stderr, '');
	assert.deepEqual([run.status, run.stdout], [0, '']);
});

async function world(argv, options) {
	const made = analyserWorld({ argv, ...options });
	await made.run();
	return made;
}

// ---------------------------------------------------------------- cmini, a200

const CODES = ['KeyQ', 'KeyW', 'KeyE', 'KeyA', 'KeyS', 'KeyD', 'KeyZ', 'KeyX', 'KeyC'];
const STATS = [
	'alternate',
	'roll-in',
	'roll-out',
	'oneh-in',
	'oneh-out',
	'redirect',
	'bad-redirect',
	'dsfb-red',
	'dsfb-alt',
	'sfT',
	'sfR',
	'unknown',
	'sfb'
];

function cmini(results, board) {
	return world(['--analyser=cmini', '--python=/py', '--cmini-data=/m'], {
		board,
		parts: () => new Proxy({ left_hand: 50 }, { get: (parts, name) => parts[name] ?? 0 }),
		spawnSync: () => ({ status: 0, stdout: JSON.stringify(results) })
	});
}
const layoutOf = (keys, use = 0.5) => ({
	stats: Object.fromEntries(STATS.map((name) => [name, 0])),
	use: { LH: use },
	keys
});

test('each finger name of cmini is the model finger of the same number', async () => {
	const names = ['LR', 'LM', 'LI', 'LT', 'RT', 'RI', 'RM', 'RR', 'RP'];
	const board = { codes: CODES, finger: CODES.map((_, k) => k + 1) };
	const keys = Object.fromEntries(
		names.map((finger, k) => [String(k), { row: Math.floor(k / 3), col: k % 3, finger }])
	);
	const made = await cmini({ all: layoutOf(keys) }, board);
	assert.deepEqual(made.err, []);
	assert.match(made.out[0], /^cmini: 5 points, /);
	assert.doesNotMatch(made.out[0], /not our fingering/);
});

test('the left hand share of cmini is compared in percent', async () => {
	const board = { codes: CODES, finger: CODES.map(() => 0) };
	const keys = { a: { row: 0, col: 0, finger: 'LP' } };
	const made = await cmini({ one: layoutOf(keys) }, board);
	assert.ok(made.out[0].endsWith('left_hand 0.0e+0'), made.out[0]);
});

test('a QWERTY character standing on two keys is placed once', async () => {
	const board = { codes: ['KeyQ', 'KeyW', 'KeyE'], finger: [0, 1, 2] };
	const layouts = () =>
		defaultLayouts().map((layout) =>
			layout.id === 'qwerty' ? { ...layout, rows: { KeyW: ['x'], KeyE: ['x'] } } : layout
		);
	const made = await world(['--analyser=a200', '--python=/py', '--a200-data=/a'], {
		board,
		layouts,
		spawnSync: () => ({
			status: 0,
			stdout: JSON.stringify({
				data: {},
				layouts: Object.fromEntries(
					[
						'Qwerty',
						'Arensito',
						'Capewell',
						'Mtgap',
						'Engram',
						'Beakl-15',
						'Rolll',
						'Pine',
						'Heart',
						'Ctgap'
					].map((name) => [name, { k: { row: 0, col: 0, finger: 'LP' } }])
				),
				results: new Array(1)
			})
		})
	});
	const rows = made.of('score')[0][1].rows;
	assert.deepEqual([rows.KeyW, rows.KeyE], [['x', null, null, null], undefined]);
});

// ---------------------------------------------------------------- genkey

const genkeyFile = (name, fingers, tail = '') =>
	`${name}\nq w\na s\nz x\n${fingers.join('\n')}\n${tail}`;
const GOOD = ['0 1', '0 1', '0 1'];

test('genkey checks its three finger rows and nothing after them', async () => {
	const files = {
		'/exe': '',
		'/g/config.toml': 'Corpus = "old"\n',
		'/g/corpora/shai-iweb.json': '{}',
		'/g/layouts/first': genkeyFile('first', ['1 1', '0 1', '0 1']),
		'/g/layouts/noted': genkeyFile('noted', GOOD, '9 9\n')
	};
	const made = await world(['--analyser=genkey', '--genkey=/exe', '--genkey-data=/g'], {
		files,
		parts: () => ({
			finger_speed_lp: 1,
			finger_speed_lr: 1,
			index_left_pct: 1,
			index_right_pct: 1,
			sfb_pct: 1,
			lsb_pct: 1
		}),
		spawnSync: (exe, argv) => ({
			status: 0,
			stderr: '',
			stdout: {
				load: '',
				rank: 'first 1\nnoted 2\n',
				analyze: 'Finger Speed (weighted): [1 1]\nIndex Usage: 1% 1%\nSFBs: 1%\nLSBs: 1%\n'
			}[argv[0]]
		})
	});
	assert.deepEqual(made.err, []);
	assert.match(made.out[0], /^genkey: 5 points \(1 of its layouts\)/);
});

// ---------------------------------------------------------------- keyboard files

async function klo(template) {
	return world(['--analyser=dariogoetz', '--klo=/klo', '--klo-data=/d'], {
		files: { '/klo': '', '/d/config/keyboard/standard_qwerty_iso.yml': template }
	});
}

test('a key before the first row and a row too many are named', async () => {
	const early = await klo('base_layout:\n  - ["a"]\n');
	assert.deepEqual(early.err, ['verify-analyser-scores: base_layout row -1 has a key 1']);
	const many = await klo(`base_layout:\n${'  - - ["a"]\n'.repeat(6)}`);
	assert.deepEqual(many.err, ['verify-analyser-scores: base_layout row 5 has a key 0']);
});

// ---------------------------------------------------------------- optimizer

test('an optimizer function ends at its own closing brace', async () => {
	const terms = Array.from({ length: 11 }, (_, i) => `var t${i}_data = {"weight": 1}`);
	const source = [
		...terms,
		'var rcdata = [\n{"row":0,"col":0,"char":""}\n]',
		'function getCharacters() {}}',
		'function calculateScore(a, b) { return 0; }}',
		'sfb_data.score = calculateScore(1, 2); var sfb_data;',
		'results.push(1);'
	].join('\n');
	const texts = Object.fromEntries(
		[
			'carroll_alice_in_wonderland',
			'doyle_adventures_of_sherlock_holmes',
			'wikipedia_en_20_articles'
		].map((name) => [`/repo/corpus.languages/english/original/${name}.txt`, 'a\n'])
	);
	const made = await world(['--analyser=cyanophage', '--cyanophage=/cy'], {
		files: {
			...texts,
			'/cy/optimiser.js': source,
			'/cy/worker.js': "function calculateMetrics() { throw new Error('reached'); }"
		}
	});
	assert.deepEqual(made.err, ['verify-analyser-scores: reached']);
});
