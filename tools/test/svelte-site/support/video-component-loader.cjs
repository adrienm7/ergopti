// tools/test/svelte-site/support/video-component-loader.cjs

/**
 * ==============================================================================
 * MODULE: Video Component Loader
 * DESCRIPTION:
 * Loads one drawing component of the video over fixed data.
 * ==============================================================================
 */

'use strict';

const h = require('./video-harness.cjs');
const { libraries, styles } = require('./video-fixtures.cjs');

const lib = libraries();
const common = { '../lib/data': lib.data, '../lib/motion': lib.motion, '../styles': styles };

/** The exports of a component, with `stubs` for its other imports. */
const load = (name, stubs = {}) =>
	h.load(`components/${name}.tsx`, { stubs: { ...common, ...stubs } });

/** The height of a window's chrome, as the OsWindow component says. */
const { chromeHeight } = load('OsWindow');

module.exports = { load, chromeHeight };
