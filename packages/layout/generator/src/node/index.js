// packages/layout/generator/src/node/index.js

/**
 * ==============================================================================
 * MODULE: @ergopti/generator (installed entry)
 * DESCRIPTION:
 * The entry npm users load: the Windows part of the generator, bound to the
 * physical-key registry the packer copies beside it (package.json
 * publishConfig.include). Everything runs in memory and on any system: no
 * Windows, no compiler, no file.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const Klc = require('../common/kbd-dll/klc.cjs');
const Model = require('../common/kbd-dll/model.cjs');
const PeWriter = require('../common/kbd-dll/pe-writer.cjs');
const Reader = require('../common/kbd-dll/reader.cjs');
const Source = require('../common/kbd-dll/source.cjs');

const REGISTRY = path.join(__dirname, '..', '..', 'data', 'physical_keys.json');
const physicalKeys = JSON.parse(fs.readFileSync(REGISTRY, 'utf8'));

/** The tables of a Windows keyboard layout: its keys, levels, dead keys and ligatures. */
/** @typedef {object} WindowsLayout */

/**
 * @typedef {object} LayoutDlls
 * @property {Uint8Array} x86 For 32-bit Windows.
 * @property {Uint8Array} wow64 For the 32-bit programs of a 64-bit Windows.
 * @property {Uint8Array} x64 For 64-bit Windows.
 * @property {Uint8Array} arm64 For Windows on ARM.
 */

/**
 * Reads a layout of Microsoft Keyboard Layout Creator.
 * @param {Uint8Array|string} klc The .klc file: UTF-16LE with its mark, UTF-8, or its text.
 * @returns {WindowsLayout} The layout.
 * @throws {Error} On a file that is no KLC, or one a layout DLL cannot hold.
 */
function readKlc(klc) {
	return Klc.fromKlc(klc);
}

/**
 * Reads the layout a keyboard DLL holds.
 * @param {Uint8Array} dll The file, of any of the four architectures.
 * @returns {WindowsLayout} The layout.
 * @throws {Error} On a file that is no keyboard layout DLL.
 */
function readDll(dll) {
	return Reader.readDll(dll, { foreign: true }).layout;
}

/**
 * Builds the DLLs of a layout, byte for byte the same at each run.
 * @param {WindowsLayout} layout The layout.
 * @returns {LayoutDlls} One image for each kind of process.
 */
function buildDlls(layout) {
	const { x86, wow64, x64, arm64 } = PeWriter.writeDlls(layout);
	return { x86, wow64, x64, arm64 };
}

/**
 * Checks a layout against what a keyboard DLL can hold.
 * @param {object} layout The layout.
 * @returns {WindowsLayout} The same one.
 * @throws {Error} On the first thing it cannot hold, by name.
 */
function checkLayout(layout) {
	return Model.check(layout);
}

/**
 * The Windows layout of a source of the format package.
 * @param {object} source A checked source with an « exports.windows » table.
 * @returns {{layout: WindowsLayout, omitted: {path: string, reason: string}[]}} The layout, and
 *   the parts of the source Windows has no place for.
 */
function fromSource(source) {
	const { model, omitted } = Source.fromSource(source, { physicalKeys });
	return { layout: model, omitted };
}

/**
 * A Windows layout as a source of the format package.
 * @param {WindowsLayout} layout The layout.
 * @param {{id: string, name?: string}} options The new source's identity.
 * @returns {object} The source document.
 */
function toSource(layout, { id, name }) {
	return Source.toSource(layout, { id, name, physicalKeys });
}

module.exports = {
	readKlc,
	readDll,
	buildDlls,
	checkLayout,
	fromSource,
	toSource
};
