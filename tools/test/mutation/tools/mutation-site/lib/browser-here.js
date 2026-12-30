// tools/test/mutation/tools/mutation-site/lib/browser-here.js

/**
 * ==============================================================================
 * MODULE: The Browser Of This Host
 * DESCRIPTION:
 * Whether a page can be opened here: a host without Chromium says why its tests of a
 * page were not run.
 * ==============================================================================
 */

import { after } from 'node:test';

import {
	InfrastructureError,
	openSite
} from '../../../../../mutation/modules/svelte-site/index.mjs';

// The tests of a file share the browser, which would keep the process alive.
after(() => globalThis.__siteBrowser?.close());

/** Why this host opens no page, or false. */
export const skip = await openSite()
	.open()
	.then(
		(view) => view.close().then(() => false),
		(error) => {
			if (error instanceof InfrastructureError) return error.message;
			throw error;
		}
	);
