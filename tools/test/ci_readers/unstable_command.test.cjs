// tools/test/ci_readers/unstable_command.test.cjs

/**
 * ==============================================================================
 * MODULE: Unstable Test Detector Command Tests
 * DESCRIPTION:
 * find-unstable-tests.cjs on a planted tree: which files it reads, what it says of a count that
 * rose or fell, whose files it names first, and that its baseline only goes down.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const test = require('node:test');
const { appPath, REPO_ROOT } = require('../../lib/paths.cjs');
const path = require('node:path');
const { rel } = require('../../lib/repo-paths.cjs');
const { DETECTOR, plant } = require('./support/unstable_tree.cjs');

const driver = (name, file) =>
	path
		.relative(REPO_ROOT, appPath(name, 'tests', file))
		.split(path.sep)
		.join('/');
const WINDOWS = driver('windows', 'unit/test_a.ahk');
const LINUX = driver('linux', 'unit/test_a.lua');
const SLEEP = '	Sleep(150)\n';
// Written apart, so that this file is no finding itself.
const LISTENS = `server.listen(${80});`;
const NONE = {
	'receipt-by-name': 0,
	'short-deadline': 0,
	'wall-clock-budget': 0,
	'fixed-sleep': 0,
	'fixed-port': 0,
	'checkout-write': 0,
	'unseeded-random': 0
};

/** Runs the command on a planted tree. */
function run(tree, ...args) {
	const planted = plant(tree);
	const kept = [console.log, console.error];
	const said = [];
	try {
		console.log = console.error = (text) => said.push(text);
		const { main } = planted.load();
		return { status: main(args), said: said.join('\n'), written: planted.written() };
	} finally {
		[console.log, console.error] = kept;
		planted.restore();
	}
}
const counted = (files, counts) =>
	`Unstable test shapes in ${files} files: ${JSON.stringify({ ...NONE, ...counts })}`;

test('it reads the tests of each driver and of the tools, in each language, and nothing else', () => {
	const files = {
		[WINDOWS]: SLEEP,
		[driver('macos', 'unit/test_a.lua')]: '	os.execute("sleep 1")\n',
		[LINUX]: '	os.execute("sleep 1")\n',
		[driver('common', 'page.js')]: '	page.waitForTimeout(3);\n',
		[driver('common', 'page.mjs')]: '	page.waitForTimeout(3);\n',
		[rel('tools.test', 'test-a.cjs')]: '	page.waitForTimeout(3);\n',
		// Their sleeps are not counted, their writes are.
		[rel('tools.test', 'deep/a.cjs')]: `	page.waitForTimeout(3);\n	${LISTENS}\n`,
		// None of these is a test that varies.
		[rel('tools.test', 'find-unstable-tests.cjs')]: '	page.waitForTimeout(3);\n',
		[rel('tools.test', 'test-find-unstable-tests.cjs')]: '	page.waitForTimeout(3);\n',
		[rel('tools.test', 'notes.md')]: '	page.waitForTimeout(3);\n',
		[rel('tools.lib', 'a.cjs')]: '	page.waitForTimeout(3);\n',
		[path.posix.join(path.posix.dirname(driver('linux', '')), 'daemon.lua')]:
			'	os.execute("sleep 1")\n',
		'apps/other/a.cjs': '	page.waitForTimeout(3);\n'
	};
	const { status, said } = run({
		files,
		deleted: [driver('linux', 'unit/test_gone.lua')],
		baseline: { ...NONE, 'fixed-sleep': 6, 'fixed-port': 1 }
	});
	assert.equal(said, counted(7, { 'fixed-sleep': 6, 'fixed-port': 1 }));
	assert.equal(status, 0);
});

test('a shape the baseline does not name is allowed nowhere, and green without one', () => {
	assert.equal(run({ files: { [WINDOWS]: '\n' }, baseline: {} }).status, 0);
	assert.equal(run({ files: { [WINDOWS]: '\n' } }).status, 0);
	const { status, said } = run({ files: { [WINDOWS]: SLEEP }, baseline: {} });
	assert.equal(status, 1);
	assert.match(said, /\nfixed-sleep: 1, was 0\. Instead, wait for the event/);
});

const TWO = { [WINDOWS]: `\n${SLEEP}`, [LINUX]: '	os.execute("sleep 1")\n' };
const NAMED = {
	windows: `  ${WINDOWS}:2: Sleep(150)`,
	linux: `  ${LINUX}:1: os.execute("sleep 1")`
};

