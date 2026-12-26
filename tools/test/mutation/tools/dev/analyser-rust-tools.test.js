// tools/test/mutation/tools/dev/analyser-rust-tools.test.js

/**
 * ==============================================================================
 * MODULE: Oxeylyzer and genkey Comparison Tests
 * DESCRIPTION:
 * Both comparisons on fake tools: the temporary copy they prepare, the commands
 * they run, the output they read, the gaps they print and every refusal.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { analyserWorld, digest, libraryLayout } from '../lib/analyser-world.js';

const ESC = '\u001b';
const LAYOUTS = [
	'qwerty',
	'dvorak',
	'colemak',
	'colemak_dh',
	'workman',
	'mtgap30',
	'canary',
	'semimak',
	'engram',
	'norman',
	'qgmlwy',
	'sturdy',
	'isrt',
	'hands_down',
	'boo',
	'recurva',
	'whorf',
	'noctum'
];
const LABELS = {
	Sfb: 'sfb_pct',
	'Finger Speed': 'finger_speed',
	Stretches: 'stretches',
	Inrolls: 'inrolls',
	Outrolls: 'outrolls',
	Onehands: 'onehands',
	Alternates: 'alternates',
	'Alternates (sfs)': 'alternates_sfs',
	Redirects: 'redirects',
	'Redirects Sfs': 'redirects_sfs',
	'Bad Redirects': 'bad_redirects',
	'Bad Redirects Sfs': 'bad_redirects_sfs'
};
const OXEY_PARTS = () =>
	Object.fromEntries(Object.values(LABELS).map((part, i) => [part, i + 0.5]));
const TEXTS = ['alice', 'sherlock', 'wikien', 'pyrich'];
const CONFIG = 'x = 1\ncorpus = "a"\nlayouts = "b"\ncorpus_configs = "c"\n';
/** Oxeylyzer's own layout folder, inside its data folder. */
const OXEY_DIR = 'static/'.concat('layouts');
const OXEY_FILES = {
	'/exe': '',
	'/data/static/layouts/a': '',
	'/conf': CONFIG
};

/** One layout's block: every statistic, then its score, with colour codes. */
const block = (layout, k) =>
	[
		`${layout}`,
		...Object.keys(LABELS).map(
			(label, i) =>
				`${label}:   ${ESC}[1;32m${i === 0 ? '-' : ''}${i}.25${i % 2 ? '%  ' : ''}${ESC}[0m`
		),
		`Score: ${k % 2 ? '-' : ''}${k}.125`
	].join('\n');
const oxeyOutput = (edit = (x) => x) => ({
	status: 0,
	stdout: edit(`ready\n${LAYOUTS.map(block).join('\n')}\n`),
	stderr: 'warn\n'
});

async function oxeylyzer(argv, { files = OXEY_FILES, answer = () => oxeyOutput(), ...rest } = {}) {
	const world = analyserWorld({
		argv: ['--analyser=oxeylyzer', ...argv],
		files: { ...files },
		parts: OXEY_PARTS,
		spawnSync: answer,
		...rest
	});
	await world.run();
	return world;
}
const OXEY_ARGS = ['--oxeylyzer=/exe', '--oxeylyzer-data=/data', '--oxeylyzer-config=/conf'];

test('Oxeylyzer runs on a copy holding our texts and its config, and prints the gaps', async () => {
	const world = await oxeylyzer(OXEY_ARGS);
	assert.deepEqual(world.err, []);
	assert.deepEqual(world.out, [
		'Oxeylyzer: 72 points, Score mean |gap| 53.2915, max 104.3550',
		"Oxeylyzer, per metric (ours − theirs, in the tool's unit):",
		'  score                    72 points, mean |gap| 53.2915, max 104.3550',
		'  sfb_pct                  72 points, mean |gap| 0.7500, max 0.7500',
		'  finger_speed             72 points, mean |gap| 0.2500, max 0.2500',
		'  stretches                72 points, mean |gap| 0.2500, max 0.2500',
		'  inrolls                  72 points, mean |gap| 0.2500, max 0.2500',
		'  outrolls                 72 points, mean |gap| 0.2500, max 0.2500',
		'  onehands                 72 points, mean |gap| 0.2500, max 0.2500',
		'  alternates               72 points, mean |gap| 0.2500, max 0.2500',
		'  alternates_sfs           72 points, mean |gap| 0.2500, max 0.2500',
		'  redirects                72 points, mean |gap| 0.2500, max 0.2500',
		'  redirects_sfs            72 points, mean |gap| 0.2500, max 0.2500',
		'  bad_redirects            72 points, mean |gap| 0.2500, max 0.2500',
		'  bad_redirects_sfs        72 points, mean |gap| 0.2500, max 0.2500'
	]);
	const [run] = world.of('run');
	assert.deepEqual(run, [
		'/exe',
		[],
		{
			input: [
				'load alice',
				'language alice',
				...LAYOUTS.map((l) => `analyze ${l}`),
				'quit',
				''
			].join('\n'),
			env: { HOME: '/h', OXEYLYZER_DATA_DIR: '/tmp/t1' },
			encoding: 'utf8',
			timeout: 600000,
			maxBuffer: 1 << 26
		}
	]);
	assert.equal(world.of('run').length, 4);
	assert.equal(
		world.files.get('/tmp/t1/config.toml'),
		'x = 1\ncorpus = "/tmp/t1/static/language_data/english.json"\n' +
			'layouts = "/tmp/t1/static/layouts/english/*.dof"\n' +
			'corpus_configs = "/tmp/t1/static/corpus_configs/**/*.toml"\n'
	);
	assert.deepEqual(world.of('rm'), [['/tmp/t1', { recursive: true, force: true }]]);
	assert.equal(digest(world.journal), '6ce8d6b44ff2fb837ad1599d');
});

