// tools/test/mutation/tools/diagnostics/daemon-log-receipt.test.js

/**
 * ==============================================================================
 * MODULE: Daemon Log Receipt Tests
 * DESCRIPTION: Source receipt and command line of the daemon log scope.
 * ==============================================================================
 */

import { createRequire } from 'node:module';

createRequire(import.meta.url)('./lib/logger-receipts.cjs').register('daemon');