test('a count that rose is red, and names what the branch changed', () => {
	const risen = (changed) => run({ files: TWO, baseline: { 'fixed-sleep': 1 }, changed });
	const named = (changed) =>
		risen(changed)
			.said.split('\n')
			.filter((line) => line.startsWith('  '));
	const { status, said } = risen([LINUX]);
	assert.equal(status, 1);
	assert.equal(
		said,
		[
			counted(2, { 'fixed-sleep': 2 }),
			'\nfixed-sleep: 2, was 1. Instead, wait for the event the sleep hopes for, or drive the clock the code reads.',
			NAMED.linux,
			'\nA use the test needs says why on its line: « host-bound: <reason> ».'
		].join('\n')
	);
	assert.deepEqual(named([WINDOWS]), [NAMED.windows]);
	assert.deepEqual(named(['other.cjs']), [NAMED.windows, NAMED.linux], 'none of its files');
	assert.deepEqual(named([]), [NAMED.windows, NAMED.linux]);
	assert.deepEqual(named(null), [NAMED.windows, NAMED.linux], 'no known base');
});

test('the branch is read from the checkout, whatever repository a hook names', (t) => {
	const { GIT_DIR } = process.env;
	t.after(() => {
		if (GIT_DIR === undefined) delete process.env.GIT_DIR;
		else process.env.GIT_DIR = GIT_DIR;
	});
	process.env.GIT_DIR = '/elsewhere';
	const { said } = run({ files: TWO, baseline: { 'fixed-sleep': 1 }, changed: [LINUX] });
	assert.ok(!said.includes(NAMED.windows), said);
});

test('forty places are named, each cut at 160 characters', () => {
	const long = `	page.waitForTimeout(3); ${'x'.repeat(200)}`;
	const file = rel('tools.test', 'test-a.cjs');
	const { said } = run({ files: { [file]: `${long}\n`.repeat(41) }, baseline: NONE });
	const named = said.split('\n').filter((line) => line.startsWith('  '));
	assert.equal(named.length, 40);
	assert.equal(named[39], `  ${file}:40: ${long.trim().slice(0, 160)}`);
});

test('a count that fell is red too, until it is recorded', () => {
	const { status, said } = run({
		files: { [WINDOWS]: '\n' },
		baseline: { ...NONE, 'fixed-sleep': 1, 'fixed-port': 2 }
	});
	assert.equal(status, 1);
	assert.equal(
		said,
		`${counted(1, {})}\n\nfixed-sleep, fixed-port went down: run this tool with --update-baseline and commit it.`
	);
});

test('one count alone that fell is named', () => {
	const { said } = run({ files: { [WINDOWS]: '\n' }, baseline: { ...NONE, 'fixed-port': 1 } });
	assert.match(said, /\nfixed-port went down: /);
});

test('one that rose does not make up for one that fell', () => {
	const { status, said } = run({ files: { [WINDOWS]: SLEEP }, baseline: { 'fixed-port': 1 } });
	assert.equal(status, 1);
	assert.doesNotMatch(said, /went down/);
});

test('the baseline only goes down', () => {
	const text = (counts) => `${JSON.stringify({ ...NONE, ...counts }, null, '\t')}\n`;
	const update = (baseline) => run({ files: { [WINDOWS]: SLEEP }, baseline }, '--update-baseline');
	const lowered = update({ ...NONE, 'fixed-sleep': 2 });
	assert.deepEqual([lowered.status, lowered.written], [0, text({ 'fixed-sleep': 1 })]);
	assert.equal(lowered.said, counted(1, { 'fixed-sleep': 1 }));
	assert.equal(update(null).written, text({ 'fixed-sleep': 1 }), 'the first one');
	assert.throws(() => update({ 'fixed-sleep': 0 }), {
		message: 'the baseline only goes down; fixed-sleep rose'
	});
	assert.equal(run({ files: { [WINDOWS]: SLEEP }, baseline: NONE }).written, null);
});

test('one shape is listed alone, whatever the baseline', () => {
	const long = `	page.waitForTimeout(3); ${'x'.repeat(200)}`;
	const file = rel('tools.test', 'test-a.cjs');
	const tree = { files: { [file]: `\n${long}\n	${LISTENS}\n` } };
	assert.deepEqual(run(tree, '--list=fixed-sleep'), {
		status: 0,
		said: `${file}:2: ${long.trim().slice(0, 160)}`,
		written: null
	});
	assert.equal(run(tree, '--list=fixed-port').said, `${file}:3: ${LISTENS}`);
	for (const unknown of ['nope', '', 'constructor'])
		assert.throws(() => run(tree, `--list=${unknown}`), {
			message: `unknown shape ${unknown}: ${Object.keys(NONE).join(', ')}`
		});
});

test('the command leaves its verdict as its status', () => {
	const child = (tree, ...args) =>
		spawnSync(
			process.execPath,
			['--require', require.resolve('./support/unstable_tree.cjs'), DETECTOR, ...args],
			{ encoding: 'utf8', env: { ...process.env, PLANTED_TREE: JSON.stringify(tree) } }
		);
	const red = child({ files: { [WINDOWS]: SLEEP }, baseline: NONE });
	assert.equal(red.status, 1, red.stderr);
	assert.match(red.stderr, /^\nfixed-sleep: 1, was 0\./);
	const listed = child({ files: { [WINDOWS]: SLEEP } }, '--list=fixed-sleep');
	assert.deepEqual([listed.status, listed.stdout], [0, `${WINDOWS}:1: Sleep(150)\n`]);
});
