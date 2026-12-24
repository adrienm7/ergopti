// tools/test/mutation/tools/diagnostics/logger-regression-receipt.test.js

/**
 * ==============================================================================
 * MODULE: Original Logger Receipt Tests
 * DESCRIPTION: Source receipt and command line of the original logger scope.
 * ==============================================================================
 */

import { createRequire } from 'node:module';

createRequire(import.meta.url)('./lib/logger-receipts.cjs').register('regression');
