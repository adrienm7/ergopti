// tools/test/mutation/tools/maintainer-live/config.test.js

/**
 * ==============================================================================
 * MODULE: Live Check Configuration Reading
 * DESCRIPTION:
 * The driver's configuration as dotted keys, alone and over the defaults it
 * ships with, and what changed between two moments.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import worldModule from './lib/world.cjs';

const { makeWorld } = worldModule;
const plain = (value) => JSON.parse(JSON.stringify(value));
const session = (text) => ({ configText: () => text });
const inWorld = (body) => () => {
	const world = makeWorld();
	try {
		body(world.config);
	} finally {
		world.dispose();
	}
};

test(
	'tables flatten to dotted keys, arrays and scalars stay values',
	inWorld((config) => {
		assert.deepEqual(plain(config.configSnapshot(session('a = 1\n[b.c]\nd = [1, 2]\ne = "x"\n'))), {
			a: '1',
			'b.c.d': '[1,2]',
			'b.c.e': '"x"'
		});
		assert.deepEqual(plain(config.configSnapshot(session(''))), {});
	})
);

test(
	'the stored keys act over the shipped defaults',
	inWorld((config) => {
		const defaults = config.effectiveConfig(session(''));
		assert.ok(Object.keys(defaults).length > 20);
		const [key] = Object.keys(defaults);
		const stored = config.effectiveConfig(session(`${key} = "zz"\nzz_new = 1\n`));
		assert.equal(stored[key], '"zz"');
		assert.equal(stored.zz_new, '1');
		assert.equal(Object.keys(stored).length, Object.keys(defaults).length + 1);
	})
);

test(
	'only the keys whose value differs are listed, sorted',
	inWorld((config) => {
		assert.deepEqual(
			plain(config.diffSnapshots({ c: '1', a: '1', s: 'x' }, { c: '2', b: '3', s: 'x' })),
			[
				{ key: 'a', before: '1' },
				{ key: 'b', after: '3' },
				{ key: 'c', before: '1', after: '2' }
			]
		);
		assert.equal(config.diffSnapshots({ a: '1' }, { a: '1' }).length, 0);
	})
);
