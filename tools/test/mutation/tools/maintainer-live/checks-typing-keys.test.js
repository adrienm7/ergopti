// tools/test/mutation/tools/maintainer-live/checks-typing-keys.test.js

/**
 * ==============================================================================
 * MODULE: Live Checks, Real Keys
 * DESCRIPTION:
 * Win+S, Backspace word start and the key chord: what is typed, what the screen
 * and the engine must hold, and the message for each way they can differ.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { assertPass, assertVerdict, runCheck } from './lib/expect.cjs';
import { makeWorld } from './lib/world.cjs';

const BUSY = 'another driver runs';
const SKIPPED = ['win-s-open-target', 'backspace-word-start', 'key-chord-typing'];
for (const id of SKIPPED)
	test(`${id} is not executed beside another driver`, async () => {
		const { verdict, lines } = await runCheck(id, { skip: BUSY });
		assert.deepEqual({ ...verdict }, { state: 'NOT EXECUTED', detail: BUSY });
		assert.deepEqual(lines, []);
	});

const OK = [
	'[Search] no file or folder exists at that path',
	'[Search] a file name without its folder cannot be located',
	"[Search] Handed the selected path '~/win s folder' to the shell"
];

/**
 * Win+S: each press logs the next line of `answers`.
 * @param {object} [o] answers, search (Windows Search opened), slow lines.
 */
function winWorld(o = {}) {
	const answers = [...(o.answers ?? OK)];
	const searches = [...(o.searches ?? [])];
	return {
		homeIsScratch: true,
		spawn: (file, args) =>
			args.at(-1).includes('SearchHost')
				? { status: 0, stdout: searches.shift() ? 'closed\n' : '' }
				: undefined,
		script: {
			logs: o.earlier,
			type: (lines, session) => {
				const line = answers.shift();
				if (line) session.logs.push(line);
			}
		}
	};
}
const WIN_PASS =
	'Win+S reported the missing path and the bare file name, and handed the folder to the shell';

test('win-s-open-target passes when each selection gets its answer', async () => {
	await assertPass('win-s-open-target', winWorld(), WIN_PASS);
});

test('win-s-open-target closes Search, then Explorer on the folder it opened', async () => {
	const { world } = await runCheck('win-s-open-target', winWorld());
	const scripts = world.spawned.map((call) => call.args.at(-1));
	assert.equal(scripts.length, 5);
	assert.match(scripts.at(-1), /Shell\.Application/);
	assert.ok(scripts.at(-1).includes(`'${world.scratch}/win s folder'`));
	assert.match(scripts.at(-2), /SearchHost/);
});

test('win-s-open-target passes on a folder an earlier run left', async () => {
	const world = makeWorld(winWorld({ answers: [...OK, ...OK] }));
	try {
		for (const run of ['first', 'second'])
			assert.equal((await world.run('win-s-open-target')).state, 'PASS', run);
	} finally {
		world.dispose();
	}
});

test('win-s-open-target reports Windows Search taking the chord', async () => {
	await assertVerdict(
		'win-s-open-target',
		winWorld({ searches: [true, true, true] }),
		'FAIL',
		['a missing path', 'a bare file name', 'an existing folder']
			.map((name) => `${name}: Windows Search opened, the driver did not take Win+S`)
			.join('; ')
	);
});

const missing = (name, expected, logged) =>
	`${name}: no log line "${expected}" (Win+S log since the press: ${logged})`;

test('win-s-open-target names the last owners of a press with no answer', async () => {
	const noise = [1, 2, 3, 4, 5, 6, 7].map((n) => `[gestures] ${n}`);
	const answers = [...OK];
	answers[0] = null;
	const world = winWorld({ answers: [], earlier: ['[Search] before'] });
	world.script.type = (lines, session) => {
		const step = answers.shift();
		if (step) session.logs.push(step);
		else
			session.logs.push(
				'[Other] skipped',
				'[hotstring_engine] a',
				'[KeyboardShortcuts] b',
				'[MagicEditor] c',
				...noise
			);
	};
	await assertVerdict(
		'win-s-open-target',
		world,
		'FAIL',
		missing('a missing path', 'no file or folder exists at that path', noise.slice(1).join(' | '))
	);
});

