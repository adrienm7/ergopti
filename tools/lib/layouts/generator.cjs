// tools/lib/layouts/generator.cjs

/**
 * ==============================================================================
 * MODULE: Layout Generator Binding
 * DESCRIPTION:
 * Binds @ergopti/generator to this repository: requires its modules through
 * the paths manifest (its KLC generator and its Windows keyboard layout DLL
 * writer), and gives
 * its source converter the repository's physical-key registry, which the
 * package takes as input since it reads no file.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const repoPaths = require('../repo-paths.cjs');
const { shared } = require('../paths.cjs');

/**
 * Requires one module of the generator's shared code.
 * @param {string} name The module file, such as 'windows-keyboard-layout.cjs'.
 * @returns {object} Its exports.
 */
function generator(name) {
	return require(repoPaths.abs('generator', 'src', 'common', name));
}

/**
 * Requires one module of the generator's DLL writer.
 * @param {string} name The module file, such as 'klc.cjs'.
 * @returns {object} Its exports.
 */
function kbdDll(name) {
	return require(repoPaths.abs('generator.kbd_dll', name));
}

/**
 * Requires one module of the generator's Windows build, which runs a compiler.
 * @param {string} name The module file, such as 'build.cjs'.
 * @returns {object} Its exports.
 */
function windowsBuild(name) {
	return require(repoPaths.abs('generator', 'src', 'windows', 'kbd-dll', name));
}

/** The physical-key registry the source converter maps keys through. */
function physicalKeys() {
	return JSON.parse(
		fs.readFileSync(shared('layouts', 'data', 'keycodes', 'physical_keys.json'), 'utf8')
	);
}

const Source = kbdDll('source.cjs');

/** The source converter, bound to the repository's physical-key registry. */
const kbdSource = Object.freeze({
	SourceMappingError: Source.SourceMappingError,
	toSource: (model, options) =>
		Source.toSource(model, { physicalKeys: physicalKeys(), ...options }),
	fromSource: (source, options = {}) =>
		Source.fromSource(source, { physicalKeys: physicalKeys(), ...options })
});

module.exports = Object.freeze({ generator, kbdDll, kbdSource, physicalKeys, windowsBuild });
