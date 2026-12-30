// tools/test/mutation/tools/test_runners/wine_boot.test.js

/**
 * ==============================================================================
 * MODULE: The Real Driver Started Under Wine
 * DESCRIPTION:
 * Which user states are started, what each start is given, and that a start
 * without its receipt, its second graph or a clean log is never « starts ».
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { fakeConsole, load, tool } from '../lib/load-source.js';
import { hostPath, temporary } from './lib/wine_suite.js';

const SCRIPT = tool('test', 'lib', 'wine-boot.cjs');
const AI_OFF = '[llm]\nenabled = false\nagent_mode = "off"\n';

/**
 * Starts every state on desktops whose driver behaves as told.
 * @param {function(object): object|void} plays Given the start, answers what differs
 *   from a good one: status, stopped, output, ready, graph or log.
 */
async function booted(t, plays = () => ({}), desktops = 1) {
	const root = temporary(t);
	const driver = path.join(root, 'driver');
	fs.mkdirSync(path.join(driver, '_generated'), { recursive: true });
	fs.writeFileSync(path.join(driver, '_generated', 'config_template.toml'), 'shipped = true\n');
	const session = { root, desktops: Array.from({ length: desktops }, (_, index) => ({ index })) };
	const starts = [];
	const registry = [];
	const closed = [];
	const personal = [];
	const console_ = fakeConsole();
	const { exports } = load(SCRIPT, {
		console: console_,
		fakes: {
			fs,
			'./ahk-startup-fixture.cjs': {
				createStartupCodeFixture(folder, source, options) {
					assert.deepEqual([source, options], [driver, { ownShared: true }]);
					const windows = path.join(folder, 'windows');
					fs.mkdirSync(windows, { recursive: true });
					return { windows, close: () => closed.push(folder) };
				},
				prepareStartupPersonalInclude: (...given) => personal.push(given)
			},
			'./app-dirs.cjs': {
				segments: (...asked) => (assert.deepEqual(asked, ['logs.windows', 'windows']), ['logs'])
			},
			'./wine-host.cjs': {
				windowsPath: (file) => `Z:${file.replaceAll('/', '\\')}`,
				addRegistryValue: (desktop, value) => registry.push([desktop.index, value])
			}
		}
	});
	const failures = await exports.bootDriver(session, driver, async (desktop, args, options) => {
		const data = hostPath(options.env.LOCALAPPDATA);
		const config = path.join(data, 'config', 'autohotkey', 'config.toml');
		const start = {
			desktop: desktop.index,
			args,
			options,
			data,
			config: fs.existsSync(config) ? fs.readFileSync(config, 'utf8') : null,
			wrapper: fs.readFileSync(path.join(options.cwd, args[0]), 'utf8'),
			receiptBefore: fs.existsSync(path.join(data, 'ready.json'))
		};
		start.boot = starts.filter((other) => other.data === data).length + 1;
		starts.push(start);
		const { ready = true, graph = true, log = '', ...ended } = plays(start) ?? {};
		if (ready) fs.writeFileSync(path.join(data, 'ready.json'), '{}');
		if (graph) {
			const folder = path.join(options.cwd, '_generated', 'ai_off', 'ai');
			fs.mkdirSync(folder, { recursive: true });
			if (graph !== 'its folder') fs.writeFileSync(path.join(folder, 'graph.ahk'), '');
		}
		if (log) {
			fs.mkdirSync(path.join(data, 'logs'), { recursive: true });
			for (const [name, text] of Object.entries(log))
				fs.writeFileSync(path.join(data, 'logs', name), text);
		}
		return { status: 0, stopped: null, output: '', ...ended };
	});
	return { failures, starts, registry, closed, personal, root, said: console_.out };
}

const isAiOff = ({ config }) => config === AI_OFF;

