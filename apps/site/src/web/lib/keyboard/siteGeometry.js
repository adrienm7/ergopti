// apps/site/src/web/lib/keyboard/siteGeometry.js

/**
 * ==============================================================================
 * MODULE: Site Geometry
 * DESCRIPTION:
 * The keyboard every page draws until a visitor picks another one: Apple's
 * compact ISO keyboard, with its space bar of five keys (maintainer,
 * 2026-12-23). It is a drawing only: how a layout's file is read, and the board
 * the scores are worked out on, are other choices.
 * ==============================================================================
 */

import { platformGeometry } from '@ergopti/keyviz';

/** The id of the default drawing. */
export const SITE_GEOMETRY = platformGeometry('macos');
