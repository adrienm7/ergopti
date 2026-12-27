// tools/test/mutation/tools/maintainer-scaffolds/nixpkgs-pin.test.cjs

/**
 * ==============================================================================
 * MODULE: Nixpkgs Pin Updater Mutation Suite
 * DESCRIPTION:
 * With a faked channel, nix command and disk: the pin and its hash are written
 * together, or nothing is written and the command fails.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const test = require('node:test');

const { TOOLS, fakeProcess, load, until } = require('../lib/load.cjs');

const RELEASE = 'https://releases.nixos.org/nixos/unstable/nixos-99.05pre1';
const PIN = path.join(TOOLS, 'build', 'nix', 'nixpkgs-pin.json');

/**
 * Runs the updater once against fakes and waits for it to end.
 * @param {{location?: string|null, metadata?: string, nixError?: Error}} [world]
 * @returns {Promise<object>} What it fetched, ran, wrote and printed.
 */
async function update({
	location = RELEASE,
	metadata = JSON.stringify({ locked: { narHash: 'sha256-abc=', rev: 'r' } }),
	nixError
} = {}) {
	const fetched = [];
	const ran = [];
	const written = [];
	const proc = fakeProcess();
	const loaded = load('maintainer/update-nixpkgs-pin.cjs', {
		process: proc,
		stubs: {
			'node:child_process': {
				execFileSync: (...args) => {
					ran.push(args);
					if (nixError) throw nixError;
					return metadata;
				}
			},
			'node:fs': { writeFileSync: (...args) => written.push(args) }
		},
		globals: {
			fetch: async (...args) => {
				fetched.push(args);
				return { headers: { get: (name) => (name === 'location' ? location : null) } };
			}
		}
	});
	await until(() => loaded.logs.length || proc.exitCode !== undefined);
	return { fetched, ran, written, proc, logs: loaded.logs, errors: loaded.errors };
}

test('the pin takes the release the channel redirects to, with its hash', async () => {
	const { fetched, ran, written, proc, logs, errors } = await update();
	const url = `${RELEASE}/nixexprs.tar.xz`;
	assert.deepEqual(fetched, [
		['https://channels.nixos.org/nixos-unstable', { redirect: 'manual' }]
	]);
	assert.deepEqual(ran, [
		[
			'nix',
			[
				'--extra-experimental-features',
				'nix-command flakes',
				'flake',
				'metadata',
				url,
				'--json',
				'--no-write-lock-file'
			],
			{ encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit'] }
		]
	]);
	assert.deepEqual(written, [[PIN, `{\n\t"url": "${url}",\n\t"narHash": "sha256-abc="\n}\n`]]);
	assert.deepEqual(logs, [[`nixpkgs pin: ${url}`]]);
	assert.deepEqual(errors, []);
	assert.equal(proc.exitCode, undefined);
});

test('a channel that names no release writes nothing and fails', async () => {
	const { ran, written, proc, errors } = await update({ location: null });
	assert.deepEqual([ran, written], [[], []]);
	assert.equal(proc.exitCode, 1);
	assert.equal(errors[0][0].message, 'https://channels.nixos.org/nixos-unstable names no release');
});

test('a failing nix command leaves the pin as it was', async () => {
	const nixError = new Error('nix: not found');
	const { written, proc, logs, errors } = await update({ nixError });
	assert.deepEqual([written, logs], [[], []]);
	assert.equal(proc.exitCode, 1);
	assert.deepEqual(errors, [[nixError]]);
});

test('metadata without a hash never leaves a pin without its hash', async () => {
	for (const locked of [{}, { narHash: '' }]) {
		const { written, proc, errors } = await update({ metadata: JSON.stringify({ locked }) });
		assert.deepEqual(written, []);
		assert.equal(proc.exitCode, 1);
		assert.match(errors[0][0].message, /narHash/);
	}
});