test('--verbose prints every statistic and one line per text', async () => {
	const world = await oxeylyzer([...OXEY_ARGS, '--verbose']);
	assert.equal(world.out.length, 4 * (18 * 12 + 1) + 15);
	assert.equal(digest(world.out), '783c2bad8b24ffd577f7b1b8');
});

test('without --oxeylyzer-config the config beside the data folder is read', async () => {
	const world = await oxeylyzer(['--oxeylyzer=/exe', '--oxeylyzer-data=/x/data'], {
		files: { '/exe': '', '/x/data/static/layouts/a': '', '/x/config/config.toml': CONFIG }
	});
	assert.deepEqual(world.err, []);
});

test('a missing config, executable or data folder is named', async () => {
	for (const [gone, message] of [
		['/conf', 'no Oxeylyzer config at /conf'],
		['/exe', 'no Oxeylyzer executable at /exe'],
		['/data/static/layouts/a', `/data is not Oxeylyzer's data folder (no ${OXEY_DIR})`]
	]) {
		const files = { ...OXEY_FILES };
		delete files[gone];
		const world = await oxeylyzer(OXEY_ARGS, { files });
		assert.deepEqual(world.err, [`verify-analyser-scores: ${message}`]);
		assert.deepEqual(world.of('mkdtemp'), []);
	}
});

test('a config without one of its paths is refused, the copy removed', async () => {
	for (const key of ['corpus', 'layouts', 'corpus_configs']) {
		const world = await oxeylyzer(OXEY_ARGS, {
			files: { ...OXEY_FILES, '/conf': CONFIG.replace(`\n${key} = `, `\n#${key} = `) }
		});
		assert.deepEqual(world.err, [`verify-analyser-scores: /conf has no ${key} line`]);
		assert.equal(world.of('rm').length, 1);
		assert.deepEqual(world.of('run'), []);
	}
});

test('a failed run or a missing score or statistic is reported', async () => {
	const failed = await oxeylyzer(OXEY_ARGS, {
		answer: () => ({ ...oxeyOutput(), status: 2, stderr: 'y'.repeat(700) })
	});
	assert.deepEqual(failed.err, [
		`verify-analyser-scores: Oxeylyzer on alice: 18 scores, exit 2\n${'y'.repeat(600)}`
	]);
	const short = await oxeylyzer(OXEY_ARGS, {
		answer: () => ({ status: 0, stdout: 'Score: 1\n  Score: 2\nxScore: 3\n', stderr: '' })
	});
	assert.deepEqual(short.err, [
		'verify-analyser-scores: Oxeylyzer on alice: 1 scores, exit 0\nScore: 1\n  Score: 2\nxScore: 3\n'
	]);
	for (const label of ['Sfb', 'Alternates (sfs)']) {
		const world = await oxeylyzer(OXEY_ARGS, {
			answer: () => oxeyOutput((out) => out.replace(`\n${label}:`, `\nx${label}:`))
		});
		assert.deepEqual(world.err, [
			`verify-analyser-scores: Oxeylyzer on alice, qwerty: no « ${label} » line`
		]);
	}
});

/** A genkey layout file: name, three rows of keys, three of fingers. */
const genkeyFile = (name, keys = ['Q w', 'a s', 'z x'], fingers = ['0 1', '0 1', '0 1']) =>
	`${name}\n${keys.join('\n')}\n${fingers.join('\n')}\n`;
