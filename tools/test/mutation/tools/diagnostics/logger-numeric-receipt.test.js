// tools/test/mutation/tools/diagnostics/logger-numeric-receipt.test.js

/**
 * ==============================================================================
 * MODULE: Numeric Logger Receipt Tests
 * DESCRIPTION: Source receipt and command line of the numeric logger scope.
 * ==============================================================================
 */

import { createRequire } from 'node:module';

createRequire(import.meta.url)('./lib/logger-receipts.cjs').register('numeric');
