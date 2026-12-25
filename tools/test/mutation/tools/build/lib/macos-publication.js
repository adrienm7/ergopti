// tools/test/mutation/tools/build/lib/macos-publication.js

/**
 * ==============================================================================
 * MODULE: macOS Publication Mutation Fixtures
 * DESCRIPTION:
 * The declared archive bindings, digest and successful command result shared by
 * the public-archive signing and published-release suites.
 * ==============================================================================
 */

import crypto from 'node:crypto';

export const sha = (value) => crypto.createHash('sha256').update(value).digest('hex');
export const ok = (stdout = '') => ({ status: 0, signal: null, stdout });
export const defaults = {
	release_assets: { x: 'App.app.tar.xz', z: 'App.app.zip' },
	release_install: {
		macos_archives: [
			{ asset_key: 'x', format: 'tar.xz' },
			{ asset_key: 'z', format: 'zip' }
		]
	}
};