const GENKEY_FILES = {
	'/exe': '',
	'/g/config.toml': 'A = 1\nCorpus = "old"\nB = 2\n',
	'/g/corpora/shai-iweb.json': '{}',
	'/g/layouts/one': genkeyFile(
		' Layout One ',
		['  Q  w ', 'a s d e', 'z x'],
		['0 1', '0 1 1 1', '0 1']
	),
	'/g/layouts/two': genkeyFile('two'),
	'/g/layouts/_skipped': genkeyFile('skipped'),
	'/g/layouts/finger': genkeyFile('finger', undefined, ['0 1', '1 1', '0 1']),
	'/g/layouts/count': genkeyFile('count', ['q w', 'a', 'z x']),
	'/g/layouts/extra': genkeyFile('extra', undefined, ['0 1', '0 1', '0 1 1'])
};
const analysis = (speeds = '1.5 2.5') =>
	`${ESC}[1mFinger Speed (weighted): [${speeds}]${ESC}[0m\nIndex Usage: 10.5% 11.5%\nSFBs: 2.5%\nLSBs: 0.5%\n`;
const genkeyParts = () => ({
	finger_speed_lp: 1,
	finger_speed_lr: 2,
	index_left_pct: 12,
	index_right_pct: 13,
	sfb_pct: 3,
	lsb_pct: 1
});
const genkeyAnswer =
	({ rank = '  Layout One      40.5\ntwo -8\nnoise\n', analyze = analysis(), fail } = {}) =>
	(exe, argv) => {
		if (argv[0] === fail) return { status: 3, stdout: '', stderr: 'bad' };
		return { status: 0, stdout: { load: '', rank, analyze }[argv[0]] };
	};

async function genkey({ files = GENKEY_FILES, argv = [], answer = genkeyAnswer() } = {}) {
	const world = analyserWorld({
		argv: ['--analyser=genkey', '--genkey=/exe', '--genkey-data=/g', ...argv],
		files: { ...files },
		parts: genkeyParts,
		spawnSync: answer
	});
	await world.run();
	return world;
}

test('genkey loads each text, ranks and analyses its column-fingered layouts', async () => {
	const world = await genkey();
	assert.deepEqual(world.err, []);
	assert.deepEqual(world.out, [
		'genkey: 10 points (2 of its layouts), Score mean |gap| 311.036 %, max 965.000 %',
		"genkey, per metric (ours − theirs, in the tool's unit):",
		'  score                    10 points, mean |gap| 32.7760, max 77.2000',
		'  finger_speed_lp          10 points, mean |gap| 0.5000, max 0.5000',
		'  finger_speed_lr          10 points, mean |gap| 0.5000, max 0.5000',
		'  index_left_pct           10 points, mean |gap| 1.5000, max 1.5000',
		'  index_right_pct          10 points, mean |gap| 1.5000, max 1.5000',
		'  sfb_pct                  10 points, mean |gap| 0.5000, max 0.5000',
		'  lsb_pct                  10 points, mean |gap| 0.5000, max 0.5000'
	]);
	const runs = world.of('run');
	assert.deepEqual(
		runs.slice(0, 5).map((r) => r[1]),
		[
			['load', 'alice.txt'],
			['rank'],
			['analyze', 'Layout One'],
			['analyze', 'two'],
			['load', 'sherlock.txt']
		]
	);
	assert.deepEqual(runs[0][2], { cwd: '/tmp/t1', encoding: 'utf8', maxBuffer: 1 << 26 });
	const configs = world.of('write').map((w) => w[1]);
	assert.deepEqual(configs.slice(0, 2), [
		'A = 1\nCorpus = "shai-iweb"\nB = 2\n',
		'A = 1\nCorpus = "alice"\nB = 2\n'
	]);
	assert.equal(configs.length, 10);
	const [, layout, , how] = world.of('score')[0];
	assert.deepEqual(how, { keyboard: 'ansi' });
	assert.deepEqual(layout, {
		id: 'Layout One',
		name: 'Layout One',
		rows: {
			KeyQ: ['q', null, null, null],
			KeyW: ['w', null, null, null],
			KeyA: ['a', null, null, null],
			KeyS: ['s', null, null, null],
			KeyD: ['d', null, null, null],
			KeyZ: ['z', null, null, null],
			KeyX: ['x', null, null, null]
		},
		fingering: 'standard'
	});
	assert.equal(digest(world.journal), '9332b9b708891a58b5a12c5e');
});

test('genkey --verbose prints one line per text', async () => {
	const world = await genkey({ argv: ['--verbose'] });
	assert.match(world.out[0], /^ {2}alice {5}Layout One 40\.5\/\d+\.\d{3} {2}two -8\/\d+\.\d{3}$/);
	assert.equal(world.out.filter((l) => l.startsWith('  germinal ')).length, 1);
});

