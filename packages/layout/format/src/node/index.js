// packages/layout/format/src/node/index.js

/**
 * ==============================================================================
 * MODULE: @ergopti/format (installed entry)
 * DESCRIPTION:
 * The entry npm users load: it runs createLayoutSource on the model's scripts,
 * the TOML codec and the key tables the packer copies beside it (package.json
 * publishConfig.include), so an installed package reads a layout source with no
 * other file. The repository's own binding is layout-source.cjs of its tools
 * library.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { MODEL_SCRIPTS, createLayoutSource } = require('../common/index.js');

const MODEL_DIR = path.join(__dirname, '..', '..', 'model');

/** @param {string} name @returns {{filename: string, text: string}} A script of the model. */
function script(name) {
	const filename = path.join(MODEL_DIR, name);
	return { filename, text: fs.readFileSync(filename, 'utf8') };
}

/** @param {string} name @returns {object} A key table. */
function table(name) {
	return JSON.parse(script(name).text);
}

const api = createLayoutSource({
	scripts: MODEL_SCRIPTS.map(script),
	codec: script('smol-toml.js'),
	tables: {
		macKeycodes: table('mac_keycodes.json'),
		physicalKeys: table('physical_keys.json'),
		hidUsages: table('hid_usages.json')
	}
});

/** @typedef {'macos'|'windows'|'linux'} Platform */

/**
 * @typedef {object} LayoutSource
 * @property {string} format
 * @property {number} version
 * @property {{id: string, name: string}} layout
 * @property {object} [physical]
 * @property {object[]} [layers]
 * @property {object[]} [dead_keys]
 * @property {object} [exports]
 */

/**
 * Reads and checks a layout source.
 * @param {string} text Its TOML.
 * @returns {LayoutSource} The document.
 * @throws {Error} On TOML that does not parse, or a document the format refuses; `code` and
 *   `path` say why and where.
 */
function read(text) {
	return api.read(text);
}

/**
 * Checks a layout source and writes it as TOML.
 * @param {LayoutSource} source The document.
 * @returns {string} Its TOML.
 */
function write(source) {
	return api.write(source);
}

/**
 * Checks a document against the format, its cross references included.
 * @param {object} source The document.
 * @returns {LayoutSource} The same one.
 */
function validate(source) {
	return api.validate(source);
}

/**
 * Reads a macOS .keylayout into a layout source that compiles back to the same behaviour.
 * @param {string} text The file.
 * @param {string} id The identifier of the new source.
 * @param {'iso'|'ansi'} convention How the file numbers its keys.
 * @returns {LayoutSource} The document.
 */
function importKeylayout(text, id, convention) {
	return api.importStructured(text, id, convention);
}

/**
 * Compiles a layout source into a macOS .keylayout.
 * @param {LayoutSource} source The document.
 * @param {{variant?: 'iso'|'ansi', platform?: Platform}} [options]
 * @returns {{text: string, convention: string, omitted: object[]}} The file, and the records it
 *   cannot hold.
 */
function compileKeylayout(source, options) {
	const { text, convention, omitted } = api.compileKeylayout(source, options);
	return { text, convention, omitted };
}

/**
 * What a keyboard daemon performs on top of the compiled layout: custom layers, shortcuts,
 * tap-holds and remaps.
 * @param {LayoutSource} source The document.
 * @param {{platform?: Platform}} [options]
 * @returns {object} A JSON-ready table.
 */
function compileEmulation(source, options) {
	return api.compileEmulation(source, options);
}

/**
 * What a converter of one system reads: every key, action and dead key of the layout.
 * @param {LayoutSource} source The document.
 * @param {Platform} platform
 * @returns {{canonical?: object, text?: string, convention: string, omitted: object[], plan?: object}}
 */
function target(source, platform) {
	return api.target(source, platform);
}

module.exports = {
	read,
	write,
	validate,
	importKeylayout,
	compileKeylayout,
	compileEmulation,
	target
};
