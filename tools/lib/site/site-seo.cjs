// tools/lib/site/site-seo.cjs

/**
 * ==============================================================================
 * MODULE: Loader Of The site-seo Modules
 * DESCRIPTION:
 * Gives the CommonJS tools the ES modules of the site-seo tool. import() takes an
 * address, not a path: a Windows path starts with « D: », which Node reads as an
 * unknown protocol. The site could not be built on Windows until 2026-12-27.
 * ==============================================================================
 */

'use strict';

const { pathToFileURL } = require('node:url');
const repoPaths = require('../repo-paths.cjs');

/**
 * Loads one module of the site-seo tool.
 * @param {string} name Its file name in the lib folder of that tool.
 * @returns {Promise<object>} Its exports.
 */
const siteSeo = (name) =>
	import(pathToFileURL(repoPaths.abs('tools', 'site-seo', 'lib', name)).href);

module.exports = { siteSeo };