test('genkey refuses a missing tool, folder or config line', async () => {
	for (const [gone, message] of [
		['/exe', 'no genkey executable at /exe'],
		['/g/config.toml', "/g is not genkey's folder (no config.toml)"],
		['/g/corpora/shai-iweb.json', "/g is not genkey's folder (no corpora/shai-iweb.json)"]
	]) {
		const files = { ...GENKEY_FILES };
		delete files[gone];
		const world = await genkey({ files });
		assert.deepEqual(world.err, [`verify-analyser-scores: ${message}`]);
	}
	const bare = await genkey({
		files: { '/exe': '', '/g/config.toml': '', '/g/corpora/shai-iweb.json': '' }
	});
	assert.deepEqual(bare.err, ["verify-analyser-scores: /g is not genkey's folder (no layouts)"]);
	const config = await genkey({ files: { ...GENKEY_FILES, '/g/config.toml': '#Corpus = 1\n' } });
	assert.deepEqual(config.err, ['verify-analyser-scores: genkey config.toml has no Corpus line']);
	assert.equal(config.of('rm').length, 1);
});

test('genkey reports a failed command, an unranked layout and unreadable analyses', async () => {
	const failed = await genkey({ answer: genkeyAnswer({ fail: 'load' }) });
	assert.deepEqual(failed.err, ['verify-analyser-scores: genkey load alice.txt: exit 3\nbad']);
	const unranked = await genkey({ answer: genkeyAnswer({ rank: 'two 1\n' }) });
	assert.deepEqual(unranked.err, [
		'verify-analyser-scores: genkey on alice: no score for Layout One'
	]);
	for (const gone of ['Finger Speed', 'Index Usage', 'SFBs', 'LSBs']) {
		const analyze = analysis().replace(gone, `x${gone}`) + 'z'.repeat(500);
		const world = await genkey({ answer: genkeyAnswer({ analyze }) });
		const shown = analyze.replace(/\u001b\[[0-9;]*m/g, '').slice(0, 400);
		assert.deepEqual(world.err, [
			`verify-analyser-scores: genkey analyze: unexpected output\n${shown}`
		]);
	}
	const short = await genkey({ answer: genkeyAnswer({ analyze: analysis('1.5') }) });
	assert.match(short.err[0], /finger_speed_lr: not a number \(ours 2, theirs undefined\)/);
});

test('genkey reads columns however its files and output space them', async () => {
	const files = {
		...GENKEY_FILES,
		'/g/layouts/two': genkeyFile('two', [' q   w ', 'a  s ', ' z x'], [' 0   1', '0 1 ', '0  1']),
		'/g/layouts/blank': genkeyFile('blank', ['q w', 'a s', ''], ['0 1', '0 1', '']),
		'/g/layouts/short': genkeyFile('short', ['q w', 'a s', ''], ['0 1', '0 1', '0']),
		'/g/config.toml': 'XCorpus = "kept"\nCorpus = "old"\n'
	};
	const analyze = `${ESC}[1;38;5;12m${ESC}[mFinger Speed (weighted): [  1.5   2.5  ]\nIndex Usage: 10.5% 11.5%\nSFBs: 2.5%\nLSBs: 0.5%\n`;
	const rank = 'blank 1\n  Layout One      40.5\ntwo -8\ntwo 9 points\ntwo 99pts\n';
	const world = await genkey({ files, answer: genkeyAnswer({ analyze, rank }) });
	assert.deepEqual(world.err, []);
	const scored = world.of('score').slice(0, 3);
	assert.deepEqual(
		scored.map(([, layout]) => layout.id),
		['Layout One', 'two', 'blank']
	);
	assert.deepEqual(Object.keys(scored[2][1].rows), ['KeyQ', 'KeyW', 'KeyA', 'KeyS']);
	assert.equal(world.of('write')[0][1], 'XCorpus = "kept"\nCorpus = "shai-iweb"\n');
	assert.match(world.out[0], /^genkey: 15 points \(3 of its layouts\)/);
});

test('a data folder holding other static files is not Oxeylyzer’s', async () => {
	const files = { '/exe': '', '/data/static/other': '', '/conf': CONFIG };
	const world = await oxeylyzer(OXEY_ARGS, { files });
	assert.equal(world.err.length, 1);
	assert.match(world.err[0], /layouts/);
});

test('a statistic line naming a score does not split a layout block', async () => {
	const answer = () =>
		oxeyOutput((text) => text.replace(/\nScore: /g, '\nTrigram Score: 7\nScore: '));
	const plain = await oxeylyzer(OXEY_ARGS);
	const noisy = await oxeylyzer(OXEY_ARGS, { answer });
	assert.deepEqual(noisy.err, []);
	assert.deepEqual(noisy.out, plain.out);
});

test('genkey reads the same figures from spaced output and past lines that are no rank', async () => {
	const plain = await genkey();
	const noisy = await genkey({
		answer: genkeyAnswer({
			analyze: analysis('  1.5   2.5  '),
			rank: '  Layout One      40.5\ntwo -8\nnoise\ntwo 99pts\n'
		})
	});
	assert.deepEqual(noisy.err, []);
	assert.deepEqual(noisy.out, plain.out);
});
