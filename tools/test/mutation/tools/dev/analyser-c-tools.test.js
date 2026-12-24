// tools/test/mutation/tools/dev/analyser-c-tools.test.js

/**
 * ==============================================================================
 * MODULE: keygen, carpalx and Keyboard Layout Optimizer Comparison Tests
 * DESCRIPTION:
 * The three comparisons on fake tools: the layout files they write, the
 * commands they run, the output they read, the gaps they print and every
 * refusal.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { analyserWorld, digest, defaultLayouts, libraryLayout } from '../lib/analyser-world.js';

const TEXT = 'text é';
async function tool(argv, { files = {}, ...rest }) {
	const world = analyserWorld({ argv, files: { ...files }, ...rest });
	await world.run();
	return world;
}

// ---------------------------------------------------------------- keygen

/** A keygen key map of 34 characters, `left` at the left thumb. */
const keymap = (first, left = '\\0') =>
	[first, "'\\''", "'\\\\'", "'\\n'", ...Array(28).fill("'x'"), `'${left}'`, "'t'"].join(', ');
const layoutRs = (name, base = keymap("'a'"), shift = keymap("'A'")) =>
	`pub static ${name}_LAYOUT: Layout = Layout(\n\tLayer(KeyMap([${base}])),\n\tLayer(KeyMap([\n\t${shift}])));\n`;
const RS = layoutRs('ONE') + layoutRs('THUMB', keymap("'a'", 'e')) + layoutRs('TWO', keymap("'b'"));
const KEYGEN_FILES = { '/exe': '', '/k/src/layout.rs': RS };
const REFS =
	'Reference: ONE\nfoo\ntotal: 3; scaled: 2.5\nReference: MISSING\nscaled: 9\nReference: TWO\nscaled: -4e0\n';

/** A fake refine process emitting `chunks`, then exiting. */
function child(chunks, { exit, error, silent } = {}) {
	const handlers = {};
	const process_ = {
		killed: 0,
		stdout: { on: (event, handler) => (handlers[event] = handler) },
		on: (event, handler) => (handlers[event] = handler),
		kill: () => process_.killed++
	};
	setImmediate(() => {
		if (error) return handlers.error(new Error('no spawn'));
		for (const chunk of chunks) handlers.data(chunk);
		if (!silent) handlers.exit(exit ?? 0);
	});
	return process_;
}

async function keygen({
	files = KEYGEN_FILES,
	argv = [],
	refs = REFS,
	status = 0,
	refine = () => child(['noise total: 1.0e+1; sca', 'led: -5.5e-1 rest']),
	...rest
} = {}) {
	const children = [];
	const timers = [];
	const world = await tool(['--analyser=keygen', '--keygen=/exe', '--keygen-data=/k', ...argv], {
		files,
		spawnSync: () => ({ status, stdout: refs }),
		spawn: () => {
			const made = refine();
			children.push(made);
			return made;
		},
		setTimeout: (run, ms) => {
			timers.push({ run, ms });
			return timers.length;
		},
		score: ([, layout]) => (layout.id === 'ONE' ? 3 : 2),
		...rest
	});
	return { ...world, out: world.out, err: world.err, children, timers, world };
}

test('keygen scores its built-in layouts and library layouts written as files', async () => {
	const run = await keygen();
	const world = run.world;
	assert.deepEqual(world.err, []);
	assert.deepEqual(world.out, [
		'keygen: its 2 layouts, 10 points, mean |gap| 85.000 %, max 150.000 %',
		'keygen: 10 library layouts, 50 points, mean |gap| 463.636 %, max 463.636 %'
	]);
	assert.equal(run.children.length, 50);
	assert.ok(run.children.every((c) => c.killed >= 1));
	assert.deepEqual(run.timers[0].ms, 120000);
	assert.equal(world.of('cleared').length >= 50, true);
	assert.deepEqual(world.of('run')[0], [
		'/exe',
		['run-ref', '/tmp/t1/alice.txt'],
		{ encoding: 'utf8', maxBuffer: 1 << 26 }
	]);
	assert.deepEqual(world.of('spawn')[0], [
		'/exe',
		['refine', '/tmp/t1/alice.txt', '/tmp/t1/qwerty.layout']
	]);
	const builtin = world.of('score')[0][1];
	assert.deepEqual(builtin.rows.K0, ['a', 'A', null, null]);
	assert.deepEqual(builtin.rows.K1, ["'", "'", null, null]);
	assert.deepEqual(builtin.rows.K2, ['\\', '\\', null, null]);
	assert.deepEqual(builtin.rows.K3, ['\\n', '\\n', null, null]);
	assert.deepEqual(builtin.rows.K32, [null, null, null, null]);
	assert.equal(Object.keys(builtin.rows).length, 33);
	assert.equal(digest(world.journal), 'cfdd88ea2e4814cad10d0c69');
});

