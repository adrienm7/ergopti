// tools/test/ui-pages/support/mutation-host-bridge.cjs

/**
 * ==============================================================================
 * MODULE: Host Bridge Test Source
 * DESCRIPTION:
 * The script of _shared/ui/host_bridge.js and the nonce its injected random
 * bytes give, for the mutation tests of that file.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { shared } = require('../../../lib/paths.cjs');

const SOURCE = path.join(shared('ui'), 'host_bridge.js');
const CODE = fs.readFileSync(SOURCE, 'utf8');
// The nonce of the injected random bytes 0, 1, … 17.
const NONCE = '000102030405060708090a0b0c0d0e0f1011';

module.exports = { CODE, NONCE, SOURCE };
