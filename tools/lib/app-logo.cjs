// tools/lib/app-logo.cjs

/**
 * ==============================================================================
 * MODULE: App Logo
 * DESCRIPTION:
 * The drawing the phone applications make their icon from, named once.
 * ==============================================================================
 */

'use strict';

const repoPaths = require('./repo-paths.cjs');

/** The logo every system shows, without a letter: it stays readable at the size of an icon. */
const LOGO = repoPaths.abs('site_img', 'logo', 'logo_simple_square.svg');

module.exports = Object.freeze({ LOGO });
