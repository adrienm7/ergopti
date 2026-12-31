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
const fs = require('node:fs');
const { atTheEnd, linux, planting, whenTouched } = require('../../support/native_run_world.cjs');
const { qualify, refuses, stepOf } = require('../../support/managed_http_world.cjs');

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
			() => refuses('prerequisites', { act: ({ started }) => assert.deepEqual(started, []) })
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
