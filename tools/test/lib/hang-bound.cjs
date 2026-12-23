// tools/test/lib/hang-bound.cjs

/**
 * ==============================================================================
 * MODULE: Hang Bound
 * DESCRIPTION:
 * How long a check waits for a child process or a script that has no reason to
 * stop. It ends a hang, it judges nothing: a child that answers is read at once,
 * so the bound is far above what the slowest busy host needs. Checks used to give
 * five to sixty seconds and went red on a loaded runner.
 * ==============================================================================
 */

'use strict';

const HANG_BOUND_MS = 600000;

module.exports = { HANG_BOUND_MS };
