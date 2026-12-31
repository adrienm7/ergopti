// tools/test/mutation/tools/build/linux-package-version.test.js

/**
 * ==============================================================================
 * MODULE: Linux Package Version Projection Unit Tests
 * DESCRIPTION:
 * The command line of linux-package-version.cjs with a fake build stamp reader:
 * the refusals, the fallback to the source package and the projection per
 * package format.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import harness from './lib/linux-release-harness.cjs';
import { createRequire } from 'node:module';
import repoPaths from '../../../../lib/repo-paths.cjs';

const { BUILD, load } = harness;
const require = createRequire(import.meta.url);

const { bashExecutable } = require(repoPaths.abs('tools.lib', 'host/git-bash.cjs'));
const USAGE =
	'[package-version] ERROR: usage: linux-package-version.cjs deb|rpm|appimage|flatpak <copied shared tree> <source package.json>';

/**
 * Runs the script once.
 * @param {string[]} argv Arguments.
 * @param {{stamp?: object, source?: unknown}} [world] The stamp reader's result
 *   and the version the source package declares.
 */
function run(argv, { stamp = { status: 0, stdout: '', stderr: '' }, source } = {}) {
	const spawned = [];
	const read = [];
	const result = load('linux/linux-package-version.cjs', {
		argv,
		fakes: {
			'node:child_process': {
				spawnSync: (...args) => (spawned.push(args), stamp)
			},
			'node:fs': {
				...fs,
				readFileSync: (file, encoding) => {
					read.push([file, encoding]);
					return JSON.stringify({ version: source });
				}
			}
		}
	});
	return { ...result, spawned, read };
}

/** A stamp reader that answers one version. */
const stamped = (version) => ({ status: 0, stdout: `${version}\n`, stderr: '' });

test('the usage is refused for a wrong count or format, before any read', () => {
	for (const argv of [[], ['deb', 'x'], ['deb', 'x', 'y', 'z'], ['exe', 'x', 'y']]) {
		const got = run(argv);
		assert.deepEqual(got.err, [USAGE], JSON.stringify(argv));
		assert.equal(got.proc.exitCode, 1);
		assert.equal(got.stdout(), '');
		assert.equal(got.spawned.length, 0);
	}
});

test('each admitted format projects the stamped prerelease its own way', () => {
	const expected = {
		deb: '1.2.0~dev.3',
		rpm: '1.2.0~dev.3',
		appimage: '1.2.0-dev.3',
		flatpak: '1.2.0-dev.3'
	};
	for (const [format, projected] of Object.entries(expected)) {
		const got = run([format, '/shared', '/src/package.json'], { stamp: stamped('1.2.0-dev.3') });
		assert.equal(got.stdout(), `${projected}\n`);
		assert.deepEqual(got.err, [
			`[package-version] ${format}: 1.2.0-dev.3 from copied release stamp -> ${projected}`
		]);
		assert.equal(got.proc.exitCode, undefined);
		assert.equal(got.read.length, 0);
	}
});

test('the stamp is read through the stamp writer of the build directory', () => {
	const got = run(['deb', '/copied/shared', 'p.json'], { stamp: stamped('1.2.3') });
	assert.deepEqual(got.spawned, [
		[
			bashExecutable(),
			[path.join(BUILD, 'release/write_build_stamp.sh'), 'read-version', '/copied/shared'],
			{ encoding: 'utf8' }
		]
	]);
});

test('an unstamped tree takes the source package version', () => {
	const got = run(['rpm', '/shared', '/src/package.json'], {
		stamp: { status: 0, stdout: '  \n', stderr: '' },
		source: '2.0.0-dev.1'
	});
	assert.equal(got.stdout(), '2.0.0~dev.1\n');
	assert.deepEqual(got.read, [['/src/package.json', 'utf8']]);
	assert.deepEqual(got.err, [
		'[package-version] rpm: 2.0.0-dev.1 from source-validation package /src/package.json -> 2.0.0~dev.1'
	]);
});

test('a refused stamp reader fails with its own reason', () => {
	const spawnFailure = run(['deb', 's', 'p'], {
		stamp: { error: new Error('no bash'), status: null }
	});
	assert.deepEqual(spawnFailure.err, [
		'[package-version] ERROR: copied build stamp refused: no bash'
	]);
	const erroredButZero = run(['deb', 's', 'p'], {
		stamp: { error: new Error('cut'), status: 0, stdout: '1.2.3', stderr: '' }
	});
	assert.deepEqual(erroredButZero.err, [
		'[package-version] ERROR: copied build stamp refused: cut'
	]);
	const status = run(['deb', 's', 'p'], {
		stamp: { status: 1, stdout: '1.2.3', stderr: '  no stamp \n' }
	});
	assert.deepEqual(status.err, ['[package-version] ERROR: copied build stamp refused: no stamp']);
	assert.equal(status.proc.exitCode, 1);
	assert.equal(status.stdout(), '');
});

test('a version no channel owns, or that is not a string, is refused', () => {
	const stamp = run(['deb', 's', 'p'], { stamp: stamped('1.2.3+build') });
	assert.deepEqual(stamp.err, [
		'[package-version] ERROR: copied release stamp has no admitted release version: "1.2.3+build"'
	]);
	assert.equal(stamp.stdout(), '');
	for (const source of [['1.2.3'], 'nonsense']) {
		const got = run(['appimage', 's', 'pkg.json'], { source });
		assert.deepEqual(got.err, [
			`[package-version] ERROR: source-validation package pkg.json has no admitted release version: ${JSON.stringify(source)}`
		]);
		assert.equal(got.stdout(), '');
	}
});
