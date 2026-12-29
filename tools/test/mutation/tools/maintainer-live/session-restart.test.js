// tools/test/mutation/tools/maintainer-live/session-restart.test.js

/**
 * ==============================================================================
 * MODULE: Live Session, Restarting A Dying Driver
 * DESCRIPTION:
 * A file the stopping driver removes by itself, between the listing of its live
 * folder and the clearing of it, does not stop the restart.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import sessionWorldModule from './lib/session-world.cjs';

const { sessionWorld } = sessionWorldModule;

test('a live file the driver already removed does not stop the restart', async (t) => {
	const world = sessionWorld();
	try {
		const session = world.session('gone');
		world.onSpawn = () => world.serve(session, 77);
		const listing = fs.readdirSync;
		t.mock.method(fs, 'readdirSync', (folder, ...rest) =>
			folder === session.live
				? [...listing(folder, ...rest), 'removed-meanwhile.txt']
				: listing(folder, ...rest)
		);
		fs.writeFileSync(path.join(session.live, 'stale.txt'), 'x');
		assert.equal(await session.restart(), 77);
		assert.equal(fs.existsSync(path.join(session.live, 'stale.txt')), false);
	} finally {
		world.dispose();
	}
});