test('the driver starts without settings, with the shipped ones, and twice without the AI', async (t) => {
	const { failures, starts, registry, closed, personal, root, said } = await booted(t);
	assert.deepEqual(failures, []);
	assert.deepEqual(
		starts.map(({ config, boot }) => [config, boot]),
		[
			[null, 1],
			['shipped = true\n', 1],
			[AI_OFF, 1],
			[AI_OFF, 2]
		]
	);
	for (const { args, options, data, wrapper, receiptBefore } of starts) {
		assert.deepEqual(args, ['.ergopti_startup_wine.ahk']);
		assert.deepEqual(options, {
			cwd: path.join(path.dirname(data), 'code', 'windows'),
			env: {
				LOCALAPPDATA: `Z:${data.replaceAll('/', '\\')}`,
				ERGOPTI_STARTUP_SMOKE_DIR: `Z:${data.replaceAll('/', '\\')}`,
				ERGOPTI_STARTUP_SMOKE_NONCE: 'b'.repeat(32)
			},
			stallMs: 60000
		});
		assert.match(path.relative(root, data), /^boot-\w+[\\/]data$/);
		assert.equal(receiptBefore, false, 'the receipt of a start is never the one before');
		assert.match(wrapper, /^\uFEFF#Requires AutoHotkey v2\.0\+\nOnError\(_WineBoot_End\)\n/);
		assert.match(wrapper, /^#Include \w+\.ahk$/m);
		assert.match(wrapper, /DllCall\("ExitProcess", "UInt", 3\)/);
	}
	assert.equal(registry.length, 1);
	const engine = 'HKLM\\SOFTWARE\\Microsoft\\PowerShell\\3\\PowerShellEngine';
	assert.deepEqual(registry[0], [0, [engine, '/v', 'PowerShellVersion', '/d', '5.1.19041.1']]);
	assert.equal(closed.length, 3);
	assert.deepEqual(
		personal.map(([code, config]) => [
			path.basename(code),
			hostPath(config).endsWith('/data/config')
		]),
		Array(3).fill(['windows', true])
	);
	assert.deepEqual(fs.readdirSync(root), ['driver'], 'nothing of a start is left');
	assert.deepEqual(
		said.map((line) => line.replace(/\d+\.\d s/, 'N s')),
		['no configuration', 'the default configuration', 'the AI off'].map(
			(name) => `  starts: the driver with ${name} (N s)`
		)
	);
});

test('each desktop with a state to start is prepared, and no other', async (t) => {
	const { registry, starts } = await booted(t, () => ({}), 4);
	assert.deepEqual(
		registry.map(([index]) => index),
		[0, 1, 2]
	);
	assert.deepEqual([...new Set(starts.map(({ desktop }) => desktop))].sort(), [0, 1, 2]);
});

test('a start without its receipt is a failure of its state only', async (t) => {
	const { failures, said, closed } = await booted(t, ({ config }) => ({ ready: config !== null }));
	assert.deepEqual(failures, [
		{ file: 'the driver with no configuration', output: 'it ended without its ready receipt:\n' }
	]);
	assert.match(said[0], /^ {2}DOES NOT START: the driver with no configuration \(\d+\.\d s\)$/);
	assert.equal(closed.length, 3, 'its code is let go all the same');
});

test('the second start is judged, and said to be the second', async (t) => {
	const { failures } = await booted(t, (start) =>
		isAiOff(start) && start.boot === 2 ? { status: 7, output: ' died ' } : {}
	);
	assert.deepEqual(failures, [
		{ file: 'the driver with the AI off', output: 'boot 2: it exited 7.\ndied\n' }
	]);
});

test('a second start on the same graph would prove nothing', async (t) => {
	const { failures, starts } = await booted(t, () => ({ graph: false }));
	assert.deepEqual(failures, [
		{
			file: 'the driver with the AI off',
			output: 'its first boot did not prepare the graph without the AI'
		}
	]);
	assert.equal(starts.length, 3, 'only the state with two starts needs the graph');
	const empty = await booted(t, () => ({ graph: 'its folder' }));
	assert.equal(empty.failures.length, 1, 'a folder without the graph is none');
});

test('an error of the log fails the start; the copy of the errors is not read twice', async (t) => {
	const { failures } = await booted(t, ({ config }) =>
		config === null
			? {
					log: {
						'main.log': '[INFO] a\n[ERROR] broken\r\n[INFO] b',
						'main_2.log': '[ERROR] again',
						'errors_main.log': '[ERROR] copied',
						'notes.txt': '[ERROR] no log'
					}
				}
			: {}
	);
	assert.deepEqual(failures, [
		{
			file: 'the driver with no configuration',
			output: 'it logged 2 error(s):\n[ERROR] broken\n[ERROR] again'
		}
	]);
});

test('a start is told with the seconds it took', async (t) => {
	let now = 0;
	t.mock.method(Date, 'now', () => (now += 1250));
	const { said } = await booted(t);
	assert.ok(
		said.every((line) => line.endsWith(' (1.3 s)')),
		said.join()
	);
});

test('only what Wine lacks is forgiven, and twelve lines are shown', () => {
	const { exports } = load(SCRIPT, { fakes: { fs, './wine-host.cjs': {} } });
	const { bootProblem, foreignErrors } = exports;
	const good = { status: 0, stopped: null, output: '' };
	const lines = Array.from({ length: 14 }, (_, at) => `[FATAL] ${at}`);
	assert.equal(
		bootProblem(good, true, lines.join('\n')),
		`it logged 14 error(s):\n${lines.slice(0, 12).join('\n')}`
	);
	assert.equal(
		bootProblem({ ...good, stopped: 'stall' }, true, `\n${lines.join('\r\n')}\n`),
		`it did not end in 60 s, maybe behind a window:\n${lines.slice(-12).join('\n')}`
	);
	assert.equal(
		bootProblem({ ...good, status: 2 }, true, lines.join('\n')),
		`it exited 2.\n\n${lines.slice(-12).join('\n')}`
	);
	assert.equal(
		bootProblem(good, false, lines.join('\n')),
		`it ended without its ready receipt:\n${lines.slice(-12).join('\n')}`
	);
	const window =
		"[ErrorDialog] Startup smoke run: the error window for 'TrayMenuStyle' is not opened.";
	const other = "[ErrorDialog] Startup smoke run: the error window for 'Menu' is not opened.";
	assert.deepEqual(foreignErrors([window, other, '[WARN] x'].join('\n')), [other]);
});