test('win-s-open-target lists the capture, broker and editor lines', async () => {
	const lines = [
		'[Other] skipped',
		'[Search] s',
		'[hotstring_engine] a',
		'[KeyboardShortcuts] b',
		'[MagicEditor] c'
	];
	const world = winWorld({ answers: [] });
	let press = 0;
	world.script.type = (typed, session) => {
		if (press === 1) session.logs.push(...lines);
		else if (press === 2) session.logs.push(OK[2]);
		press += 1;
	};
	await assertVerdict(
		'win-s-open-target',
		world,
		'FAIL',
		[
			missing('a missing path', 'no file or folder exists at that path', 'none'),
			missing(
				'a bare file name',
				'a file name without its folder cannot be located',
				lines.slice(1).join(' | ')
			)
		].join('; ')
	);
});

test('win-s-open-target still closes Explorer when a step throws', async () => {
	const world = winWorld();
	world.script.run = { edit_select: new Error('edit_select: gone') };
	const made = await import('./lib/world.cjs').then((m) => m.default.makeWorld(world));
	try {
		await assert.rejects(made.run('win-s-open-target'), /edit_select: gone/);
		assert.equal(made.spawned.length, 2);
		assert.match(made.spawned[1].args.at(-1), /Shell\.Application/);
	} finally {
		made.dispose();
	}
});

const GOOD_ENGINE = ['c’est', 'c’est', 'abc★', 'c’est'];
const GOOD_DOC = ['c’est', 'c’est', 'ac★', 'c’est'];
function backspaceWorld(o = {}) {
	const docs = [...(o.docs ?? GOOD_DOC)].map((value) => `value=${value}`);
	const engines = [...(o.engines ?? GOOD_ENGINE)].map((value) => `buffer=${value}`);
	return {
		pids: o.pids,
		script: { run: { edit_value: docs, hse_buffer: engines } }
	};
}
const bsPass = (judged) => `all four typed scenarios behave as the rules say (${judged})`;

test('backspace-word-start judges the engine and the screen when alone', async () => {
	await assertPass('backspace-word-start', backspaceWorld(), bsPass('engine and screen judged'));
});

test('backspace-word-start ignores the screen beside another driver', async () => {
	await assertVerdict(
		'backspace-word-start',
		backspaceWorld({ pids: [7], docs: ['x', 'x', 'x', 'x'] }),
		'PASS',
		bsPass('engine judged; the screen is not, another driver shares the desktop')
	);
});

for (const [name, o, detail] of [
	[
		'a wrong engine buffer',
		{ engines: ['abc★', 'abc★', 'abc★', 'abc★'] },
		[
			'ab, two Backspaces, c★ expands',
			'ab, a pause of 5 s, two Backspaces, c★ expands',
			'ab, Ctrl+Backspace, c★ expands'
		]
			.map((n) => `${n}: the engine holds "abc★", expected "c’est"`)
			.join('; ')
	],
	[
		'an expansion that must not happen',
		{ engines: ['c’est', 'c’est', 'ac’est', 'c’est'] },
		'ab, one Backspace, c★ does not expand: the engine holds "ac’est", which expanded'
	],
	[
		'a wrong screen',
		{ docs: ['c’est', 'c’es', 'anything', 'c’est'] },
		'ab, a pause of 5 s, two Backspaces, c★ expands: the screen holds "c’es", expected "c’est"'
	]
])
	test(`backspace-word-start fails on ${name}`, async () => {
		await assertVerdict('backspace-word-start', backspaceWorld(o), 'FAIL', detail);
	});

const CHORD = 'Key chords read: 1 chord';
const chordWorld = (o = {}) => ({
	script: {
		logs: o.logs ?? [CHORD],
		errors: o.errors,
		run: { edit_value: `value=${o.typed ?? 'q w'}` }
	}
});

test('key-chord-typing passes when the chord is read and the order is kept', async () => {
	await assertPass(
		'key-chord-typing',
		chordWorld(),
		'the chord is read and harness typing keeps its order ("q w")'
	);
});

for (const [name, o, detail] of [
	['an unread chord', { logs: [] }, 'the driver did not read the chord of the configuration'],
	['a swallowed Space', { typed: 'qw' }, 'letter, Space, letter gave "qw" on the screen'],
	['extra text first', { typed: 'xq w' }, 'letter, Space, letter gave "xq w" on the screen'],
	['extra text after', { typed: 'q wx' }, 'letter, Space, letter gave "q wx" on the screen'],
	['another separator', { typed: 'q-w' }, 'letter, Space, letter gave "q-w" on the screen'],
	['an error', { errors: ['[ERROR] c'] }, 'the log holds an error: [ERROR] c']
])
	test(`key-chord-typing fails on ${name}`, async () => {
		await assertVerdict('key-chord-typing', chordWorld(o), 'FAIL', detail);
	});
