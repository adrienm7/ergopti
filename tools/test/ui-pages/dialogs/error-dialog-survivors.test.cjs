// tools/test/ui-pages/dialogs/error-dialog-survivors.test.cjs

/**
 * ==============================================================================
 * MODULE: Error Window Page Undecodable Responses
 * DESCRIPTION:
 * Pins that a bridge response the page cannot decode is logged and never handed
 * to the window's entry point.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadErrorDialog } = require('../support/mutation-error-dialog-page.cjs');

const page = loadErrorDialog();
const delivered = [];
page.context.receiveErrorDialog = (message) => delivered.push(structuredClone(message));

page.context.__hostBridgeResponse('error_dialog', false, '%');
assert.equal(page.errors.length, 1, 'the decoding failure is logged');
assert.deepEqual(delivered, [], 'an undecodable response is not delivered');

page.context.__hostBridgeResponse(
	'error_dialog',
	false,
	encodeURIComponent(JSON.stringify({ type: 'more', count: 2 }))
);
assert.deepEqual(delivered, [{ type: 'more', count: 2 }]);

console.log('error dialog undecodable responses: all checks passed');
