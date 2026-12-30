// packages/layout/generator/src/windows/index.js

/**
 * ==============================================================================
 * MODULE: @ergopti/generator, Windows Build
 * DESCRIPTION:
 * What needs external programs to make a Windows keyboard layout: the DLL images
 * built by a compiler, and the installer built by makensis. The common entry
 * writes the same images without any.
 * ==============================================================================
 */

'use strict';

module.exports = Object.freeze({
	build: require('./kbd-dll/build.cjs'),
	installer: require('./kbd-dll/installer.cjs')
});
