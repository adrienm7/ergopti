// tools/test/outside_lots/releases/runs/managed_http_instants.test.cjs

/**
 * ==============================================================================
 * MODULE: Managed HTTP Run Instants Test
 * DESCRIPTION:
 * What moves between two steps of the native run of the HTTP client: a curl that
 * changes as it is copied, a time that ends between two programs, and a program whose
 * output could not be closed, for which a stop must still be heard.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const {
	ROOT,
	atTheEnd,
	linux,
	planting,
	repo,
	whenTouched
} = require('../../support/native_run_world.cjs');
const {
	HEAD,
	digestOf,
	qualify,
	refuses,
	stepOf
} = require('../../support/managed_http_world.cjs');

const EVIDENCE = require.resolve('../../../linux-managed-http-evidence.cjs');
const CLIENT = path.join(ROOT, repo('{ergoptia.linux}/core/network/adapters/curl_http_client.lua'));

linux('a curl that changes as it is copied, or a copy that does, is never started', async () => {
	const seen = {};
	for (const changed of [({ modern }) => modern, (_world, copy) => copy]) {
		await whenTouched(
			'writeFileSync',
			(place) => {
				const copy = /ergopti-managed-native-[^/]+\/bin\/curl$/.test(place);
				if (copy) seen.copy = place;
				return copy;
			},
			(time) => time === 1 && fs.appendFileSync(changed(seen.world, seen.copy), 'more'),
			() =>
				refuses('prerequisites', {
					prepare: (world) => void (seen.world = world),
					act: ({ started }) => assert.deepEqual(started, [])
				})
		);
	}
});

linux('a file planted where a copy goes is not taken for it', async () => {
	for (const name of ['build-owner/.+\\.py', 'bin/curl']) {
		const copy = new RegExp(`ergopti-managed-native-[^/]+/${name}$`);
		await planting(
			(place) => copy.test(place),
			() =>
				refuses('prerequisites', {
					act({ started, at }) {
						assert.deepEqual(started, []);
						if (name === 'bin/curl') assert.equal(fs.readFileSync(at(name), 'utf8'), 'planted');
					}
				})
		);
	}
});

linux('a time that ends between two programs prepares nothing for the second', () => {
	const seen = {};
	return atTheEnd((late) =>
		whenTouched(
			'lstatSync',
			(place) => place === seen.world?.libraries,
			() => late(1800000000000n),
			() =>
				refuses('prerequisites', {
					prepare(world) {
						seen.world = world;
						world.environment.ERGOPTI_MANAGED_NATIVE_LEGACY_LIBRARY_PATH = world.libraries;
					},
					act({ started, at }) {
						assert.deepEqual(started.map(stepOf), ['modern']);
						assert.equal(fs.existsSync(at('01.owner')), true);
						assert.equal(fs.existsSync(at('02.owner')), false);
					}
				})
		)
	);
});

linux('a stop is still heard while a program is held', async () => {
	const { closeSync } = fs;
	const seen = {};
	const { status } = await qualify(
		{
			held: true,
			changes: {
				modern(phase) {
					const [, sink] = phase.stdio;
					fs.closeSync = (descriptor) => {
						closeSync(descriptor);
						if (descriptor !== sink) return;
						fs.closeSync = closeSync;
						seen.uncertain = true;
						throw new Error('EIO');
					};
				}
			}
		},
		({ started }) => {
			assert.equal(seen.uncertain, true);
			assert.deepEqual(started.map(stepOf), ['modern']);
			for (const name of ['SIGTERM', 'SIGINT'])
				assert.ok(process.listeners(name).some((one) => one.name === 'cancel'));
		}
	);
	assert.equal(status, 1);
});

/** What a green run prints for this client. */
const printed = (client) =>
	[
		...[
			['retained output', 18],
			['public transport', 31]
		].map(
			([group, count]) =>
				`[OK] Linux managed HTTP ${group}: ${count} actual native controls passed; 0 skipped.\n`
		),
		`Linux managed HTTP source: ${HEAD}; inventory ${'2'.repeat(64)}; native ${digestOf(client)}.\n`
	].join('');

linux('the client a count is of is read whole up to its bound, and no further', () => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-client-bound-'));
	const [client, preload, log] = ['client.lua', 'preload.cjs', 'log'].map((name) =>
		path.join(folder, name)
	);
	const support = require.resolve('../../support/native_run_world.cjs');
	const [real, big] = [CLIENT, client].map((place) => JSON.stringify(place));
	const bound = 8 * 1024 * 1024;
	try {
		// The command reads another client in place of the driver's own.
		fs.writeFileSync(
			preload,
			`require(${JSON.stringify(support)}).movedPlaces((name) => (name === ${real} ? ${big} : name));\n`
		);
		for (const [size, wanted] of [
			[bound, [0, '18\n']],
			[bound + 1, [1, '']]
		]) {
			fs.writeFileSync(client, '');
			fs.truncateSync(client, size);
			fs.writeFileSync(log, printed(client));
			const { status, stdout } = spawnSync(
				process.execPath,
				['--require', preload, EVIDENCE, '--count', 'output', log, HEAD],
				{ encoding: 'utf8' }
			);
			assert.deepEqual([status, stdout], wanted);
		}
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
});
