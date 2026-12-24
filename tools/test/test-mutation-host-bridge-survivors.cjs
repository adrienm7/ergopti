// tools/test/test-mutation-host-bridge-survivors.cjs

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
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const { shared } = require('../lib/paths.cjs');
const { withMutant } = require('./support/mutant-sandbox.cjs');

const SOURCE = path.join(shared('ui'), 'host_bridge.js');
const CODE = fs.readFileSync(SOURCE, 'utf8');
// The nonce of the injected random bytes 0, 1, … 17.
const NONCE = '000102030405060708090a0b0c0d0e0f1011';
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
	assert.equal(api.initializeLinuxDocumentBridge('dl_bridge', generation, TOKEN, nonce), false, name);
	assert.deepEqual(seen, { draws: 0, posts: 0 }, name);
}

// The same page accepts the well-formed challenge: the refusals above are not vacuous.
const { api, seen } = page();
assert.equal(api.initializeLinuxDocumentBridge('dl_bridge', 1, TOKEN, NONCE), true);
assert.deepEqual(seen, { draws: 1, posts: 1 });

console.log('host bridge refused challenges: ok');