test('a keygen layout file holds three rows per layer and the thumb keys', async () => {
	const layouts = () =>
		defaultLayouts().map((layout) => ({
			...layout,
			rows: {
				...Object.fromEntries(
					Array.from({ length: 33 }, (_, i) => [`K${i}`, [String.fromCharCode(65 + i), '😀']])
				),
				K1: ['ab', ['x']],
				K2: [null]
			}
		}));
	const run = await keygen({ layouts });
	const file = run.world.files.get('/tmp/t1/qwerty.layout');
	const base = 'A\0\0DE FGHIJK\nLMNOP QRSTUV\nWXYZ[ \\]^_`a\0\n';
	const shift = `😀\0\0😀😀 ${'😀'.repeat(6)}\n${'😀'.repeat(5)} ${'😀'.repeat(6)}\n${'😀'.repeat(5)} ${'😀'.repeat(5)}😀\0\n`;
	assert.equal(file, base + shift);
});

test('keygen --verbose prints one line per text', async () => {
	const run = await keygen({ argv: ['--verbose'] });
	assert.match(
		run.out[0],
		/^ {2}alice {5}ONE 2\.5000\/3\.0000 {2}TWO -4\.0000\/2\.0000 {2}qwerty -0\.5500\/2\.0000 /
	);
});

test('keygen refuses a missing tool, a bad layout source or a failed run', async () => {
	const gone = await keygen({ files: { '/k/src/layout.rs': RS } });
	assert.deepEqual(gone.err, ['verify-analyser-scores: no keygen executable at /exe']);
	const none = await keygen({
		files: { ...KEYGEN_FILES, '/k/src/layout.rs': layoutRs('T', keymap("'a'", 'e')) }
	});
	assert.deepEqual(none.err, ['verify-analyser-scores: no keygen layout in /k/src/layout.rs']);
	for (const [base, shift, count] of [
		["'a'", keymap("'A'"), 1],
		[keymap("'a'"), "'A', 'B'", 34]
	]) {
		const short = await keygen({
			files: { ...KEYGEN_FILES, '/k/src/layout.rs': layoutRs('S', base, shift) }
		});
		assert.deepEqual(short.err, [`verify-analyser-scores: keygen S: ${count} keys, expected 34`]);
	}
	const failed = await keygen({ status: 1 });
	assert.deepEqual(failed.err, ['verify-analyser-scores: keygen run-ref on alice: exit 1']);
	assert.equal(failed.world.of('rm').length, 1);
});

test('a refine that exits, errors or stays silent fails', async () => {
	const argv = 'refine /tmp/t1/alice.txt /tmp/t1/qwerty.layout';
	const exited = await keygen({ refine: () => child(['total: x'], { exit: 7 }) });
	assert.deepEqual(exited.err, [`verify-analyser-scores: keygen ${argv}: exit 7 without a score`]);
	assert.deepEqual(exited.world.of('cleared'), [[1]]);
	const spawned = await keygen({ refine: () => child([], { error: true }) });
	assert.deepEqual(spawned.err, ['verify-analyser-scores: no spawn']);
	const silent = await keygen({ refine: () => child([], { silent: true }) });
	silent.timers[0].run();
	for (let i = 0; i < 20; i++) await new Promise((resolve) => setImmediate(resolve));
	assert.deepEqual(silent.world.err, [
		`verify-analyser-scores: keygen ${argv}: no score in 120000 ms`
	]);
	assert.equal(silent.children[0].killed, 1);
});

// ---------------------------------------------------------------- carpalx

const conf = (rows) =>
	rows
		.map(
			([n, keys, fingers]) =>
				`<row ${n}>\r\n  keys    =  ${keys} \r\n  fingers = ${fingers}\r\n</row>\r\n`
		)
		.join('');
const GOOD = conf([
	[1, 'qQ 1!', '0 1'],
	[2, 'Ab \\;', '0 1']
]);
const CARPALX_FILES = {
	'/perl': '',
	'/c/bin/carpalx': '',
	'/c/etc/keyboards/qwerty.conf': GOOD,
	'/c/etc/keyboards/dvorak.conf': conf([
		[1, 'x y', '0 1'],
		[2, 'z w', '0 1']
	]),
	'/c/etc/keyboards/colemak.conf': conf([
		[1, 'x y', '0 1'],
		[2, 'z w', '0 0']
	]),
	'/c/etc/keyboards/workman.conf': conf([
		[1, 'x y z', '0 1 2'],
		[2, 'z w', '0 1']
	]),
	'/c/etc/keyboards/norman.conf': conf([[1, 'x y', '0 1']]),
	'/c/etc/keyboards/qgmlwy.conf': conf([
		[1, 'x y', '0 1'],
		[2, 'z w', '0 1'],
		[3, 'a b', '0 1']
	]),
	'/c/etc/keyboards/notes.txt': GOOD
};
const effort =
	'x\n#data effort_all=>[2.5,\n#data effort_base=>[1.5\n#data effort_penalty=>[0.5\n#data effort_path=>[0.25\n';

