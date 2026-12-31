// tools/test/test_macos_runtime_pins.cjs

/**
 * ==============================================================================
 * MODULE: The Pins And The Last Check Of The AI Runtimes
 * DESCRIPTION:
 * Reads the shipped uv-release.sh and managed-python-release.sh the way the
 * installers do, for each processor, and runs ensure-ollama-deps.sh, which only
 * looks at the runtime it is given.
 *
 * ROOT CAUSE ENCODED: the installers' tests bring pins of their own. A pin lost
 * from the shipped files would leave an address or a digest empty, and an empty
 * digest is what every download would then be compared with.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { bashExecutable } = require('../lib/host/git-bash.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { quote, runScenarios } = require('./lib/macos_script_host.cjs');
const { ENGINE, installerOn } = require('./lib/macos_uv_host.cjs');

if (process.platform === 'win32') {
	console.log('[SKIP] The runtime installers are macOS shell scripts; not run on Windows.');
	process.exit(0);
}

const RELEASE = fs.readFileSync(
	repoPaths.abs('ergoptia.shared', 'ai/data/managed_python_release.json'),
	'utf8'
);
const PYTHON_NAMES = ['UV_RELEASE', 'REQUEST', 'URL', 'SHA256', 'CACHE_BASENAME'];

/** Sources a file under the installers' strict options and prints some of its names. */
function read(host, file, names, extra) {
	const wanted = names.map((name) => `"$${name}"`).join(' ');
	const run = host.run(
		bashExecutable(),
		['-c', `set -eu\n. ${quote(file)} || exit $?\nprintf '%s\\n' ${wanted}`],
		extra
	);
	return { ...run, values: run.stdout.split('\n').slice(0, -1) };
}

runScenarios('runtime pins', [
	[
		'uv is pinned by version, address and digest for both processors',
		(host) => {
			const names = ['UV_RELEASE_VERSION'].concat(
				['ARM64', 'X86_64'].flatMap((arch) => [`UV_WHEEL_${arch}_URL`, `UV_WHEEL_${arch}_SHA256`])
			);
			const { status, stderr, values } = read(host, path.join(ENGINE, 'uv-release.sh'), names);
			assert.equal(status, 0, stderr);
			const [version, armAddress, armDigest, intelAddress, intelDigest] = values;
			assert.match(version, /^\d+\.\d+\.\d+$/);
			for (const [address, digest, arch] of [
				[armAddress, armDigest, 'arm64'],
				[intelAddress, intelDigest, 'x86_64']
			]) {
				assert.ok(address.startsWith('https://files.pythonhosted.org/'), address);
				assert.ok(address.includes(`/uv-${version}-`) && address.endsWith(`_${arch}.whl`), address);
				assert.match(digest, /^[0-9a-f]{64}$/);
			}
			assert.notEqual(armDigest, intelDigest);
		}
	],
	[
		'Python is pinned for the processor that asks, and for no other',
		(host) => {
			const mac = installerOn(host, 'managed-python-release.sh', ['uv-release.sh']);
			const names = [...PYTHON_NAMES, 'DOWNLOADS_BASENAME'].map((name) => `MANAGED_PYTHON_${name}`);
			const pins = (extra) => read(host, mac.file, names, extra);
			const arm = pins({ ERGOPTI_NATIVE_ARCH: 'arm64' });
			const intel = pins({ ERGOPTI_NATIVE_ARCH: 'x86_64' });
			for (const [{ status, stderr, values }, arch] of [
				[arm, 'aarch64'],
				[intel, 'x86_64']
			]) {
				assert.equal(status, 0, stderr);
				const [uv, request, address, digest, cached, downloads] = values;
				assert.ok(
					RELEASE.includes(uv) && RELEASE.includes(digest),
					'the shared release names both'
				);
				assert.match(digest, /^[0-9a-f]{64}$/);
				assert.match(request, new RegExp(`^cpython-3\\.11\\.\\d+-macos-${arch}-none$`));
				assert.match(address, new RegExp(`^https://[\\w.]+/.*-${arch}-apple-darwin-`));
				assert.ok(cached.startsWith(digest.slice(0, 9)) && cached.includes(arch), cached);
				assert.equal(downloads, 'managed-python-downloads.json');
				assert.ok(fs.existsSync(path.join(ENGINE, downloads)));
			}
			assert.deepEqual(pins().values, arm.values, 'run by hand, the machine answers');
			const other = pins({ ERGOPTI_NATIVE_ARCH: 'i386' });
			assert.equal(other.status, 78);
			assert.deepEqual(other.values, []);
			const started = host.run(bashExecutable(), [mac.file], { ERGOPTI_NATIVE_ARCH: 'i386' });
			assert.equal(started.status, 78, 'started by itself, it says no as well');
			// Beside no shared tree, the names of the hosts are missing.
			const alone = host.write('alone/pins.sh', fs.readFileSync(mac.file));
			assert.equal(read(host, alone, names, { ERGOPTI_NATIVE_ARCH: 'arm64' }).status, 78);
		}
	],
	[
		'the Ollama check accepts a runtime that can start, and downloads nothing',
		(host) => {
			const script = path.join(ENGINE, 'ensure-ollama-deps.sh');
			const good = host.write('runtime/ollama', '#!/bin/sh\n', 0o755);
			const closed = host.write('runtime/closed', '');
			const check = (args, extra) => host.run(bashExecutable(), [script, ...args], extra);
			const named = (target) => ({ ERGOPTI_BOOTSTRAP_OLLAMA_RESOLVED_BIN: target });
			for (const run of [check([good]), check([], named(good)), check([good], named(closed))])
				assert.deepEqual([run.status, run.stdout, run.stderr], [0, '', '']);
			const none = check([]);
			assert.equal(none.status, 64);
			assert.equal(
				none.stderr,
				'[OLLAMA-DEPS] ERROR: No resolved Ollama executable; this script never downloads one.\n'
			);
			const unheard = host.run(bashExecutable(), [
				'-c',
				'exec "$0" "$1" 2>&-',
				'/bin/bash',
				script
			]);
			assert.equal(unheard.status, 1, 'it stops on what it cannot say');
			for (const target of [closed, '/nowhere/ollama']) {
				const refused = check([target]);
				assert.equal(refused.status, 1);
				assert.match(refused.stderr, /resolved Ollama executable is no longer executable\./);
			}
		}
	]
]);
