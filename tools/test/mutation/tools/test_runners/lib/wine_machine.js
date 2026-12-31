// tools/test/mutation/tools/test_runners/lib/wine_machine.js

/**
 * ==============================================================================
 * MODULE: A Wine Host Whose Commands The Test Plays
 * DESCRIPTION:
 * Loads wine-host.cjs over a cache folder of the test, with commands that do to
 * the disk what Wine, curl and Xvfb do, or what the test says instead.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { EventEmitter } from 'node:events';
import fs from 'node:fs';
import path from 'node:path';

import repoPaths from '../../../../../lib/repo-paths.cjs';
import { fakeConsole, fakeProcess, load, tool } from '../../lib/load-source.js';
import { temporary } from './wine_suite.js';

const SCRIPT = tool('test', 'lib', 'wine-host.cjs');
const EXTRA =
	'\nmodule.exports = { ...module.exports, install, fetchPinned, startDisplay, prefixContents, sha256, onPath, must };';
export const VERSION = 'wine-9.0 (Ubuntu)';
const digest = (text) => createHash('sha256').update(text).digest('hex');
const PINS = {
	runtime: { asset: 'ahk.zip', version: '2.0', url: 'https://x/ahk.zip', sha256: digest('ahk') },
	curl: { asset: 'curl.zip', version: '8.1', url: 'https://x/curl.zip', sha256: digest('curl') },
	node: { asset: 'node.exe', version: '22.1', url: 'https://x/node.exe', sha256: digest('node') }
};

/** What the real programs do to the disk. */
const REAL_COMMANDS = {
	wine: (args) =>
		args[0] === '--version'
			? { stdout: `${VERSION}\n` }
			: args[0] === 'cmd'
				? { stdout: 'C:\\users\\RUNNER~1\\Temp\r\n' }
				: {},
	curl: (args) =>
		fs.writeFileSync(
			args.at(-2),
			Object.entries(PINS)
				.find(([, pin]) => pin.url === args.at(-1))[1]
				.asset.split('.')[0]
		),
	wineboot: (_, options) =>
		fs.mkdirSync(path.join(options.env.WINEPREFIX, 'drive_c', 'windows', 'system32'), {
			recursive: true
		}),
	// As cp does, it makes no folder above its target.
	cp: (args) =>
		fs.cpSync(args[1], path.join(fs.realpathSync(args[2]), path.basename(args[1])), {
			recursive: true
		})
};

/** Writes the pins of a host, by the path of the tracked file each stands for. */
function pinFiles(root) {
	const real = {
		toolchain: repoPaths.abs('updater', 'data', 'windows_release_toolchain.json'),
		pins: repoPaths.abs('tools', 'dev', 'cloud-host-pins.json')
	};
	const pinned = (name, value) => {
		fs.writeFileSync(path.join(root, name), JSON.stringify(value));
		return path.join(root, name);
	};
	return {
		[real.toolchain]: pinned('toolchain.json', { runtime: PINS.runtime }),
		[real.pins]: pinned('pins.json', {
			windows_curl: PINS.curl,
			windows_node: PINS.node
		})
	};
}

/**
 * A host with a cache folder and commands that do what the test says.
 * @param {Record<string, function(string[], object): object|void>} commands Answers by
 *   program name; the default ones do what the real programs do to the disk.
 */
export function host(
	t,
	{ commands = {}, env = {}, globals, platform = 'linux', argv = [], main = false } = {}
) {
	const root = temporary(t);
	const bin = path.join(root, 'bin');
	fs.mkdirSync(bin);
	for (const name of ['wineserver', 'Xvfb', 'unzip']) fs.writeFileSync(path.join(bin, name), '');
	const cache = path.join(root, 'cache');
	const pins = pinFiles(root);
	const calls = [];
	const killed = [];
	const displays = [];
	const completed = [];
	const spawnSync = (command, args, options) => {
		const name = path.basename(command);
		calls.push({ name, command, args, options });
		const answer = (commands[name] ?? REAL_COMMANDS[name])?.(args, options) || {};
		return { status: 0, stdout: '', stderr: '', ...answer };
	};
	const spawn = (command, args, options) => {
		const child = new EventEmitter();
		child.kill = () => killed.push(displays.indexOf(child));
		displays.push(child);
		calls.push({ name: command, args, options });
		if (commands.Xvfb) commands.Xvfb(options.stdio[3]);
		else fs.writeSync(options.stdio[3], `${displays.length + 40}\n`);
		return child;
	};
	const process_ = fakeProcess({
		platform,
		pid: process.pid,
		argv: ['node', SCRIPT, ...argv],
		env: { PATH: bin, ERGOPTI_WINE_CACHE: cache, ...env }
	});
	const console_ = fakeConsole();
	const { exports } = load(SCRIPT, {
		main,
		extra: EXTRA,
		globals,
		process: process_,
		console: console_,
		fakes: {
			fs,
			child_process: { spawn, spawnSync },
			'../../lib/repo-paths.cjs': {
				rel: repoPaths.rel,
				abs: (...parts) => pins[repoPaths.abs(...parts)] ?? assert.fail(`unexpected ${parts}`)
			},
			'./wine-kernel32.cjs': {
				FORWARDS: { One: 'k.One', Two: 'k.Two' },
				OVERRIDE: 'kernel32=n',
				completeKernel32: (file) => completed.push(file)
			}
		}
	});
	const of = (name) => calls.filter((call) => call.name === name);
	return {
		wine: exports,
		root,
		bin,
		cache,
		calls,
		of,
		killed,
		displays,
		completed,
		process: process_,
		console: console_
	};
}

/** A host whose cache is ready. */
export function readyHost(t, options) {
	const world = host(t, options);
	const prefix = path.join(world.cache, 'prefix');
	fs.mkdirSync(path.join(prefix, 'drive_c', 'windows'), { recursive: true });
	fs.mkdirSync(path.join(prefix, 'drive_c', 'users'));
	fs.writeFileSync(path.join(prefix, 'drive_c', 'windows', 'system'), 'big');
	fs.writeFileSync(path.join(prefix, 'system.reg'), 'reg');
	fs.writeFileSync(path.join(world.cache, 'ahk.zip'), 'ahk');
	fs.writeFileSync(path.join(prefix, 'prefix-contents'), `${world.wine.prefixContents(VERSION)}\n`);
	return { ...world, prefix };
}
