// packages/layout/generator/src/common/index.js

/**
 * ==============================================================================
 * MODULE: @ergopti/generator
 * DESCRIPTION:
 * The public entry of the layout generator: the KLC generator, which turns a
 * .keylayout into the MSKLC file and the keyboard DLL sources, and the
 * Windows keyboard layout DLL writer (kbd-dll), which reads a KLC or an
 * Ergopti source and writes the DLL images and their installer. No module
 * reads a repository file: the caller passes every table.
 * ==============================================================================
 */

'use strict';

module.exports = Object.freeze({
	windowsKeyboardLayout: require('./windows-keyboard-layout.cjs'),
	kbdDll: Object.freeze({
		build: require('./kbd-dll/build.cjs'),
		compare: require('./kbd-dll/compare.cjs'),
		constants: require('./kbd-dll/constants.cjs'),
		emitC: require('./kbd-dll/emit-c.cjs'),
		installer: require('./kbd-dll/installer.cjs'),
		klc: require('./kbd-dll/klc.cjs'),
		layoutIni: require('./kbd-dll/layout-ini.cjs'),
		model: require('./kbd-dll/model.cjs'),
		peWriter: require('./kbd-dll/pe-writer.cjs'),
		reader: require('./kbd-dll/reader.cjs'),
		shortcutKeys: require('./kbd-dll/shortcut-keys.cjs'),
		source: require('./kbd-dll/source.cjs')
	})
});