async function carpalx({
	files = CARPALX_FILES,
	argv = [],
	stdout = effort,
	status = 0,
	env
} = {}) {
	return tool(['--analyser=carpalx', '--perl=/perl', '--carpalx-data=/c', ...argv], {
		files,
		env,
		spawnSync: () => ({ status, stdout, stderr: 'e'.repeat(500) }),
		score: () => 3,
		parts: () => ({ base: 2, penalty: 1, path: 0 })
	});
}

test('carpalx runs on the keyboards fingered as our model', async () => {
	const world = await carpalx();
	assert.deepEqual(world.err, []);
	assert.deepEqual(world.out, [
		'carpalx: 10 points (2 of its keyboards), mean |gap| 20.000 %, max 20.000 %',
		"carpalx, per metric (ours − theirs, in the tool's unit):",
		'  score                    10 points, mean |gap| 0.5000, max 0.5000',
		'  base                     10 points, mean |gap| 0.5000, max 0.5000',
		'  penalty                  10 points, mean |gap| 0.5000, max 0.5000',
		'  path                     10 points, mean |gap| 0.2500, max 0.2500'
	]);
	assert.deepEqual(world.of('run')[0], [
		'/perl',
		[
			'/c/bin/carpalx',
			'-configfile',
			'/c/etc/carpalx.conf',
			'-action',
			'loadkeyboard,loadtriads,reporteffort,quit',
			'-corpus',
			'/tmp/t1/alice.txt',
			'-keyboard_input',
			'/c/etc/keyboards/qwerty.conf'
		],
		{ env: { HOME: '/h' }, encoding: 'utf8', maxBuffer: 1 << 26 }
	]);
	assert.deepEqual(world.of('score')[0][1], {
		id: 'qwerty.conf',
		name: 'qwerty.conf',
		rows: {
			KeyQ: ['q', 'Q', null, null],
			KeyW: ['1', '!', null, null],
			KeyA: ['a', 'A', null, null],
			KeyS: [';', null, null, null]
		},
		fingering: 'standard'
	});
	assert.equal(digest(world.journal), '5e19ccea162fbd415e89cb4e');
});

test('--carpalx-perl5lib goes in front of PERL5LIB, --verbose prints per text', async () => {
	const alone = await carpalx({ argv: ['--carpalx-perl5lib=/l', '--verbose'] });
	assert.equal(alone.of('run')[0][2].env.PERL5LIB, '/l');
	assert.equal(alone.out[0], '  alice     qwerty 2.5/3.000  dvorak 2.5/3.000');
	const both = await carpalx({
		argv: ['--carpalx-perl5lib=/l'],
		env: { PERL5LIB: '/m' }
	});
	assert.equal(both.of('run')[0][2].env.PERL5LIB, '/l:/m');
});

test('carpalx refuses a missing tool, folder, keyboard or output', async () => {
	const without = (gone) => {
		const files = { ...CARPALX_FILES };
		delete files[gone];
		return carpalx({ files });
	};
	assert.deepEqual((await without('/perl')).err, ['verify-analyser-scores: no Perl at /perl']);
	assert.deepEqual((await without('/c/bin/carpalx')).err, [
		"verify-analyser-scores: /c is not carpalx's folder (no bin/carpalx)"
	]);
	const none = await carpalx({ files: { '/perl': '', '/c/bin/carpalx': '' } });
	assert.deepEqual(none.err, [
		'verify-analyser-scores: none of the carpalx keyboards has our fingering'
	]);
	const tail = 'e'.repeat(400);
	for (const [options, code] of [
		[{ status: 9 }, 9],
		[{ stdout: 'nothing' }, 0]
	])
		assert.deepEqual((await carpalx(options)).err, [
			`verify-analyser-scores: carpalx on alice with qwerty: exit ${code}\n${tail}`
		]);
	for (const part of ['base', 'penalty', 'path']) {
		const world = await carpalx({ stdout: effort.replace(`effort_${part}`, 'x') });
		assert.deepEqual(world.err, [
			`verify-analyser-scores: carpalx on alice with qwerty: no effort_${part}`
		]);
		assert.equal(world.of('rm').length, 1);
	}
});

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
	return tool(['--analyser=dariogoetz', '--klo=/klo', '--klo-data=/d', ...argv], {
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
