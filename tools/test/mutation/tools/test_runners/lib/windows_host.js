// tools/test/mutation/tools/test_runners/lib/windows_host.js

/**
 * ==============================================================================
 * MODULE: A Windows Whose Processes The Test Plays
 * DESCRIPTION:
 * Loads windows-owned-runtime.cjs without Windows, and reads the parameters its
 * PowerShell scripts declare, so that what they are given is held against them.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { EventEmitter } from 'node:events';
import fs from 'node:fs';
import path from 'node:path';
import { fakeProcess, load, tool } from '../../lib/load-source.js';
import { temporary } from './wine_suite.js';

const SCRIPT = tool('test', 'lib', 'windows-owned-runtime.cjs');
const EXTRA =
	'\nmodule.exports = { ...module.exports, runPowerShellFile, lastJsonLine, prepareVendor, powerShellCommandLine };';
export const VENDOR = [
	'ergopti_route_plan.ps1',
	'ergopti_network_routes.ps1',
	'ergopti_windows_proxy_config.ps1',
	'ergopti_native_proxy_ex.ps1',
	'ergopti_network_pac.ps1'
];

export const digest = (bytes) => createHash('sha256').update(bytes).digest('hex');
export const digestOf = (file) => digest(fs.readFileSync(file));

/** The parameters a script declares: name to whether it is mandatory. */
export function declared(file) {
	const source = fs.readFileSync(file, 'utf8');
	const block = /^param\(([\s\S]*?)^\)/m.exec(source)[1];
	return new Map(
		[...block.matchAll(/^\t(.*)\$(\w+)\b[^$]*$/gm)].map(([, before, name]) => [
			name,
			before.includes('Mandatory')
		])
	);
}

/** Name and value of each argument, refused unless the script takes exactly these. */
export function named(args, file) {
	const pairs = {};
	for (let at = 0; at < args.length; at += 2) {
		assert.match(args[at], /^-\w+$/);
		assert.ok(!(args[at] in pairs), `${args[at]} twice`);
		pairs[args[at].slice(1)] = args[at + 1];
	}
	if (!file) return pairs;
	const known = declared(file);
	for (const name of Object.keys(pairs)) assert.ok(known.has(name), `${name} is declared`);
	for (const [name, mandatory] of known) assert.ok(!mandatory || name in pairs, `${name} is given`);
	return pairs;
}

/** A network whose free port is always the same one. */
const onePort = {
	createServer() {
		const server = new EventEmitter();
		server.listen = (port, address, ready) => {
			assert.deepEqual([port, address], [0, '127.0.0.1']);
			ready();
		};
		server.address = () => ({ port: 4567 });
		server.close = (done) => done();
		return server;
	}
};

/** Loads the runtime on a Windows whose processes the test plays. */
export function windows(
	t,
	{ answer = () => ({}), env = {}, source, spawned = () => {}, removes = () => {} } = {}
) {
	const root = temporary(t);
	const local = path.join(root, 'local');
	const vendor = path.join(root, 'vendor-source');
	fs.mkdirSync(local);
	fs.mkdirSync(vendor);
	for (const name of [...VENDOR, 'ergopti_network_pac.exe', 'ergopti_network_pac.json'])
		fs.writeFileSync(path.join(vendor, name), `the ${name}`);
	const calls = [];
	const hosts = [];
	const doubles = [];
	const { exports } = load(SCRIPT, {
		extra: EXTRA,
		process: fakeProcess({
			pid: 321,
			env: { SystemRoot: '/win', LOCALAPPDATA: local, KEPT: '1', ...env }
		}),
		fakes: {
			fs: {
				...fs,
				rmSync(...given) {
					removes(...given);
					fs.rmSync(...given);
				},
				copyFileSync: (from, to) =>
					fs.copyFileSync(
						from.includes(`${path.sep}vendor${path.sep}ergopti`) && !from.startsWith(root)
							? path.join(vendor, path.basename(from))
							: from,
						to
					)
			},
			child_process: {
				spawnSync(command, args, options) {
					calls.push({ command, args, options });
					return { status: 0, stdout: '', stderr: '', ...answer(args, options) };
				},
				spawn(command, args, options) {
					const child = new EventEmitter();
					hosts.push({ command, args, options, child });
					spawned(hosts.at(-1));
					return child;
				}
			},
			'node:net': onePort,
			'./app-dirs.cjs': {
				data: { runtime: { windows: { managed_ollama_folder_name: 'managed' } } }
			},
			'./script-assembly.cjs': {
				copyAssemblies: (...given) => doubles.push(given),
				buildDouble: (name, patch, directory) =>
					doubles.push([name, source === undefined ? null : patch(source), directory])
			}
		}
	});
	return { runtime: exports, root, local, calls, hosts, doubles };
}
