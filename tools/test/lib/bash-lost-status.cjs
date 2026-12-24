// tools/test/lib/bash-lost-status.cjs

/**
 * ==============================================================================
 * MODULE: A Bash That Lost The Status Of A Process Substitution
 * DESCRIPTION:
 * Bash 5.2 answers -1 to `wait` for a process substitution that has ended well,
 * once in about 18,000 runs under load. This environment gives a script that
 * answer every time: a script that trusts it refuses a complete result.
 * ==============================================================================
 */

'use strict';

const LOST_STATUS = Object.freeze({ 'BASH_FUNC_wait%%': '() { return 255; }' });

module.exports = { LOST_STATUS };
