// packages/features/emulator/src/web/index.js

/**
 * ==============================================================================
 * MODULE: Emulator Web Entry
 * DESCRIPTION:
 * The public entry of @ergopti/emulator: the composer of the web adapters and
 * its browser helpers. The adapters themselves are imported from their own
 * packages by the page, so it loads only the features it demos.
 * ==============================================================================
 */

export { createEmulator, fromKeyboardEvent, textPlanner } from './emulator.js';
export { OPS } from './operations.js';
export { applyOps } from './text_field.js';
export { BROWSER_LIMITS } from './browser_limits.js';
