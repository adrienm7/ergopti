// tools/test/svelte-site/support/video-story-scene.cjs

/**
 * ==============================================================================
 * MODULE: Video Story Scene Loader
 * DESCRIPTION:
 * The data and stand-ins the story scenes of the video are loaded with.
 * ==============================================================================
 */

'use strict';

const h = require('./video-harness.cjs');
const { driverData, sceneStubs } = require('./video-fixtures.cjs');

const data = driverData();
const stubs = sceneStubs(data);
const scene = (name, extra = {}) =>
	h.load(`scenes/${name}.tsx`, { stubs: { ...stubs, ...extra } })[name];

module.exports = { data, stubs, scene };
