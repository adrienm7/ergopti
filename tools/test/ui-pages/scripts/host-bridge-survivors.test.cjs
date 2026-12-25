// tools/test/ui-pages/scripts/host-bridge-survivors.test.cjs

/**
 * ==============================================================================
 * MODULE: Host Bridge Refused Challenges
 * DESCRIPTION:
 * A malformed document challenge is refused by _shared/ui/host_bridge.js before
 * it draws the page's nonce or posts anything.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');

const { withMutant } = require('../../support/mutant-sandbox.cjs');
const { CODE, NONCE, SOURCE } = require('../support/mutation-host-bridge.cjs');

const TOKEN = 'A'.repeat(24);

/** A fresh Linux host page counting its random draws and posts. */
function page() {
	const seen = { draws: 0, posts: 0 };
	const window = {
		__ergopti_host_capabilities: { document_bridge: true },
		crypto: {
			getRandomValues(bytes) {
				seen.draws += 1;
				for (let i = 0; i < bytes.length; i += 1) bytes[i] = i;
			}
		},
		webkit: { messageHandlers: { dl_bridge: { postMessage: () => (seen.posts += 1) } } }
	};
	const context = vm.createContext(
		withMutant({ window, console: { error: () => {} }, TextDecoder, atob })
	);
	vm.runInContext(CODE, context, { filename: SOURCE });
	return { api: context, seen };
}

const refused = [
	['generation zero', 0, NONCE],
	['negative generation', -1, NONCE],
	['nonce that only converts to text', 1, { toString: () => NONCE }],
	['nonce with a leading letter', 1, `x${NONCE}`],
	['nonce with a trailing letter', 1, `${NONCE}x`]
];
for (const [name, generation, nonce] of refused) {
	const { api, seen } = page();
	assert.equal(
		api.initializeLinuxDocumentBridge('dl_bridge', generation, TOKEN, nonce),
		false,
		name
	);
	assert.deepEqual(seen, { draws: 0, posts: 0 }, name);
}

// The same page accepts the well-formed challenge: the refusals above are not vacuous.
const { api, seen } = page();
assert.equal(api.initializeLinuxDocumentBridge('dl_bridge', 1, TOKEN, NONCE), true);
assert.deepEqual(seen, { draws: 1, posts: 1 });

console.log('host bridge refused challenges: ok');
