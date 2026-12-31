// tools/mutation/digest.cjs

/**
 * ==============================================================================
 * MODULE: Digest Of A Text
 * DESCRIPTION:
 * The short name the AutoHotkey lane gives a state of a source or of a test. The
 * verdicts of earlier runs are kept under it: another spelling would lose them all.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');

const LENGTH = 16;

/**
 * @param {string|Buffer} value What to name.
 * @returns {string} The first hexadecimal digits of its sha256.
 */
const digest = (value) => createHash('sha256').update(value).digest('hex').slice(0, LENGTH);

module.exports = { digest };
